import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:towork/app/free_workspace_bootstrap.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/notification_coordinator.dart';
import 'package:towork/app/notification_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/core/notifications/notification_diagnostics_sheet.dart';
import 'package:towork/core/todo/todo_checkbox.dart';
import 'package:towork/core/todo/todo_detail_sheet.dart';
import 'package:towork/core/widgets/app_pressable.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/notifications/native_notification_service.dart';
import 'package:towork/data/platform/device_time_zone.dart';
import 'package:towork/domain/recurrence/recurrence_schedule.dart';
import 'package:towork/domain/jobs/local_job.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';

// All permission, pending, schedule and cancel calls reach the real plugin.
// Only OS tap events are injected here, so navigation checks verify queue
// registration and routing, never lock-screen banner delivery on real hardware.
class _ObservedNativeNotifications extends NativeNotificationService {
  void Function(String?)? open;
  @override
  Future<void> initialize(void Function(String?) onOpen) async {
    open = onOpen;
    await super.initialize(onOpen);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  WidgetController.hitTestWarningShouldBeFatal = true;
  testWidgets('real native queue follows reminder UI, taps and app restart', (
    tester,
  ) async {
    final deviceZone = await readDeviceTimeZone();
    expect(RecurrenceTimeZones.location(deviceZone).name, deviceZone);
    final dir = await Directory(
      '${(await getApplicationSupportDirectory()).path}/notice-test-${DateTime.now().microsecondsSinceEpoch}',
    ).create();
    final dbFile = File('${dir.path}/fixture.sqlite');
    var db = AppDatabase.background(dbFile);
    var service = _ObservedNativeNotifications();
    ProviderContainer? container;
    final prefs = SqliteAppPreferencesStore(db);
    final initial = await prefs.loadOrCreate();
    await prefs.update({
      'notify_morning': false,
      'notify_report': false,
      'language': 'zh',
    }, expectedVersion: initial.version);
    // Isolated databases share an OS application identity. Reserve a high range
    // for this fixture and only clean up its own IDs, never cancelAll().
    await db.customStatement(
      "INSERT INTO sqlite_sequence(name, seq) VALUES ('notification_attempts', ?)",
      [1000000000 + DateTime.now().millisecondsSinceEpoch % 500000000],
    );
    await SqliteWorkspaceCommandStore(db).execute(
      WorkspaceCommand(
        operationId: 'seed',
        actions: [
          WorkspaceMutation(
            actionId: 'a',
            kind: WorkspaceEntityKind.todo,
            entityId: 'notice-todo',
            mutation: WorkspaceMutationKind.create,
            patch: {
              'title': '核验系统提醒',
              'due_at': DateTime.now()
                  .toUtc()
                  .add(const Duration(hours: 3))
                  .toIso8601String(),
              'remind_rules': [
                {'id': 'first', 'offset_minutes': 10},
              ],
            },
          ),
        ],
      ),
    );
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    Future<void> ready(bool Function() check) async {
      final timer = Stopwatch()..start();
      while (!check() && timer.elapsed < const Duration(seconds: 10)) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(check(), isTrue);
    }

    Future<List<int>> ownPending() async => [
      for (final notice in await service.pending())
        if (notice.payload?.contains('notice-todo') == true) notice.id,
    ];
    Future<void> automaticQueue(int count) async {
      final timer = Stopwatch()..start();
      while ((await ownPending()).length != count &&
          timer.elapsed < const Duration(seconds: 10)) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(await ownPending(), hasLength(count));
    }

    try {
      container = ProviderContainer(
        overrides: [
          localDatabaseProvider.overrideWith((ref) async => db),
          notificationServiceProvider.overrideWithValue(service),
          initialAppLocationProvider.overrideWithValue(AppRoutes.todos),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const FreeWorkspaceBootstrap(child: ToWorkApp()),
        ),
      );
      await tester.pumpAndSettle();
      await ready(
        () => container!.read(notificationCoordinatorProvider) != null,
      );
      final worker = container.read(notificationCoordinatorProvider)!;
      await worker.refresh();
      // Opt in on a fresh test device to exercise the native iOS consent
      // dialog. Normal runs must work without showing a system prompt.
      if (Platform.isIOS &&
          const bool.fromEnvironment('NOTIFICATIONS_REQUEST_PERMISSION') &&
          !(await service.inspect()).enabled) {
        expect(await ownPending(), isEmpty);
        await worker.requestPermission().timeout(const Duration(minutes: 1));
      }
      final access = await service.inspect();
      expect(access.supported, isTrue);
      if (Platform.isIOS) {
        expect(access.exact, isTrue);
      }
      expect(worker.current.error, isFalse);
      if (const bool.fromEnvironment('NOTIFICATIONS_REQUIRE_GRANTED')) {
        expect(
          access.enabled,
          isTrue,
          reason: 'Grant OS notification permission before this run',
        );
      }
      final firstIds = await ownPending();
      expect(firstIds, hasLength(access.enabled ? 1 : 0));
      if (access.enabled) {
        await service.cancel(firstIds.single);
        await worker.refresh();
        final repaired = await ownPending();
        expect(repaired, hasLength(1));
        expect(repaired.single, isNot(firstIds.single));
      }
      if (!access.enabled) {
        expect(
          (await worker.jobs.list(type: NotificationCoordinator.type))
              .single
              .status,
          JobStatus.waitingPermission,
        );
      }
      await tap(find.byKey(const ValueKey('notice-todo')));
      await tap(
        find.byWidgetPredicate(
          (w) =>
              w is AppPressable &&
              (w.semanticLabel?.startsWith('提醒，') ?? false),
        ),
      );
      if (!access.enabled) {
        expect(find.text('开启系统通知'), findsOneWidget);
        expect(find.text('系统通知未开启，提醒规则已保留。'), findsOneWidget);
      }
      await tap(find.text('添加提醒'));
      await tap(find.text('前 5 分钟'));
      await ready(
        () => container!.read(todoListProvider).single.remindRules.length == 2,
      );
      await automaticQueue(access.enabled ? 2 : 0);
      await tester.scrollUntilVisible(
        find.byWidgetPredicate(
          (w) => w is TodoCheckbox && w.semanticLabel == '标记完成，核验系统提醒',
        ),
        -250,
        scrollable: find
            .descendant(
              of: find.byType(TodoDetailSheet),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tap(
        find.byWidgetPredicate(
          (w) => w is TodoCheckbox && w.semanticLabel == '标记完成，核验系统提醒',
        ),
      );
      await ready(
        () => container!.read(todoListProvider).single.completedAt != null,
      );
      await automaticQueue(0);
      await tap(
        find.byWidgetPredicate(
          (w) => w is TodoCheckbox && w.semanticLabel == '标记未完成，核验系统提醒',
        ),
      );
      await ready(
        () => container!.read(todoListProvider).single.completedAt == null,
      );
      await automaticQueue(access.enabled ? 2 : 0);

      // Real source payload, injected response callback, real route/detail UI.
      final validPayload = access.enabled
          ? (await service.pending())
                .firstWhere((p) => p.payload?.contains('notice-todo') == true)
                .payload
          : null;
      Navigator.of(tester.element(find.byType(TodoDetailSheet))).pop();
      await tester.pumpAndSettle();
      container.read(appRouterProvider).go(AppRoutes.settings);
      await tester.pumpAndSettle();
      await tap(find.text('通知与提醒设置'));
      expect(find.text('通知与提醒'), findsOneWidget);
      if (Platform.isIOS) {
        expect(find.text('开启精确提醒'), findsNothing);
        expect(find.text('仅前台维护，退出后暂停生成摘要。'), findsOneWidget);
      }
      await tap(
        find.descendant(
          of: find.byType(NotificationDiagnosticsSheet),
          matching: find.text('检查并重试'),
        ),
      );
      expect(worker.current.error, isFalse);
      Navigator.of(tester.element(find.text('通知与提醒'))).pop();
      await tester.pumpAndSettle();

      // Malformed and forged payloads never open a detail sheet.
      service.open!('{"towork":1,"todo_id":42}');
      service.open!('{invalid');
      service.open!(
        '{"towork":1,"job_id":"forged","epoch":99,"todo_id":"notice-todo","kind":"due"}',
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.byType(TodoDetailSheet), findsNothing);

      if (validPayload != null) {
        // Duplicate callbacks for the same (job_id, epoch) open only once.
        service.open!(validPayload);
        service.open!(validPayload);
        await ready(() => find.byType(TodoDetailSheet).evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        expect(find.byType(TodoDetailSheet), findsOneWidget);
        Navigator.of(tester.element(find.byType(TodoDetailSheet))).pop();
        await tester.pumpAndSettle();
        expect(find.byType(TodoDetailSheet), findsNothing);

        // Rescheduling invalidates the old epoch payload.
        final store = SqliteWorkspaceCommandStore(db);
        final currentTodo = (await store.load()).find(
          WorkspaceEntityKind.todo,
          'notice-todo',
        )!;
        await store.execute(
          WorkspaceCommand(
            operationId: 'reschedule-notice-todo',
            actions: [
              WorkspaceMutation(
                actionId: 'r1',
                kind: WorkspaceEntityKind.todo,
                entityId: 'notice-todo',
                expectedVersion: currentTodo.version,
                mutation: WorkspaceMutationKind.update,
                patch: {
                  'due_at': DateTime.now()
                      .toUtc()
                      .add(const Duration(hours: 6))
                      .toIso8601String(),
                },
              ),
            ],
          ),
        );
        await worker.refresh();
        await automaticQueue(2);
        service.open!(validPayload);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(find.byType(TodoDetailSheet), findsNothing);
        expect(container.read(todoListProvider), hasLength(1));
      }

      // Simulate app restart against the same SQLite database and OS queue.
      worker.setActive(false);
      await worker.refresh();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      container.dispose();
      container = null;
      await db.close();

      db = AppDatabase.background(dbFile);
      service = _ObservedNativeNotifications();
      container = ProviderContainer(
        overrides: [
          localDatabaseProvider.overrideWith((ref) async => db),
          notificationServiceProvider.overrideWithValue(service),
          initialAppLocationProvider.overrideWithValue(AppRoutes.todos),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const FreeWorkspaceBootstrap(child: ToWorkApp()),
        ),
      );
      await tester.pumpAndSettle();
      await ready(
        () => container!.read(notificationCoordinatorProvider) != null,
      );
      final restartedWorker = container.read(notificationCoordinatorProvider)!;
      await restartedWorker.refresh();
      expect(restartedWorker.current.error, isFalse);
      final afterRestartPending = await ownPending();
      expect(afterRestartPending, hasLength(access.enabled ? 2 : 0));
      expect((await service.pending()).length, lessThanOrEqualTo(60));
      if (access.enabled) {
        // Removing one OS registration is repaired on next reconcile.
        await service.cancel(afterRestartPending.first);
        await restartedWorker.refresh();
        await automaticQueue(2);
      } else {
        expect(
          container.read(todoListProvider).single.remindRules,
          hasLength(2),
        );
      }
      expect(tester.takeException(), isNull);
      debugPrint(
        'native notifications [${Platform.operatingSystem}]: '
        'enabled=${access.enabled}, exact=${access.exact}, '
        'registered=${afterRestartPending.length}; '
        'OS queue registration, tap validation and restart verified '
        '(lock-screen delivery requires physical device observation)',
      );
    } finally {
      final worker = container?.read(notificationCoordinatorProvider);
      worker?.setActive(false);
      await worker?.refresh();
      final attempts = await db.select(db.notificationAttempts).get();
      for (final attempt in attempts) {
        await service.cancel(attempt.id);
      }
      await tester.pumpWidget(const SizedBox());
      container?.dispose();
      service.open?.call('{"towork":1,"todo_id":"notice-todo"}');
      await db.close();
      await dir.delete(recursive: true);
    }
  });
}
