import 'package:drift/native.dart' show NativeDatabase;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/model_transmission.dart';
import 'package:towork/app/providers.dart'
    show categoryListProvider, todoListProvider;
import 'package:towork/app/report_generation.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/recurrence/recurrence_plans.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/features/reports/report_detail_page.dart';
import 'package:towork/features/reports/reports_page.dart';
import 'package:towork/features/todo/todo_list_page.dart';
import 'package:towork/l10n/generated/app_localizations.dart'
    show lookupAppLocalizations;
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

import '../../support/free/fake_model_gateway.dart';

class _ZeroSummaryGateway implements ModelGateway {
  int calls = 0;

  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    calls++;
    throw StateError('AI summary must not be called automatically');
  }
}

void main() {
  testWidgets('待办页月初卡片：仅 1-7 日显示上月回顾与本月固定事项，忽略后当月隐藏、次月恢复且不自动调用 AI 总结', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var now = DateTime.utc(2026, 12, 10, 2); // 2026-12-10 10:00 Asia/Shanghai
    final store = SqliteWorkspaceCommandStore(db, clock: () => now);

    // Seed 2 completed December 2026 todos + 2 monthly series (one paused in Jan 2027).
    await store.execute(
      WorkspaceCommand(
        operationId: 'seed_dec_todos',
        actions: [
          WorkspaceMutation(
            actionId: 'done_1',
            kind: WorkspaceEntityKind.todo,
            entityId: 'dec_done_1',
            mutation: WorkspaceMutationKind.create,
            patch: {
              'title': '12月归档核算',
              'status': 'done',
              'due_at': '2026-12-15T10:00:00Z',
              'completed_at': '2026-12-15T09:00:00Z',
            },
          ),
          WorkspaceMutation(
            actionId: 'done_2',
            kind: WorkspaceEntityKind.todo,
            entityId: 'dec_done_2',
            mutation: WorkspaceMutationKind.create,
            patch: {
              'title': '年度设备盘点',
              'status': 'done',
              'due_at': '2026-12-20T10:00:00Z',
              'completed_at': '2026-12-20T09:00:00Z',
            },
          ),
          WorkspaceMutation(
            actionId: 'routine_active_seed',
            kind: WorkspaceEntityKind.todo,
            entityId: 'routine_rent',
            mutation: WorkspaceMutationKind.create,
            patch: const {'title': '交房租', 'due_at': '2026-12-10T10:00:00Z'},
          ),
          WorkspaceMutation(
            actionId: 'routine_paused_seed',
            kind: WorkspaceEntityKind.todo,
            entityId: 'routine_gym',
            mutation: WorkspaceMutationKind.create,
            patch: const {'title': '月卡续费', 'due_at': '2026-12-12T10:00:00Z'},
          ),
        ],
      ),
    );
    await store.execute(
      RecurrencePlans(await store.load(), now: now).start(
        'routine_rent',
        rule: 'FREQ=MONTHLY;BYMONTHDAY=10',
        timezone: 'Asia/Shanghai',
        operationId: 'start_rent',
        through: DateTime.utc(2027, 3, 1),
      ),
    );
    await store.execute(
      RecurrencePlans(await store.load(), now: now).start(
        'routine_gym',
        rule: 'FREQ=MONTHLY;BYMONTHDAY=12',
        timezone: 'Asia/Shanghai',
        operationId: 'start_gym',
        through: DateTime.utc(2027, 3, 1),
      ),
    );
    // Pause the second monthly routine starting at occurrence index 1 (Jan 2027).
    final gymSeriesId = RecurrencePlans.seriesIdFor('start_gym');
    final gymSeries = (await store.load()).find(
      WorkspaceEntityKind.series,
      gymSeriesId,
    )!;
    await store.execute(
      WorkspaceCommand(
        operationId: 'pause_gym_jan',
        actions: [
          WorkspaceMutation(
            actionId: 'p1',
            kind: WorkspaceEntityKind.series,
            entityId: gymSeriesId,
            expectedVersion: gymSeries.version,
            mutation: WorkspaceMutationKind.update,
            patch: {
              ...gymSeries.data,
              'routine': {
                'pauses': [
                  {'from_index': 1, 'until_index': 2},
                ],
              },
            },
          ),
        ],
      ),
    );

    final prefsStore = SqliteAppPreferencesStore(db);
    final initialPrefs = await prefsStore.loadOrCreate();
    final summaryGateway = _ZeroSummaryGateway();
    final settings = ModelSettingsService(
      db,
      FakeKeyVault(),
      createPlatformModelGateway(),
    );
    late GoRouter router;
    late LocalWorkspaceSession session;
    Future<ProviderContainer> mountAt(
      DateTime instant, {
      Locale locale = const Locale('zh'),
      Size size = const Size(390, 844),
      double textScale = 1.0,
    }) async {
      now = instant;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final loadedPrefs = await prefsStore.loadOrCreate();
      session = LocalWorkspaceSession(store, await store.load());
      router = GoRouter(
        initialLocation: AppRoutes.todos,
        routes: [
          GoRoute(
            path: AppRoutes.todos,
            builder: (_, _) => const TodoListPage(),
          ),
          GoRoute(
            path: AppRoutes.reports,
            builder: (_, _) => const ReportsPage(),
            routes: [
              GoRoute(
                path: ':id',
                builder: (_, s) =>
                    ReportDetailPage(reportId: s.pathParameters['id']!),
              ),
            ],
          ),
        ],
      );
      final service = ReportGenerationService(
        db,
        settings,
        gateway: summaryGateway,
        clock: () => now,
        deviceTimezone: () async => 'Asia/Shanghai',
      );
      final container = ProviderContainer(
        overrides: [
          localDatabaseProvider.overrideWith((ref) async => db),
          localWorkspaceSessionProvider.overrideWith((ref) => session),
          activePreferencesStoreProvider.overrideWith((ref) => prefsStore),
          appPreferencesSnapshotProvider.overrideWith((ref) => loadedPrefs),
          workspaceNowProvider.overrideWithValue(() => now),
          workspaceTimeZoneProvider.overrideWithValue(
            () async => 'Asia/Shanghai',
          ),
          reportGenerationProvider.overrideWith((ref) async => service),
        ],
      );
      container.read(todoListProvider);
      container.read(categoryListProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(textScale),
            ),
            child: MaterialApp.router(
              theme: AppTheme.light,
              routerConfig: router,
              locale: locale,
              localizationsDelegates: appLocalizationDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    Future<void> unmount(ProviderContainer container) async {
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      final done = session.dispose();
      container.dispose();
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 10));
      await done;
    }

    expect(initialPrefs.dismissedMonthlyReview, isNull);
    final zh = lookupAppLocalizations(const Locale('zh'));

    // 1. Cross-year Jan 1 (2027-01-01 10:00 Asia/Shanghai): visible, shows 2026-12
    //    completed=2 and Jan 2027 active monthly routines=1 (paused gym excluded),
    //    with 0 reports written before user clicks Open.
    var container = await mountAt(DateTime.utc(2027, 1, 1, 2));
    expect(find.byKey(const ValueKey('monthly-review-card')), findsOneWidget);
    expect(find.text(zh.monthlyReviewCardTitle(2026, 12)), findsOneWidget);
    expect(find.text(zh.monthlyReviewCardSummary(2, 1)), findsOneWidget);
    expect(await SqliteReportStore(db).list(), isEmpty);
    expect(summaryGateway.calls, 0);
    await unmount(container);

    // 2. Jan 7 (2027-01-07 22:00 Asia/Shanghai): still visible on day 7.
    container = await mountAt(DateTime.utc(2027, 1, 7, 14));
    expect(find.byKey(const ValueKey('monthly-review-card')), findsOneWidget);
    await unmount(container);

    // 3. Jan 8 (2027-01-08 00:30 Asia/Shanghai): hidden outside days 1-7.
    container = await mountAt(
      DateTime.utc(
        2026,
        12,
        31,
      ).add(const Duration(days: 7, hours: 16, minutes: 30)),
    );
    expect(find.byKey(const ValueKey('monthly-review-card')), findsNothing);
    await unmount(container);

    // 4. Narrow screen (320px) + 2.0x font scale across en and ja renders cleanly.
    for (final locale in [const Locale('en'), const Locale('ja')]) {
      container = await mountAt(
        DateTime.utc(2027, 1, 2, 2),
        locale: locale,
        size: const Size(320, 780),
        textScale: 2.0,
      );
      final l10n = lookupAppLocalizations(locale);
      expect(find.byKey(const ValueKey('monthly-review-card')), findsOneWidget);
      expect(find.text(l10n.monthlyReviewCardTitle(2026, 12)), findsOneWidget);
      expect(tester.takeException(), isNull);
      await unmount(container);
    }

    // 5. Dismiss on Jan 1: hidden immediately, stays hidden on Jan 7 and Jan 8,
    //    and reappears on Feb 1 for 2027-01 review!
    container = await mountAt(DateTime.utc(2027, 1, 1, 2));
    await tester.tap(find.byKey(const ValueKey('monthly-review-dismiss')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('monthly-review-card')), findsNothing);
    expect((await prefsStore.loadOrCreate()).dismissedMonthlyReview, '2026-12');
    await unmount(container);

    container = await mountAt(DateTime.utc(2027, 1, 7, 2));
    expect(find.byKey(const ValueKey('monthly-review-card')), findsNothing);
    await unmount(container);

    container = await mountAt(DateTime.utc(2027, 1, 8, 2));
    expect(find.byKey(const ValueKey('monthly-review-card')), findsNothing);
    await unmount(container);

    // Feb 1 (2027-02-01 10:00 Asia/Shanghai): gym pause ended (until_index=2),
    // so both monthly routines are active in Feb (routines=2), reviewing 2027-01!
    container = await mountAt(DateTime.utc(2027, 2, 1, 2));
    expect(find.byKey(const ValueKey('monthly-review-card')), findsOneWidget);
    expect(find.text(zh.monthlyReviewCardTitle(2027, 1)), findsOneWidget);
    expect(find.text(zh.monthlyReviewCardSummary(0, 2)), findsOneWidget);

    // Tapping Open creates/opens the canonical 2027-01 report with 0 AI summary calls.
    await tester.tap(find.byKey(const ValueKey('monthly-review-open')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('production-report-detail')),
      findsOneWidget,
    );
    final archives = await SqliteReportStore(db).list();
    expect(archives, hasLength(1));
    expect(summaryGateway.calls, 0);

    // Historical 2026-12 remains accessible via ReportGenerationService / ReportsPage.
    final service = await container.read(reportGenerationProvider.future);
    final decArchive = await service!.generate(
      kind: archives.single.kind,
      date: DateTime.utc(2026, 12, 1),
      timezone: 'Asia/Shanghai',
    );
    expect(decArchive.metrics.completed, 2);
    expect(summaryGateway.calls, 0);
    await unmount(container);
  });
}
