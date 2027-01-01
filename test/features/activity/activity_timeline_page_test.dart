import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart' show NativeDatabase;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:towork/app/exports.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/core/todo/todo_detail_sheet.dart';
import 'package:towork/core/widgets/app_button.dart';
import 'package:towork/core/widgets/app_sheet.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/local/activity_schema.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/local_text_search.dart';
import 'package:towork/data/local/capture_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/capture/capture_command_planner.dart';
import 'package:towork/domain/capture/capture_models.dart';
import 'package:towork/domain/capture/capture_utterance_parser.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/features/activity/activity_timeline_page.dart';
import 'package:towork/features/todo/widgets/todo_history_view.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/shell/router.dart';
import 'package:towork/theme/app_theme.dart';

class _TrackingExporter extends FileExport {
  _TrackingExporter({required super.directory, super.destination});

  bool finished = false;

  @override
  Future<ExportReceipt?> save(
    FutureOr<File> Function(Directory) prepare, {
    required bool Function() active,
  }) => super.save(prepare, active: active).whenComplete(() => finished = true);
}

void main() {
  const zone = 'Asia/Shanghai';
  const parser = CaptureUtteranceParser();

  PlannedCaptureBatch planCapture(
    String captureId,
    String utterance,
    DateTime now,
  ) {
    final parsed = parser.parse(
      utterance,
      now: now,
      timeZoneName: zone,
      captureId: captureId,
    );
    return planCaptureBatch(captureId: captureId, parsed: parsed, now: now);
  }

  Future<
    ({
      ProviderContainer container,
      GoRouter router,
      LocalWorkspaceSession session,
      Future<void> Function() disposeAll,
    })
  >
  mountHarness(
    WidgetTester tester, {
    required AppDatabase db,
    required DateTime Function() clock,
    FileExport? exporter,
    GoRouter? customRouter,
    String initialLocation = AppRoutes.activityTimeline,
    Size surface = const Size(430, 920),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = surface;
    addTearDown(tester.view.reset);
    addTearDown(AppToast.dismiss);

    final store = SqliteWorkspaceCommandStore(db, clock: clock);
    final session = LocalWorkspaceSession(
      store,
      await store.loadActive(),
      activeOnly: true,
    );

    final container = ProviderContainer(
      overrides: [
        localDatabaseProvider.overrideWith((ref) async => db),
        workspaceNowProvider.overrideWithValue(clock),
        if (exporter != null) fileExportProvider.overrideWithValue(exporter),
      ],
    );
    container.read(localWorkspaceSessionProvider.notifier).state = session;
    container.read(todoListProvider);
    container.read(categoryListProvider);

    final router =
        customRouter ??
        GoRouter(
          initialLocation: initialLocation,
          routes: [
            GoRoute(
              path: AppRoutes.home,
              builder: (_, _) => const Scaffold(body: Text('HOME_PAGE')),
            ),
            GoRoute(
              path: '/history-entry-host',
              builder: (context, _) => Scaffold(
                body: Center(
                  child: TextButton(
                    key: const ValueKey('open-options-sheet'),
                    onPressed: () => AppSheet.show<void>(
                      context,
                      child: const TodoHistoryEntry(),
                    ),
                    child: const Text('OPTIONS'),
                  ),
                ),
              ),
            ),
            GoRoute(
              path: '/history',
              builder: (_, _) => const TodoHistoryView(),
            ),
            GoRoute(
              name: AppRouteNames.activityTimeline,
              path: AppRoutes.activityTimeline,
              builder: (_, state) => ActivityTimelinePage(
                key: state.pageKey,
                initialUnit: state.uri.queryParameters['unit'],
                initialDate: state.uri.queryParameters['date'],
                initialCategoryId: state.uri.queryParameters['categoryId'],
              ),
            ),
          ],
        );

    var disposed = false;
    Future<void> disposeAll() async {
      if (disposed) return;
      disposed = true;
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      final done = session.dispose();
      container.dispose();
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 16));
      await done;
    }

    addTearDown(() {
      if (!disposed) {
        unawaited(session.dispose());
        router.dispose();
        container.dispose();
      }
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.light,
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationDelegates,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (
      container: container,
      router: router,
      session: session,
      disposeAll: disposeAll,
    );
  }

  testWidgets(
    'Task 2.1: registered in createAppRouter and reachable from both TodoHistoryEntry and TodoHistoryView',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final fixedNow = DateTime(2026, 11, 15, 10, 0);
      await installActivitySchema(db);

      // 1. Verify production router (`createAppRouter`) mounts `/activity`.
      final appRouter = createAppRouter(
        initialLocation: AppRoutes.activity(unit: 'day', date: '2026-11-15'),
      );
      final firstMount = await mountHarness(
        tester,
        db: db,
        clock: () => fixedNow,
        customRouter: appRouter,
      );
      expect(find.byType(ActivityTimelinePage), findsOneWidget);
      expect(
        find.byKey(const ValueKey('activity-export-monthly-btn')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await firstMount.disposeAll();

      // 2. Verify opening via TodoHistoryEntry menu row (`open-activity-timeline-entry`)
      // and via TodoHistoryView header button (`todo-history-open-timeline`).
      final secondMount = await mountHarness(
        tester,
        db: db,
        clock: () => fixedNow,
        initialLocation: '/history-entry-host',
      );
      final router = secondMount.router;
      await tester.tap(find.byKey(const ValueKey('open-options-sheet')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('open-activity-timeline-entry')),
      );
      await tester.pumpAndSettle();
      expect(router.state.uri.path, AppRoutes.activityTimeline);
      expect(find.byType(ActivityTimelinePage), findsOneWidget);

      router.go('/history');
      await tester.pumpAndSettle();
      expect(find.byType(TodoHistoryView), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('todo-history-open-timeline')),
      );
      await tester.pumpAndSettle();
      expect(router.state.uri.path, AppRoutes.activityTimeline);
      expect(find.byType(ActivityTimelinePage), findsOneWidget);
      await secondMount.disposeAll();
    },
  );

  testWidgets(
    'Task 2.1: day/week/month switching, period navigation, category & kind filters, and D2 search empty states',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      var clock = DateTime(2026, 11, 18, 9, 0); // Wednesday
      await installActivitySchema(db);

      final commands = SqliteWorkspaceCommandStore(db, clock: () => clock);
      await commands.execute(
        WorkspaceCommand(
          operationId: 'op_seed_cats',
          actions: [
            WorkspaceMutation(
              actionId: 'cat_w',
              kind: WorkspaceEntityKind.category,
              entityId: 'cat_work',
              mutation: WorkspaceMutationKind.create,
              patch: const {'name': '工作'},
            ),
            WorkspaceMutation(
              actionId: 'cat_l',
              kind: WorkspaceEntityKind.category,
              entityId: 'cat_life',
              mutation: WorkspaceMutationKind.create,
              patch: const {'name': '生活'},
            ),
          ],
        ),
      );

      // Earlier in November (outside Nov 18 day & week, inside Nov month).
      clock = DateTime(2026, 11, 3, 10, 0);
      await commands.execute(
        WorkspaceCommand(
          operationId: 'op_nov3_life',
          actions: [
            WorkspaceMutation(
              actionId: 't_life',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_nov3_life',
              mutation: WorkspaceMutationKind.create,
              patch: const {'title': '预约牙科洗牙', 'category_id': 'cat_life'},
            ),
          ],
        ),
      );

      // Earlier in same week (Monday Nov 16).
      clock = DateTime(2026, 11, 16, 14, 0);
      await commands.execute(
        WorkspaceCommand(
          operationId: 'op_nov16_work',
          actions: [
            WorkspaceMutation(
              actionId: 't_mon',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_nov16_work',
              mutation: WorkspaceMutationKind.create,
              patch: const {'title': '评审架构蓝图', 'category_id': 'cat_work'},
            ),
          ],
        ),
      );

      // Today (Wednesday Nov 18): create + complete.
      clock = DateTime(2026, 11, 18, 11, 0);
      await commands.execute(
        WorkspaceCommand(
          operationId: 'op_nov18_create',
          actions: [
            WorkspaceMutation(
              actionId: 't_wed',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_nov18_work',
              mutation: WorkspaceMutationKind.create,
              patch: const {
                'title': '签署采购订单',
                'note': '含供应商保密编号七三九一',
                'category_id': 'cat_work',
              },
            ),
          ],
        ),
      );
      clock = DateTime(2026, 11, 18, 15, 0);
      await commands.execute(
        WorkspaceCommand(
          operationId: 'op_nov18_done',
          actions: [
            WorkspaceMutation(
              actionId: 't_wed_done',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_nov18_work',
              expectedVersion: 1,
              mutation: WorkspaceMutationKind.update,
              patch: const {'status': 'done'},
            ),
          ],
        ),
      );
      await LocalTextSearch(db, now: () => clock).rebuild();

      final l10n = await AppLocalizations.delegate.load(const Locale('zh'));
      final lastMount = await mountHarness(tester, db: db, clock: () => clock);

      // Default month view shows all 3 tasks (4 events).
      expect(find.text('签署采购订单'), findsWidgets);
      expect(find.text('评审架构蓝图'), findsOneWidget);
      expect(find.text('预约牙科洗牙'), findsOneWidget);

      // Switch to Week view -> Nov 3 drops out; Nov 16 & Nov 18 remain.
      await tester.tap(find.text(l10n.activityTimelineUnitWeek));
      await tester.pumpAndSettle();
      expect(find.text('签署采购订单'), findsWidgets);
      expect(find.text('评审架构蓝图'), findsOneWidget);
      expect(find.text('预约牙科洗牙'), findsNothing);

      // Switch to Day view -> only Nov 18 events remain.
      await tester.tap(find.text(l10n.activityTimelineUnitDay));
      await tester.pumpAndSettle();
      expect(find.text('签署采购订单'), findsWidgets);
      expect(find.text('评审架构蓝图'), findsNothing);

      // Navigate to previous day (Nov 17, empty) -> shows empty-period copy (NOT empty-filtered).
      await tester.tap(find.byKey(const ValueKey('activity-prev-period')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.activityTimelineEmptyPeriod), findsOneWidget);
      expect(find.text(l10n.activityTimelineEmptyFiltered), findsNothing);

      // Jump back to current day, then switch back to Month view.
      await tester.tap(find.byKey(const ValueKey('activity-jump-current')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.activityTimelineUnitMonth));
      await tester.pumpAndSettle();

      // Filter by category `cat_life` -> only '预约牙科洗牙' remains.
      await tester.tap(
        find.byKey(const ValueKey('activity-category-filter-btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('activity-category-option-cat_life')),
      );
      await tester.pumpAndSettle();
      expect(find.text('预约牙科洗牙'), findsOneWidget);
      expect(find.text('签署采购订单'), findsNothing);

      // Reset category to All, filter by `completed` kind -> only '签署采购订单' completed row.
      await tester.tap(
        find.byKey(const ValueKey('activity-category-filter-btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('activity-category-option-__all__')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('activity-kind-filter-completed')),
      );
      await tester.pumpAndSettle();
      expect(find.text('签署采购订单'), findsOneWidget);
      expect(find.text('评审架构蓝图'), findsNothing);

      // D2 search by note text (`七三九一`) matches '签署采购订单'; non-matching query shows
      // empty-filtered state with clear-filters button.
      await tester.tap(find.byKey(const ValueKey('activity-kind-filter-all')));
      await tester.pumpAndSettle();
      final searchInput = find.descendant(
        of: find.byKey(const ValueKey('activity-search-field')),
        matching: find.byType(TextField),
      );
      await tester.enterText(searchInput, '七三九一');
      await tester.pumpAndSettle();
      expect(find.text('签署采购订单'), findsWidgets);
      expect(find.text('预约牙科洗牙'), findsNothing);

      await tester.enterText(searchInput, '不存在的检索词九九九');
      await tester.pumpAndSettle();
      expect(find.text(l10n.activityTimelineEmptyFiltered), findsOneWidget);
      await tester.tap(find.text(l10n.clearFilters));
      await tester.pumpAndSettle();
      expect(find.text('预约牙科洗牙'), findsOneWidget);
      await lastMount.disposeAll();
    },
  );

  testWidgets(
    'Task 2.1: opens TodoDetailSheet (including historical todo), views & clears V1 raw transcript, handles legacy noTranscript and peer-deleted source toast',
    (tester) async {
      final priorWarn = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      addTearDown(
        () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = priorWarn,
      );
      final dir = Directory.systemTemp.createTempSync('activity-ui-source-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final dbFile = File('${dir.path}/workspace.sqlite');

      final db = AppDatabase(NativeDatabase(dbFile));
      final peer = AppDatabase(NativeDatabase(dbFile));
      addTearDown(peer.close);
      addTearDown(db.close);

      // 0. Historical completed task (>90 days ago, excluded from hot active set).
      var clock = DateTime(2026, 8, 10, 9, 0);
      await installActivitySchema(db);
      await installActivitySchema(peer);

      final commands = SqliteWorkspaceCommandStore(db, clock: () => clock);
      final peerCommands = SqliteWorkspaceCommandStore(
        peer,
        clock: () => clock,
      );
      final captureStore = SqliteCaptureStore(
        db,
        commandStore: commands,
        clock: () => clock,
      );

      await commands.execute(
        WorkspaceCommand(
          operationId: 'op_hist_aug',
          actions: [
            WorkspaceMutation(
              actionId: 'h_aug',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_historical_aug',
              mutation: WorkspaceMutationKind.create,
              patch: {
                'title': '八月历史归档事项',
                'status': 'done',
                'completed_at': clock.toUtc().toIso8601String(),
              },
            ),
          ],
        ),
      );
      const historicalEventId = 'op_hist_aug:todo_historical_aug:completed';

      // 1. V1 voice-captured task.
      clock = DateTime(2026, 11, 20, 10, 0);
      const voiceText = '下午四点给设计组同步终稿六六大顺';
      final parsed = parser.parse(
        voiceText,
        now: clock,
        timeZoneName: zone,
        captureId: 'cap_ui_voice',
      );
      final committed = await captureStore.commitCapture(
        source: CaptureSource.todoVoice,
        parsed: parsed,
        batch: planCapture('cap_ui_voice', voiceText, clock),
        latencyMs: 22,
      );
      final voiceTodoId = committed.primaryTodos.single.id;
      final voiceEventId = '${committed.operationId}:$voiceTodoId:created';

      // 2. Legacy manual task (completed >60 days ago so it is outside hot active set,
      // then navigated to on Sep 2026 to prove historical detail pinning works).
      clock = DateTime(2026, 11, 20, 10, 30);
      await commands.execute(
        WorkspaceCommand(
          operationId: 'op_manual_ui',
          actions: [
            WorkspaceMutation(
              actionId: 'm_ui',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_manual_ui',
              mutation: WorkspaceMutationKind.create,
              patch: const {'title': '无原话手工事项'},
            ),
          ],
        ),
      );
      const manualEventId = 'op_manual_ui:todo_manual_ui:created';

      // 3. Task that will be deleted from `peer` while still rendered on screen.
      clock = DateTime(2026, 11, 20, 11, 0);
      await commands.execute(
        WorkspaceCommand(
          operationId: 'op_to_delete_peer',
          actions: [
            WorkspaceMutation(
              actionId: 'd_ui',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_peer_gone',
              mutation: WorkspaceMutationKind.create,
              patch: const {'title': '即将被外部窗口删除的事项'},
            ),
          ],
        ),
      );
      const peerGoneEventId = 'op_to_delete_peer:todo_peer_gone:created';

      final l10n = await AppLocalizations.delegate.load(const Locale('zh'));
      final mounted = await mountHarness(
        tester,
        db: db,
        clock: () => clock,
        initialLocation: AppRoutes.activity(unit: 'day', date: '2026-08-10'),
      );
      // Historical completed todo is NOT in hot active set until TodoDetailSheet pins it.
      expect(mounted.session.todos.byId('todo_historical_aug'), isNull);
      await tester.tap(
        find.byKey(const ValueKey('activity-open-todo-$historicalEventId')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TodoDetailSheet), findsOneWidget);
      expect(find.text('八月历史归档事项'), findsWidgets);
      Navigator.of(tester.element(find.byType(TodoDetailSheet))).pop();
      await tester.pumpAndSettle();

      // Switch back to current November month view.
      await tester.tap(find.byKey(const ValueKey('activity-jump-current')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.activityTimelineUnitMonth));
      await tester.pumpAndSettle();

      // Tap manual task row -> opens TodoDetailSheet cleanly.
      await tester.tap(
        find.byKey(const ValueKey('activity-open-todo-$manualEventId')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TodoDetailSheet), findsOneWidget);
      Navigator.of(tester.element(find.byType(TodoDetailSheet))).pop();
      await tester.pumpAndSettle();

      // Tap manual task source chip -> shows `activity-source-no-transcript`.
      await tester.tap(
        find.byKey(const ValueKey('activity-source-$manualEventId')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('activity-source-no-transcript')),
        findsOneWidget,
      );
      Navigator.of(
        tester.element(
          find.byKey(const ValueKey('activity-source-no-transcript')),
        ),
      ).pop();
      await tester.pumpAndSettle();

      // Tap V1 voice task source chip -> shows raw transcript, then clear it permanently.
      await tester.tap(find.byKey(ValueKey('activity-source-$voiceEventId')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('activity-raw-transcript-text')),
        findsOneWidget,
      );
      expect(find.text(voiceText), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('activity-clear-transcript-btn')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      final confirmButtons = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(AppButton),
      );
      await tester.tap(confirmButtons.last);
      await tester.pumpAndSettle();

      // Task remains in timeline, badge switches to cleared, re-opening shows cleared detail.
      expect(
        find.byKey(ValueKey('activity-event-$voiceEventId')),
        findsOneWidget,
      );
      expect(find.text(l10n.activityTimelineTranscriptCleared), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('activity-source-$voiceEventId')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('activity-source-cleared-message')),
        findsOneWidget,
      );
      expect(find.text(voiceText), findsNothing);
      Navigator.of(
        tester.element(
          find.byKey(const ValueKey('activity-source-cleared-message')),
        ),
      ).pop();
      await tester.pumpAndSettle();

      // Peer connection deletes `todo_peer_gone` behind the scenes; tapping the
      // rendered row shows `activityTimelineSourceDeletedNotice` toast and removes it.
      await peerCommands.execute(
        WorkspaceCommand(
          operationId: 'op_peer_remove_now',
          actions: [
            WorkspaceMutation(
              actionId: 'rm_peer',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_peer_gone',
              expectedVersion: 1,
              mutation: WorkspaceMutationKind.delete,
            ),
          ],
        ),
      );
      await tester.tap(
        find.byKey(const ValueKey('activity-open-todo-$peerGoneEventId')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TodoDetailSheet), findsNothing);
      expect(
        find.text(l10n.activityTimelineSourceDeletedNotice),
        findsOneWidget,
      );
      expect(find.text('即将被外部窗口删除的事项'), findsNothing);
      AppToast.dismiss();
      await tester.pumpAndSettle();
      await mounted.disposeAll();
    },
  );

  testWidgets(
    'Tasks 2.2 & 2.3: On-This-Day card jump & permanent dismiss across DB restart, plus Monthly Markdown export cancel and save flows',
    (tester) async {
      final priorWarn = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      addTearDown(
        () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = priorWarn,
      );
      final dir = Directory.systemTemp.createTempSync('activity-ui-persist-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final dbFile = File('${dir.path}/workspace.sqlite');
      final exportDir = Directory('${dir.path}/exports')..createSync();

      var db = AppDatabase(NativeDatabase(dbFile));
      var clock = DateTime(2025, 11, 15, 9, 0);
      await installActivitySchema(db);

      final seedCommands = SqliteWorkspaceCommandStore(db, clock: () => clock);
      await seedCommands.execute(
        WorkspaceCommand(
          operationId: 'op_2025_nov15',
          actions: [
            WorkspaceMutation(
              actionId: 'y1',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_2025_nov15',
              mutation: WorkspaceMutationKind.create,
              patch: const {'title': '去年十一月十五日复盘'},
            ),
          ],
        ),
      );
      clock = DateTime(2026, 10, 15, 14, 0);
      await seedCommands.execute(
        WorkspaceCommand(
          operationId: 'op_2026_oct15',
          actions: [
            WorkspaceMutation(
              actionId: 'm1',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_2026_oct15',
              mutation: WorkspaceMutationKind.create,
              patch: const {'title': '上月十月十五日归档'},
            ),
          ],
        ),
      );
      clock = DateTime(2026, 11, 15, 11, 0);
      await seedCommands.execute(
        WorkspaceCommand(
          operationId: 'op_2026_nov15',
          actions: [
            WorkspaceMutation(
              actionId: 'cur1',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_2026_nov15',
              mutation: WorkspaceMutationKind.create,
              patch: const {'title': '本月待导出事项'},
            ),
          ],
        ),
      );

      var acceptPicker = false;
      String? savedMarkdown;
      final exporter = _TrackingExporter(
        directory: () async => exportDir,
        destination: (file) async {
          if (!acceptPicker) return false;
          savedMarkdown = file.readAsStringSync();
          return true;
        },
      );

      final l10n = await AppLocalizations.delegate.load(const Locale('zh'));
      final firstMount = await mountHarness(
        tester,
        db: db,
        clock: () => clock,
        exporter: exporter,
      );

      // On-This-Day card renders both last-month and last-year sections, and
      // tapping the date jumps the timeline to that historical day.
      expect(
        find.byKey(const ValueKey('activity-on-this-day-card')),
        findsOneWidget,
      );
      expect(find.text('上月十月十五日归档'), findsOneWidget);
      expect(find.text('去年十一月十五日复盘'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('on-this-day-date-last-month')),
      );
      await tester.pumpAndSettle();
      expect(find.text('本月待导出事项'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('activity-jump-current')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.activityTimelineUnitMonth));
      await tester.pumpAndSettle();
      expect(find.text('本月待导出事项'), findsOneWidget);

      // Monthly export flow 1: user cancels picker -> no saved toast, no saved markdown.
      await tester.tap(
        find.byKey(const ValueKey('activity-export-monthly-btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.activityTimelineExportNotice), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('activity-confirm-export-btn')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      for (var i = 0; i < 100 && !exporter.finished; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(exporter.finished, isTrue);
      await tester.pumpAndSettle();
      expect(savedMarkdown, isNull);
      expect(find.text(l10n.exportFileSaved), findsNothing);

      // Monthly export flow 2: user confirms picker -> writes Markdown and shows toast.
      exporter.finished = false;
      acceptPicker = true;
      await tester.tap(
        find.byKey(const ValueKey('activity-export-monthly-btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('activity-confirm-export-btn')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      for (var i = 0; i < 100 && !exporter.finished; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(exporter.finished, isTrue);
      await tester.pumpAndSettle();
      expect(savedMarkdown, isNotNull);
      expect(savedMarkdown, contains('本月待导出事项'));
      expect(find.text(l10n.exportFileSaved), findsOneWidget);
      AppToast.dismiss();
      await tester.pumpAndSettle();

      // Dismiss On-This-Day card permanently, close DB, reopen fresh DB & widget tree.
      await tester.tap(
        find.byKey(const ValueKey('activity-dismiss-on-this-day')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('activity-on-this-day-card')),
        findsNothing,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await firstMount.disposeAll();
      await db.close();

      db = AppDatabase(NativeDatabase(dbFile));
      addTearDown(db.close);
      final lastMount = await mountHarness(tester, db: db, clock: () => clock);
      expect(
        find.byKey(const ValueKey('activity-on-this-day-card')),
        findsNothing,
      );
      expect(find.text('本月待导出事项'), findsOneWidget);
      await lastMount.disposeAll();
    },
  );
}
