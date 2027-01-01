import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart' show NativeDatabase;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/agent/agent_tool_registry.dart';
import 'package:towork/agent/recurrence_agent_tools.dart';
import 'package:towork/agent/tools/todo_stats_tool.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/notification_coordinator.dart';
import 'package:towork/app/notification_provider.dart';
import 'package:towork/app/recurrence_window.dart';
import 'package:towork/app/recurrence_window_provider.dart';
import 'package:towork/app/reminder_wording.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/app/routines_provider.dart';
import 'package:towork/app/todo/daily_overview.dart';
import 'package:towork/app/todo/todo_view_model.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/core/agent/agent_change_preview.dart';
import 'package:towork/core/todo/create_todo_sheet.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/jobs/local_job_store.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/report_snapshot_builder.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/repositories/category_repository.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/domain/notifications/daily_digest.dart';
import 'package:towork/domain/recurrence/recurrence_plans.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/domain/workspace/workspace_queries.dart';
import 'package:towork/features/routines/routines_page.dart';
import 'package:towork/features/todo/todo_list_page.dart';
import 'package:towork/features/visualization/view_models/schedule_overview.dart';
import 'package:towork/l10n/generated/app_localizations.dart'
    show lookupAppLocalizations;
import 'package:towork/l10n/strings.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';
import 'package:towork/theme/app_theme.dart';

import '../../support/free/fake_notifications.dart';

void main() {
  test('advance window filters monthly and daily series in default list while preserving calendar 90-day view', () {
    final now = DateTime(2026, 10, 1, 12);
    Todo item(
      String id, {
      required DateTime due,
      String? rule,
      String? seriesId,
    }) => Todo(
      id: id,
      title: id,
      dueAt: due,
      repeatRule: rule,
      seriesId: seriesId,
      createdAt: DateTime(2026, 9, 1),
    );

    final allItems = [
      item(
        'm-overdue',
        due: DateTime(2026, 9, 20, 9),
        rule: 'FREQ=MONTHLY;BYMONTHDAY=20',
        seriesId: 's-month',
      ),
      item(
        'm-day8',
        due: DateTime(2026, 10, 8, 9),
        rule: 'FREQ=MONTHLY;BYMONTHDAY=8',
        seriesId: 's-month',
      ),
      item(
        'm-day9',
        due: DateTime(2026, 10, 9, 9),
        rule: 'FREQ=MONTHLY;BYMONTHDAY=9',
        seriesId: 's-month-9',
      ),
      item(
        'm-paused',
        due: DateTime(2026, 10, 5, 9),
        rule: 'FREQ=MONTHLY;BYMONTHDAY=5',
        seriesId: 's-paused',
      ),
      item(
        'd-today',
        due: DateTime(2026, 10, 1, 18),
        rule: 'FREQ=DAILY',
        seriesId: 's-daily',
      ),
      item(
        'd-tomorrow',
        due: DateTime(2026, 10, 2, 18),
        rule: 'FREQ=DAILY',
        seriesId: 's-daily',
      ),
      item('plain-future', due: DateTime(2026, 11, 20, 18)),
    ];

    final todos = TodoRepository(initial: allItems, clock: () => now);
    final categories = CategoryRepository(initial: const []);
    addTearDown(todos.dispose);
    addTearDown(categories.dispose);

    const visibility = RoutineVisibility(pausedTodoIds: {'m-paused'});
    final vm = TodoQueries(
      todos: todos,
      categories: categories,
      clock: () => now,
      visibility: () => visibility,
    );
    final visibleIds = vm
        .overview(const TodoQuery())
        .visible
        .map((t) => t.id)
        .toList();

    // Default list on Oct 1 shows monthly due Oct 8 (7-day lead), hides Oct 9,
    // shows daily today, hides daily tomorrow, keeps overdue & ordinary future,
    // and hides paused items.
    expect(
      visibleIds,
      containsAll(['m-overdue', 'm-day8', 'd-today', 'plain-future']),
    );
    expect(visibleIds, isNot(contains('m-day9')));
    expect(visibleIds, isNot(contains('d-tomorrow')));
    expect(visibleIds, isNot(contains('m-paused')));

    final daily = DailyOverview.from(
      todos: allItems.where((t) => !visibility.isPaused(t)),
      now: now,
      day: now,
    );
    expect(daily.total, 1);
    expect(daily.overdue.length, 1);

    // Custom leadDays = 10 brings Oct 9 into the default list window.
    final customVm = TodoQueries(
      todos: todos,
      categories: categories,
      clock: () => now,
      visibility: () => const RoutineVisibility(
        pausedTodoIds: {'m-paused'},
        leadDaysBySeriesId: {'s-month-9': 10},
      ),
    );
    expect(
      customVm.overview(const TodoQuery()).visible.map((t) => t.id),
      contains('m-day9'),
    );

    // Calendar / ScheduleOverview keeps the full 90-day unpaused window.
    final unpaused = allItems.where((t) => !visibility.isPaused(t)).toList();
    final oct9Schedule = ScheduleOverview.from(
      todos: unpaused,
      categories: const [],
      day: DateTime(2026, 10, 9),
      now: now,
    );
    expect(oct9Schedule.pending.map((t) => t.id), ['m-day9']);
    final oct2Schedule = ScheduleOverview.from(
      todos: unpaused,
      categories: const [],
      day: DateTime(2026, 10, 2),
      now: now,
    );
    expect(oct2Schedule.pending.map((t) => t.id), ['d-tomorrow']);
    final oct5Schedule = ScheduleOverview.from(
      todos: unpaused,
      categories: const [],
      day: DateTime(2026, 10, 5),
      now: now,
    );
    expect(oct5Schedule.pending, isEmpty);
  });

  test('series-only pause cancels OS notifications, excludes digest, agent queries and draft report metrics without mutating finalized reports', () async {
    final dir = await Directory.systemTemp.createTemp('towork-routine-obs-');
    final db = AppDatabase.background(File('${dir.path}/db.sqlite'));
    final now = DateTime.utc(2026, 10, 10, 1);
    final dueAt = DateTime.utc(2026, 10, 10, 4);
    final store = SqliteWorkspaceCommandStore(db, clock: () => now);
    final reportStore = SqliteReportStore(db);
    final prefsStore = SqliteAppPreferencesStore(db);
    final initialPrefs = await prefsStore.loadOrCreate();
    await prefsStore.update({
      'notify_morning': false,
      'notify_report': false,
      'language': 'zh',
    }, expectedVersion: initialPrefs.version);

    final notifications = FakeNotifications();
    final coordinator = NotificationCoordinator(
      LocalJobStore(db, clock: () => now),
      notifications,
      onOpen: (_) {},
      clock: () => now,
      deviceTimezone: () async => 'Asia/Shanghai',
    );

    try {
      // Archive an already-finalized September monthly report first.
      final sepStart = DateTime.utc(2026, 9, 1).microsecondsSinceEpoch;
      final octStart = DateTime.utc(2026, 10, 1).microsecondsSinceEpoch;
      final novStart = DateTime.utc(2026, 11, 1).microsecondsSinceEpoch;
      final augStart = DateTime.utc(2026, 8, 1).microsecondsSinceEpoch;
      final finalizedMetrics = ReportSnapshotBuilder.build(
        snapshot: await store.load(),
        nickname: '测试用户',
        startAt: sepStart,
        endAt: octStart,
        previousStartAt: augStart,
        categoryIds: const [],
        timezone: 'UTC',
      );
      final finalizedDoc = await reportStore.create(
        ReportDocument(
          id: 'report-sep-final',
          kind: ReportPeriodKind.monthly,
          startAt: sepStart,
          endAt: octStart,
          timezone: 'UTC',
          metrics: finalizedMetrics,
          status: ReportDocumentStatus.summaryReady,
          summary: '九月已归档',
          snapshotId: '',
          isDraft: false,
          createdAt: octStart,
          updatedAt: octStart,
        ),
      );
      final frozenSnapshotJson = jsonEncode(finalizedDoc.snapshotJson());

      // Create an October monthly routine with a 30-minute reminder.
      await store.execute(
        RecurrencePlans(await store.load(), now: now).create(
          {
            'title': '交房租',
            'due_at': dueAt.toIso8601String(),
            'remind_rules': [
              {'id': 'r1', 'offset_minutes': 30},
            ],
          },
          todoId: 'rent-oct',
          rule: 'FREQ=MONTHLY;BYMONTHDAY=10',
          timezone: 'Asia/Shanghai',
          operationId: 'create-rent',
          through: DateTime.utc(2026, 10, 20),
        ),
      );
      final seriesId = RecurrencePlans.seriesIdFor('create-rent');

      await coordinator.refresh();
      expect(notifications.notices, hasLength(1));

      final activeSnap = await store.load();
      final digestDay = dueAt.toLocal();
      final activeDigest = dailyDigest(
        activeSnap,
        digestDay,
        (_, due, overdue, titles) => '$due:$overdue:${titles.join(",")}',
      );
      expect(activeDigest, '1:0:交房租');
      expect(
        (WorkspaceQueries.todos(activeSnap, const {})['items']! as List),
        hasLength(1),
      );
      final activeStats =
          const TodoStatsTool().call(
                const {},
                AgentToolContext(
                  snapshot: activeSnap,
                  now: now,
                  localOffset: const Duration(hours: 8),
                ),
              )!
              as Map;
      expect((activeStats['open'] as Map)['total'], 1);

      final activeOctMetrics = ReportSnapshotBuilder.build(
        snapshot: activeSnap,
        nickname: '测试用户',
        startAt: octStart,
        endAt: novStart,
        previousStartAt: sepStart,
        categoryIds: const [],
        timezone: 'UTC',
      );
      expect(activeOctMetrics.openAtEnd, 1);
      expect(activeOctMetrics.routines.single.total, 1);

      // Pause the series (series-only mutation: zero work_todos writes).
      final pauseCmd = RecurrencePlans(
        activeSnap,
        now: now,
      ).pause(seriesId, fromIndex: 0, untilIndex: 1, operationId: 'pause-rent');
      expect(pauseCmd.actions.map((a) => a.kind).toSet(), {
        WorkspaceEntityKind.series,
      });
      await store.execute(pauseCmd);

      // Wait for the reactive work_todo_series SQLite watcher to cancel OS notices.
      final watch = Stopwatch()..start();
      while (notifications.notices.isNotEmpty &&
          watch.elapsed < const Duration(seconds: 3)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      if (notifications.notices.isNotEmpty) {
        await coordinator.refresh();
      }
      expect(notifications.notices, isEmpty);
      expect(notifications.cancelled, isNotEmpty);

      final pausedSnap = await store.load();
      expect(
        buildRoutinesOverview(pausedSnap, now: now).items.single.isPaused,
        isTrue,
      );
      final afterPause = buildRoutinesOverview(
        pausedSnap,
        now: DateTime.utc(2026, 11, 11),
      ).items.single;
      expect(afterPause.isPaused, isFalse);
      expect(afterPause.actionIndex, 1);
      expect(afterPause.nextDueAt, DateTime.utc(2026, 11, 10, 4));
      final pausedDigest = dailyDigest(
        pausedSnap,
        digestDay,
        (_, due, overdue, titles) => '$due:$overdue:${titles.join(",")}',
      );
      expect(pausedDigest, '0:0:');
      expect(
        (WorkspaceQueries.todos(pausedSnap, const {})['items']! as List),
        isEmpty,
      );
      final pausedStats =
          const TodoStatsTool().call(
                const {},
                AgentToolContext(
                  snapshot: pausedSnap,
                  now: now,
                  localOffset: const Duration(hours: 8),
                ),
              )!
              as Map;
      expect((pausedStats['open'] as Map)['total'], 0);

      final pausedOctMetrics = ReportSnapshotBuilder.build(
        snapshot: pausedSnap,
        nickname: '测试用户',
        startAt: octStart,
        endAt: novStart,
        previousStartAt: sepStart,
        categoryIds: const [],
        timezone: 'UTC',
      );
      expect(pausedOctMetrics.openAtEnd, 0);
      expect(pausedOctMetrics.routines, isEmpty);

      // Already-finalized September report remains byte-identical.
      final reloadedSep = (await reportStore.read('report-sep-final'))!;
      expect(jsonEncode(reloadedSep.snapshotJson()), frozenSnapshotJson);

      // Resuming re-registers the future reminder.
      await store.execute(
        RecurrencePlans(pausedSnap, now: now).resume(
          seriesId,
          fromIndex: 0,
          through: DateTime.utc(2026, 10, 20),
          operationId: 'resume-rent',
        ),
      );
      await coordinator.refresh();
      expect(notifications.notices, hasLength(1));
      expect(reminderWording('zh').language, 'zh');
    } finally {
      coordinator.dispose();
      await db.close();
      await dir.delete(recursive: true);
    }
  });

  testWidgets(
    'CreateTodoSheet and AgentChangePreview show three-period preview and CreateTodoSheet cancels cleanly or commits atomically',
    (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(AppToast.dismiss);

      final now = DateTime.utc(2026, 9, 24, 1);
      final db = AppDatabase(NativeDatabase.memory());
      final store = SqliteWorkspaceCommandStore(db, clock: () => now);
      final session = LocalWorkspaceSession(
        store,
        await store.load(),
        elapsed: () => const Duration(minutes: 1),
      );
      final container = ProviderContainer(
        overrides: [
          workspaceNowProvider.overrideWithValue(() => now),
          notificationServiceProvider.overrideWithValue(FakeNotifications()),
        ],
      );
      container.read(localWorkspaceSessionProvider.notifier).state = session;
      addTearDown(() async {
        container.dispose();
        await session.dispose();
        session.todos.dispose();
        session.categories.dispose();
        await db.close();
      });

      final agentProposal = RecurrenceAgentTools.prepare(
        name: 'todo_repeat_create',
        args: const {
          'title': '交房租',
          'due_at': '2026-10-10T01:00:00.000Z',
          'repeat_rule': 'FREQ=MONTHLY;BYMONTHDAY=10',
          'repeat_timezone': 'Asia/Shanghai',
          'routine_group': '账单',
        },
        callId: 'call-1',
        requireReview: true,
        planId: 'plan-1',
        inputId: 'in-1',
        sourceModel: 'fixture',
        snapshot: session.snapshot,
        now: now,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            localizationsDelegates: appLocalizationDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('zh'),
            home: Scaffold(
              body: Column(
                children: [
                  AgentChangePreview(change: agentProposal),
                  Builder(
                    builder: (ctx) => ElevatedButton(
                      key: const ValueKey('open-create-sheet'),
                      onPressed: () => showCreateTodoSheet(
                        ctx,
                        initialRepeatRule: 'FREQ=MONTHLY;BYMONTHDAY=10',
                      ),
                      child: const Text('打开新建'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Agent confirmation card previews the first 3 scheduled dates.
      expect(find.text('2026/10/10 09:00'), findsOneWidget);
      expect(find.text('2026/11/10 09:00'), findsOneWidget);
      expect(find.text('2026/12/10 09:00'), findsOneWidget);

      // Open CreateTodoSheet with initial monthly repeat; cancel writes 0 records.
      await tester.tap(find.byKey(const ValueKey('open-create-sheet')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('todo-create-repeat-preview')),
        findsOneWidget,
      );
      Navigator.of(
        tester.element(find.byKey(const ValueKey('todo-create-title'))),
      ).pop();
      await tester.pumpAndSettle();
      expect((await store.load()).entities, isEmpty);

      // Re-open, configure monthly repeat, enter title and save atomically.
      await tester.tap(find.byKey(const ValueKey('open-create-sheet')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('todo-create-title')),
        '交宽带费',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.create));
      await tester.pumpAndSettle();

      final saved = await store.load();
      expect(saved.series, hasLength(1));
      expect(saved.series.single.data['rule'], 'FREQ=MONTHLY;BYMONTHDAY=10');
      expect(saved.todos.length, greaterThanOrEqualTo(3));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TodoListPage entry navigates to RoutinesPage and supports group edit, skip, pause, resume and future rule edit',
    (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(AppToast.dismiss);

      final now = DateTime.utc(2026, 9, 24, 1);
      final db = AppDatabase(NativeDatabase.memory());
      final store = SqliteWorkspaceCommandStore(db, clock: () => now);

      // Seed a legacy monthly series (no `routine` field in series data) starting Jul 10.
      await store.execute(
        WorkspaceCommand(
          operationId: 'seed-legacy',
          actions: [
            WorkspaceMutation(
              actionId: 'todo',
              kind: WorkspaceEntityKind.todo,
              entityId: 'rent-jul',
              mutation: WorkspaceMutationKind.create,
              patch: const {
                'title': '交房租',
                'due_at': '2026-07-10T01:00:00.000Z',
                'status': 'done',
              },
            ),
          ],
        ),
      );
      await store.execute(
        RecurrencePlans(await store.load(), now: now).start(
          'rent-jul',
          rule: 'FREQ=MONTHLY;BYMONTHDAY=10',
          timezone: 'Asia/Shanghai',
          operationId: 'legacy-rent',
          through: DateTime.utc(2026, 12, 20),
        ),
      );
      final seriesId = RecurrencePlans.seriesIdFor('legacy-rent');
      expect(
        (await store.load()).series.single.data.containsKey('routine'),
        isFalse,
      );

      final session = LocalWorkspaceSession(
        store,
        await store.load(),
        activeOnly: true,
        elapsed: () => const Duration(minutes: 1),
      );
      final window = RecurrenceWindow(
        session,
        clock: () => now,
        autoSchedule: false,
      );
      final container = ProviderContainer(
        overrides: [
          workspaceNowProvider.overrideWithValue(() => now),
          workspaceTimeZoneProvider.overrideWithValue(
            () async => 'Asia/Shanghai',
          ),
          notificationServiceProvider.overrideWithValue(FakeNotifications()),
          recurrenceWindowProvider.overrideWithValue(window),
          initialAppLocationProvider.overrideWithValue(AppRoutes.todos),
        ],
      );
      container.read(localWorkspaceSessionProvider.notifier).state = session;
      addTearDown(() async {
        await session.dispose();
        session.todos.dispose();
        session.categories.dispose();
        await db.close();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const ToWorkApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TodoListPage), findsOneWidget);
      final banner = find.byKey(const ValueKey('todo-monthly-routines-banner'));
      expect(banner, findsOneWidget);
      await tester.tap(banner);
      await tester.pumpAndSettle();

      expect(find.byType(RoutinesPage), findsOneWidget);
      expect(find.text('${strings.routineUngrouped} (1)'), findsOneWidget);
      expect(find.text('交房租'), findsOneWidget);
      expect(find.text(strings.routineRecentSixLabel), findsOneWidget);

      // Assign group '账单' and catch_up 'latest'.
      await tester.tap(find.byKey(ValueKey('routine-edit-$seriesId')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.routinePolicyAction));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('routine-group-input')),
        '账单',
      );
      await tester.tap(find.text(strings.routineCatchUpLatest));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('routine-policy-save')));
      await tester.pumpAndSettle();
      expect(find.text('账单 (1)'), findsOneWidget);

      // Skip current period.
      await tester.tap(find.byKey(ValueKey('routine-skip-$seriesId')));
      await tester.pumpAndSettle();
      final recent = find.text(strings.routineRecentSixLabel);
      await tester.ensureVisible(recent);
      await tester.tap(recent);
      await tester.pumpAndSettle();
      final skippedPeriod = find.descendant(
        of: find.byKey(ValueKey('routine-card-$seriesId')),
        matching: find.textContaining(strings.routinePeriodSkipped),
      );
      expect(skippedPeriod, findsWidgets);
      await tester.tap(recent);
      await tester.pumpAndSettle();
      expect(skippedPeriod, findsNothing);

      // Pause indefinitely, then resume.
      await tester.tap(find.byKey(ValueKey('routine-pause-$seriesId')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.routinePauseIndefiniteOption));
      await tester.pumpAndSettle();
      expect(find.text(strings.routinePausedBadge), findsWidgets);

      await tester.tap(find.byKey(ValueKey('routine-resume-$seriesId')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('routine-pause-$seriesId')), findsOneWidget);

      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      // Edit future rule / title without rewriting completed July record.
      await tester.tap(find.byKey(ValueKey('routine-edit-$seriesId')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.routineEditFutureAction));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('routine-future-title')),
        '新版房租',
      );
      await tester.tap(find.byKey(const ValueKey('routine-future-save')));
      await tester.pumpAndSettle();

      expect(find.text('新版房租'), findsOneWidget);
      expect(find.text('账单 (1)'), findsOneWidget);
      final afterSplit = await store.load();
      expect(
        afterSplit.find(WorkspaceEntityKind.todo, 'rent-jul')!.data['title'],
        '交房租',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      window.dispose();
      container.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    'RoutinesPage renders cleanly at 320x780 with 2.0x text scale across zh, en and ja',
    (tester) async {
      tester.view.physicalSize = const Size(320, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(
        () => appLocalizationDelegates.first.load(const Locale('zh')),
      );

      final now = DateTime.utc(2026, 9, 24, 1);
      final db = AppDatabase(NativeDatabase.memory());
      final store = SqliteWorkspaceCommandStore(db, clock: () => now);
      await store.execute(
        RecurrencePlans(await store.load(), now: now).create(
          const {'title': 'Rent Payment', 'due_at': '2026-10-10T01:00:00.000Z'},
          todoId: 'rent-1',
          rule: 'FREQ=MONTHLY;BYMONTHDAY=10',
          timezone: 'Asia/Shanghai',
          routine: RoutineConfig(group: 'Bills'),
          operationId: 'r-active',
          through: DateTime.utc(2026, 12, 20),
        ),
      );
      await store.execute(
        RecurrencePlans(await store.load(), now: now).create(
          const {'title': 'Gym Card', 'due_at': '2026-10-15T01:00:00.000Z'},
          todoId: 'gym-1',
          rule: 'FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1',
          timezone: 'Asia/Shanghai',
          routine: RoutineConfig(
            group: 'Life',
            pauses: const [RoutinePauseInterval(fromIndex: 0)],
          ),
          operationId: 'r-paused',
          through: DateTime.utc(2026, 12, 20),
        ),
      );

      final session = LocalWorkspaceSession(
        store,
        await store.load(),
        elapsed: () => Duration.zero,
      );
      final container = ProviderContainer(
        overrides: [workspaceNowProvider.overrideWithValue(() => now)],
      );
      container.read(localWorkspaceSessionProvider.notifier).state = session;
      addTearDown(() async {
        await session.dispose();
        session.todos.dispose();
        session.categories.dispose();
        await db.close();
      });

      final semantics = tester.ensureSemantics();

      for (final locale in const [Locale('zh'), Locale('en'), Locale('ja')]) {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light,
              localizationsDelegates: appLocalizationDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: locale,
              home: const RoutinesPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = lookupAppLocalizations(locale);
        expect(find.text(l10n.reportMonthlyRoutines), findsOneWidget);
        expect(find.text('Rent Payment'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Gym Card'),
          260,
          scrollable: find
              .descendant(
                of: find.byKey(const ValueKey('routines-list')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(find.text(l10n.routinePausedBadge), findsWidgets);
        await tester.drag(
          find.byKey(const ValueKey('routines-list')),
          const Offset(0, 1800),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: locale.languageCode);
      }
      semantics.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump();
    },
  );
}
