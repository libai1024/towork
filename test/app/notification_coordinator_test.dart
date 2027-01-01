import 'package:towork/app/reminder_wording.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/notification_coordinator.dart';
import 'package:towork/app/notification_open_handler.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/domain/models/todo.dart' show defaultTodoDeadline;
import 'package:towork/domain/reports/monthly_review_target.dart';
import 'package:towork/data/local/workspace_model_codec.dart';
import 'package:towork/domain/workspace/todo_field_edit.dart';
import 'package:towork/data/jobs/local_job_store.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/jobs/local_job.dart';
import 'package:towork/domain/notifications/notification_service.dart';
import 'package:towork/domain/notifications/reminder_plans.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

import '../support/free/fake_notifications.dart';

void main() {
  late Directory dir;
  late File file;
  late AppDatabase db;
  late LocalJobStore jobs;
  late FakeNotifications native;
  late NotificationCoordinator worker;
  late DateTime now;
  Future<void> prefs(Map<String, Object?> changes) async {
    final store = SqliteAppPreferencesStore(db);
    final current = await store.loadOrCreate();
    await store.update(changes, expectedVersion: current.version);
  }

  Future<void> todo({
    String id = 't',
    Map<String, Object?> patch = const {},
    bool deleting = false,
  }) async {
    final store = SqliteWorkspaceCommandStore(db);
    final old = (await store.load()).find(WorkspaceEntityKind.todo, id);
    await store.execute(
      WorkspaceCommand(
        operationId: newWorkspaceId('test'),
        actions: [
          WorkspaceMutation(
            actionId: 'a',
            kind: WorkspaceEntityKind.todo,
            entityId: id,
            expectedVersion: old?.version,
            mutation: deleting
                ? WorkspaceMutationKind.delete
                : old == null
                ? WorkspaceMutationKind.create
                : WorkspaceMutationKind.update,
            patch: deleting
                ? {}
                : old == null
                ? {
                    'title': '提醒待办',
                    'due_at': now
                        .add(const Duration(hours: 1))
                        .toIso8601String(),
                    'remind_rules': [
                      {'id': 'r', 'offset_minutes': 10},
                    ],
                    ...patch,
                  }
                : patch,
          ),
        ],
      ),
    );
  }

  setUp(() async {
    now = DateTime.utc(2026, 9, 24);
    dir = await Directory.systemTemp.createTemp('notification-test');
    file = File('${dir.path}/db.sqlite');
    db = AppDatabase.background(file);
    jobs = LocalJobStore(db, clock: () => now, jitter: () => 0);
    native = FakeNotifications();
    worker = NotificationCoordinator(
      jobs,
      native,
      onOpen: (_) {},
      clock: () => now,
      automatic: false,
    );
    await prefs({'notify_morning': false, 'notify_report': false});
  });
  tearDown(() async {
    worker.dispose();
    await db.close();
    await dir.delete(recursive: true);
  });
  test('a date-only deadline schedules evening alerts and clearing leaves fixed alerts intact', () async {
    now = DateTime(2026, 11, 1, 9).toUtc();
    final fixed = DateTime(2026, 11, 1, 10).toUtc();
    await todo(
      patch: {
        'due_at': defaultTodoDeadline(now).toUtc().toIso8601String(),
        'remind_rules': [
          {'id': 'due', 'offset_minutes': 0},
          {'id': 'before', 'offset_minutes': 15},
          {'id': 'fixed', 'absolute_at': fixed.toIso8601String()},
        ],
      },
    );
    await worker.refresh();
    expect(
      native.notices.values.map((notice) => notice.at),
      unorderedEquals([
        DateTime(2026, 11, 1, 18).toUtc(),
        DateTime(2026, 11, 1, 17, 45).toUtc(),
        fixed,
      ]),
    );
    final snapshot = await SqliteWorkspaceCommandStore(db).load();
    await todo(
      patch: const TodoFieldEdit.reschedule(null)
          .patch(workspaceTodo(snapshot.todos.single)),
    );
    await worker.refresh();
    expect(native.notices.values.single.at, fixed);
    await todo(
      patch: {'due_at': DateTime(2026, 11, 2, 9).toUtc().toIso8601String()},
    );
    await worker.refresh();
    expect(native.notices.values.single.at, fixed);
  });

  test('schedule, source changes, completion and undo reconcile without repeating unchanged requests', () async {
    await todo();
    await worker.refresh();
    expect(native.notices, hasLength(1));
    final oldId = native.notices.keys.single;
    expect(
      native.notices.values.single.at,
      now.add(const Duration(minutes: 50)),
    );
    await worker.refresh();
    expect(native.schedules, 1);
    await todo(
      patch: {'due_at': now.add(const Duration(hours: 2)).toIso8601String()},
    );
    await worker.refresh();
    expect(native.notices, hasLength(1));
    expect(native.cancelled, contains(oldId));
    await todo(patch: {'status': 'done'});
    await worker.refresh();
    expect(native.notices, isEmpty);
    await todo(patch: {'status': 'pending'});
    await worker.refresh();
    expect(native.notices, hasLength(1));
    await todo(deleting: true);
    await worker.refresh();
    expect(native.notices, isEmpty);
  });
  test('permission denied keeps data and waiting jobs; granting schedules without prompting at startup', () async {
    native.access = const NotificationAccess(enabled: false, exact: false);
    await todo();
    await worker.refresh();
    expect(native.permissionRequests, 0);
    expect(native.schedules, 0);
    expect(
      (await jobs.list(type: NotificationCoordinator.type)).single.status,
      JobStatus.waitingPermission,
    );
    await worker.requestPermission();
    expect(native.permissionRequests, 1);
    expect(native.notices, hasLength(1));
    native.access = const NotificationAccess(enabled: false, exact: false);
    await worker.refresh();
    expect(native.notices, isEmpty);
    expect((await SqliteWorkspaceCommandStore(db).load()).todos, hasLength(1));
  });
  test('restored permission removes hidden, cancelled requests before rescheduling', () async {
    await todo(id: 'early');
    await todo(
      id: 'later',
      patch: {'due_at': now.add(const Duration(hours: 2)).toIso8601String()},
    );
    await worker.refresh();
    final hidden = Map.of(native.notices);
    expect(hidden, hasLength(2));
    native.access = const NotificationAccess(enabled: false, exact: false);
    await worker.refresh();
    expect(native.notices, isEmpty);

    // iOS can hide the queue while permission is off, then return old requests.
    now = now.add(const Duration(hours: 1));
    native.access = const NotificationAccess(enabled: true, exact: false);
    native.notices.addAll(hidden);
    await worker.refresh();
    expect(worker.current.error, isFalse);
    expect(native.notices, hasLength(1));
    expect(hidden.containsKey(native.notices.keys.single), isFalse);
    expect(
      native.notices.values.single.at,
      now.add(const Duration(minutes: 50)),
    );
    await worker.refresh();
    expect(native.schedules, 3);
    expect(worker.current.registered, 1);
  });
  test('a revoked alert that reappears after its deadline is retired after restart', () async {
    await todo();
    await worker.refresh();
    final old = native.notices.entries.single;
    now = now.add(const Duration(hours: 1));
    native.access = const NotificationAccess(enabled: false, exact: false);
    await worker.refresh();
    worker.dispose();
    await db.close();
    db = AppDatabase.background(file);
    jobs = LocalJobStore(db, clock: () => now);
    worker = NotificationCoordinator(
      jobs,
      native,
      onOpen: (_) {},
      clock: () => now,
      automatic: false,
    );
    native.access = const NotificationAccess(enabled: true, exact: false);
    native.delivered[old.key] = old.value.payload;
    final handler = NotificationOpenHandler(
      jobs,
      onNavigate: (_) => fail('obsolete tap'),
      clock: () => now,
    );
    expect(
      await handler.handle(old.value.payload),
      NotificationOpenResult.ignoredStale,
    );
    await worker.refresh();
    expect(native.delivered, isEmpty);
    expect(native.notices, isEmpty);
    expect(native.schedules, 1);
    expect(worker.current.registered, 0);
  });
  test(
    'retired OS IDs cannot cancel unrelated or newer notifications',
    () async {
      await todo();
      await worker.refresh();
      final old = native.notices.entries.single;
      final payload = jsonDecode(old.value.payload) as Map;
      await todo(patch: {'status': 'done'});
      await worker.refresh();
      native.cancelled.clear();
      native.delivered[old.key + 100] = old.value.payload;
      for (final other in [
        '{}',
        jsonEncode({...payload, 'job_id': 'other_workspace'}),
        jsonEncode({...payload, 'epoch': (payload['epoch'] as int) + 1}),
      ]) {
        native.delivered[old.key] = other;
        await worker.refresh();
        expect(native.delivered, hasLength(2));
        expect(native.cancelled, isEmpty);
      }
    },
  );
  test('failed acknowledgement cancels uncertain own ID and retries with a fresh identity', () async {
    await todo();
    native.failAfterSchedule = true;
    await worker.refresh();
    expect(native.notices, isEmpty);
    expect(worker.current.failed, 1);
    final old = native.cancelled.single;
    now = now.add(const Duration(seconds: 31));
    await worker.refresh();
    expect(native.notices, hasLength(1));
    expect(native.notices.keys.single, isNot(old));
  });
  test('late old worker cannot cancel or overwrite a newer registration after source changes', () async {
    await todo();
    var fired = false;
    final newer = NotificationCoordinator(
      jobs,
      native,
      onOpen: (_) {},
      clock: () => now,
      automatic: false,
    );
    native.beforeSchedule = () async {
      if (fired) return;
      fired = true;
      await todo(patch: {'title': '更新后的提醒'});
      await newer.refresh();
    };
    try {
      await worker.refresh();
      expect(native.notices, hasLength(1));
      expect(native.notices.values.single.body, '更新后的提醒');
      expect(
        (await jobs.list(type: NotificationCoordinator.type)).single.status,
        JobStatus.succeeded,
      );
    } finally {
      newer.dispose();
    }
  });
  test('missing OS registrations are repaired after reopen, not mistaken for delivery', () async {
    await todo();
    await worker.refresh();
    final old = native.notices.keys.single;
    native.notices.clear();
    worker.dispose();
    await db.close();
    db = AppDatabase.background(file);
    jobs = LocalJobStore(db, clock: () => now);
    worker = NotificationCoordinator(
      jobs,
      native,
      onOpen: (_) {},
      clock: () => now,
      automatic: false,
    );
    await worker.refresh();
    expect(native.notices, hasLength(1));
    expect(native.notices.keys.single, isNot(old));
  });
  test(
    'mismatched OS payload is repaired even if the notification ID exists',
    () async {
      await todo();
      await worker.refresh();
      final id = native.notices.keys.single;
      final notice = native.notices[id]!;
      native.notices[id] = (
        at: notice.at,
        title: notice.title,
        body: notice.body,
        payload: '{}',
        exact: notice.exact,
      );
      await worker.refresh();
      expect(native.notices, hasLength(1));
      expect(native.notices.keys.single, isNot(id));
      expect(native.cancelled, contains(id));
    },
  );
  test(
    'outside-horizon rules stay deferred and enter the rolling window later',
    () async {
      await todo(
        patch: {'due_at': now.add(const Duration(days: 35)).toIso8601String()},
      );
      await worker.refresh();
      expect(native.notices, isEmpty);
      expect(worker.current.deferred, 1);
      now = now.add(const Duration(days: 6));
      await worker.refresh();
      expect(native.notices, hasLength(1));
      expect(worker.current.deferred, 0);
    },
  );
  test('past reminders are not backfilled; empty rules remain off, globals cancel, only due can be exact', () async {
    await todo(
      patch: {
        'due_at': now.subtract(const Duration(hours: 1)).toIso8601String(),
      },
    );
    await worker.refresh();
    expect(native.notices, isEmpty);
    await todo(
      patch: {
        'due_at': now.add(const Duration(hours: 1)).toIso8601String(),
        'remind_rules': <Object?>[],
      },
    );
    await worker.refresh();
    expect(native.notices, isEmpty);
    await todo(
      patch: {
        'remind_rules': [
          {'id': 'r', 'offset_minutes': 0},
        ],
      },
    );
    await worker.requestExactPermission();
    expect(native.notices.values.single.exact, isTrue);
    await prefs({'notify_morning': true});
    await worker.refresh();
    expect(
      native.notices.values
          .where((n) => n.title == '每日待办摘要')
          .every((n) => !n.exact),
      isTrue,
    );
    await prefs({
      'notify_due': false,
      'notify_morning': false,
      'notify_report': false,
    });
    await worker.refresh();
    expect(native.notices, isEmpty);
  });
  test(
    'rolling queue is bounded and completion admits the next candidate',
    () async {
      for (var i = 0; i < 65; i++) {
        await todo(
          id: 't$i',
          patch: {'due_at': now.add(Duration(hours: i + 1)).toIso8601String()},
        );
      }
      await worker.refresh();
      expect(native.notices, hasLength(60));
      expect(worker.current.deferred, 5);
      await todo(id: 't0', patch: {'status': 'done'});
      await worker.refresh();
      expect(native.notices, hasLength(60));
      expect(worker.current.deferred, 4);
    },
  );
  test('absolute and relative duplicate times collapse, missing due skips only relative rule', () async {
    final at = now.add(const Duration(hours: 1));
    await todo(
      patch: {
        'due_at': null,
        'remind_rules': [
          {'id': 'relative', 'offset_minutes': 5},
          {'id': 'a', 'absolute_at': at.toIso8601String()},
          {'id': 'b', 'absolute_at': at.toIso8601String()},
        ],
      },
    );
    final plans = reminderPlans(
      await SqliteWorkspaceCommandStore(db).load(),
      const AppPreferences(notifyMorning: false, notifyReport: false),
      now,
      reminderWording('zh'),
    );
    expect(plans, hasLength(1));
    expect(plans.single.at, at);
    await worker.refresh();
    expect(native.notices, hasLength(1));
  });
  test(
    'oversized imported offsets cannot wrap into a near-future reminder',
    () async {
      await todo(
        patch: {
          'remind_rules': [
            {'id': 'huge', 'offset_minutes': 9223372036854775807},
          ],
        },
      );
      await worker.refresh();
      expect(worker.current.error, isFalse);
      expect(native.notices, isEmpty);
    },
  );

  test('70 in-window candidates with digests, same-timestamp order and outside-30-day rules cap at 60 and replenish after 10 invalidate', () async {
    now = DateTime(2026, 9, 24, 6);
    await prefs({
      'notify_morning': true,
      'morning_hour': 8,
      'morning_minute': 0,
    });
    final morning0 = DateTime(2026, 9, 24, 8).toUtc();

    // Past reminder: must never be backfilled.
    await todo(
      id: 'past_only',
      patch: {
        'due_at': now
            .toUtc()
            .subtract(const Duration(hours: 2))
            .toIso8601String(),
        'remind_rules': [
          {'id': 'r', 'offset_minutes': 0},
        ],
      },
    );

    // Earliest 10 in-window due reminders (all before day-0 morning digest).
    for (var i = 0; i < 10; i++) {
      await todo(
        id: 'early_${i.toString().padLeft(2, '0')}',
        patch: {
          'due_at': now
              .toUtc()
              .add(Duration(minutes: 10 * (i + 1)))
              .toIso8601String(),
          'remind_rules': [
            {'id': 'r', 'offset_minutes': 0},
          ],
        },
      );
    }

    // Same-timestamp reminders sharing the exact timestamp as day-0 digest.
    for (final id in ['tie_c', 'tie_a', 'tie_b']) {
      await todo(
        id: id,
        patch: {
          'due_at': morning0.toIso8601String(),
          'remind_rules': [
            {'id': 'r', 'offset_minutes': 0},
          ],
        },
      );
    }

    // Remaining 50 in-window due reminders (10 + 3 + 50 + 7 digests = 70).
    for (var i = 0; i < 50; i++) {
      await todo(
        id: 'mid_${i.toString().padLeft(2, '0')}',
        patch: {
          'due_at': morning0
              .add(Duration(hours: (i + 1) * 12))
              .toIso8601String(),
          'remind_rules': [
            {'id': 'r', 'offset_minutes': 0},
          ],
        },
      );
    }

    // 3 outside-30-day reminders: kept in DB, deferred until entering window.
    for (var i = 0; i < 3; i++) {
      await todo(
        id: 'far_$i',
        patch: {
          'due_at': now
              .toUtc()
              .add(Duration(days: 31 + i * 3))
              .toIso8601String(),
          'remind_rules': [
            {'id': 'r', 'offset_minutes': 0},
          ],
        },
      );
    }

    var peakPending = 0;
    native.beforeSchedule = () async {
      final afterAdd = native.notices.length + 1;
      if (afterAdd > peakPending) peakPending = afterAdd;
    };

    Future<List<ReminderPlan>> futurePlans() async {
      final snapshot = await SqliteWorkspaceCommandStore(db).load();
      final currentPrefs = await SqliteAppPreferencesStore(db).loadOrCreate();
      final all = reminderPlans(
        snapshot,
        currentPrefs,
        now,
        reminderWording(currentPrefs.language),
      );
      return all.where((p) => p.at.isAfter(now.toUtc())).toList();
    }

    Future<List<String>> registeredKeys() async {
      final byId = {
        for (final job in await jobs.list(type: NotificationCoordinator.type))
          job.id: job,
      };
      final result = <({DateTime at, String key})>[];
      for (final notice in native.notices.values) {
        final decoded = jsonDecode(notice.payload) as Map;
        final job = byId[decoded['job_id'] as String]!;
        result.add((at: notice.at, key: job.uniqueKey));
      }
      result.sort(
        (a, b) => a.at == b.at ? a.key.compareTo(b.key) : a.at.compareTo(b.at),
      );
      return [for (final item in result) item.key];
    }

    final firstPlans = await futurePlans();
    final firstInWindow = firstPlans
        .where((p) => !p.at.isAfter(now.toUtc().add(const Duration(days: 30))))
        .toList();
    expect(firstInWindow, hasLength(70));
    expect(firstPlans.length - firstInWindow.length, 3);

    await worker.refresh();
    expect(native.notices, hasLength(60));
    expect(peakPending, lessThanOrEqualTo(60));
    expect(worker.current.registered, 60);
    expect(worker.current.deferred, 13);

    final round1Keys = await registeredKeys();
    expect(round1Keys, firstInWindow.take(60).map((p) => p.key).toList());
    // Same-timestamp order puts morning digest before todo:tie_a/b/c by key.
    final tieStart = round1Keys.indexOf('morning:2026-9-24');
    expect(tieStart, 10);
    expect(round1Keys.sublist(tieStart, tieStart + 4), [
      'morning:2026-9-24',
      'todo:tie_a:rule:r',
      'todo:tie_b:rule:r',
      'todo:tie_c:rule:r',
    ]);
    expect(round1Keys, isNot(contains('todo:past_only:rule:r')));
    expect(round1Keys, isNot(contains('todo:far_0:rule:r')));

    // Invalidate earliest 10 (5 completed + 5 reminder rules cleared).
    for (var i = 0; i < 5; i++) {
      await todo(
        id: 'early_${i.toString().padLeft(2, '0')}',
        patch: {'status': 'done'},
      );
    }
    for (var i = 5; i < 10; i++) {
      await todo(
        id: 'early_${i.toString().padLeft(2, '0')}',
        patch: {'remind_rules': <Object?>[]},
      );
    }

    await worker.refresh();
    expect(native.notices, hasLength(60));
    expect(peakPending, lessThanOrEqualTo(60));
    expect(worker.current.registered, 60);
    expect(worker.current.deferred, 3);

    final round2Keys = await registeredKeys();
    expect(round2Keys.toSet(), hasLength(60));
    expect(round2Keys, firstInWindow.skip(10).map((p) => p.key).toList());
    expect(round2Keys, isNot(contains('todo:past_only:rule:r')));
    expect(round2Keys, isNot(contains('todo:far_0:rule:r')));
  });

  test('cold-start and runtime tap handler verifies job epoch and target, consumes once, and guards reschedule, deletion and invalid payloads', () async {
    now = DateTime(2026, 9, 24, 6);
    await prefs({
      'notify_morning': true,
      'morning_hour': 8,
      'morning_minute': 0,
    });
    await todo(
      id: 'valid_todo',
      patch: {
        'due_at': now.toUtc().add(const Duration(hours: 1)).toIso8601String(),
      },
    );
    await todo(
      id: 'rescheduled_before_reconcile',
      patch: {
        'due_at': now.toUtc().add(const Duration(hours: 2)).toIso8601String(),
      },
    );
    await todo(
      id: 'rescheduled_after_reconcile',
      patch: {
        'due_at': now.toUtc().add(const Duration(hours: 3)).toIso8601String(),
      },
    );
    await todo(
      id: 'completed_todo',
      patch: {
        'due_at': now.toUtc().add(const Duration(hours: 4)).toIso8601String(),
      },
    );
    await todo(
      id: 'deleted_todo',
      patch: {
        'due_at': now.toUtc().add(const Duration(hours: 5)).toIso8601String(),
      },
    );
    await worker.refresh();

    String payloadForTodo(String id) => native.notices.values
        .firstWhere((n) => (jsonDecode(n.payload) as Map)['todo_id'] == id)
        .payload;
    final validPayload = payloadForTodo('valid_todo');
    final beforeReconcilePayload = payloadForTodo(
      'rescheduled_before_reconcile',
    );
    final afterReconcilePayload = payloadForTodo('rescheduled_after_reconcile');
    final completedPayload = payloadForTodo('completed_todo');
    final deletedPayload = payloadForTodo('deleted_todo');
    final morningPayload = native.notices.values
        .firstWhere((n) => (jsonDecode(n.payload) as Map)['kind'] == 'morning')
        .payload;

    final opened = <String>[];
    final handler = NotificationOpenHandler(
      jobs,
      onNavigate: opened.add,
      clock: () => now,
    );

    // Invalid, malformed, or forged payloads are ignored.
    final validMap = (jsonDecode(validPayload) as Map).cast<String, Object?>();
    for (final bad in [
      null,
      '',
      '{invalid',
      '[]',
      '{"towork":2,"job_id":"j","epoch":1,"todo_id":"valid_todo","kind":"due"}',
      '{"towork":1,"todo_id":"valid_todo","kind":"due"}',
      jsonEncode({...validMap, 'epoch': 999}),
      jsonEncode({...validMap, 'job_id': 'unknown-job'}),
      jsonEncode({...validMap, 'todo_id': 'other_todo'}),
      jsonEncode({...validMap, 'kind': 'unknown'}),
    ]) {
      expect(
        await handler.handle(bad),
        NotificationOpenResult.ignoredInvalid,
        reason: 'payload $bad should be ignored',
      );
    }
    expect(opened, isEmpty);

    // Valid target opens once even if cold-start and foreground both fire.
    expect(
      await handler.handle(validPayload),
      NotificationOpenResult.openedTodo,
    );
    expect(
      await handler.handle(validPayload),
      NotificationOpenResult.ignoredDuplicate,
    );
    expect(opened, hasLength(1));
    expect(
      Uri.parse(opened.single).queryParameters['notificationTodo'],
      'valid_todo',
    );

    // Valid morning digest opens once and deduplicates repeat delivery.
    expect(
      await handler.handle(morningPayload),
      NotificationOpenResult.openedMorning,
    );
    expect(
      await handler.handle(morningPayload),
      NotificationOpenResult.ignoredDuplicate,
    );
    expect(opened, hasLength(2));
    expect(
      Uri.parse(opened.last).queryParameters['notificationKind'],
      'morning',
    );

    // Rescheduled BEFORE coordinator reconciles: old payload is ignored.
    await todo(
      id: 'rescheduled_before_reconcile',
      patch: {
        'due_at': now.toUtc().add(const Duration(hours: 9)).toIso8601String(),
      },
    );
    expect(
      await handler.handle(beforeReconcilePayload),
      NotificationOpenResult.ignoredStale,
    );
    expect(opened, hasLength(2));

    // Rescheduled, completed, and deleted AFTER reconcile.
    await todo(
      id: 'rescheduled_after_reconcile',
      patch: {
        'due_at': now.toUtc().add(const Duration(hours: 10)).toIso8601String(),
      },
    );
    await todo(id: 'completed_todo', patch: {'status': 'done'});
    await todo(id: 'deleted_todo', deleting: true);
    await worker.refresh();

    expect(
      await handler.handle(afterReconcilePayload),
      NotificationOpenResult.ignoredStale,
    );
    expect(
      await handler.handle(completedPayload),
      NotificationOpenResult.ignoredStale,
    );
    expect(opened, hasLength(2));

    // New epoch payload after reschedule opens normally once.
    final newRescheduledPayload = payloadForTodo('rescheduled_after_reconcile');
    expect(newRescheduledPayload, isNot(afterReconcilePayload));
    expect(
      await handler.handle(newRescheduledPayload),
      NotificationOpenResult.openedTodo,
    );
    expect(opened, hasLength(3));
    expect(
      Uri.parse(opened.last).queryParameters['notificationTodo'],
      'rescheduled_after_reconcile',
    );

    // Deleted todo routes to controlled missing-target notification once
    // and never recreates the deleted task.
    final todoCountBeforeDeletedTap = (await SqliteWorkspaceCommandStore(
      db,
    ).load()).todos.length;
    expect(
      await handler.handle(deletedPayload),
      NotificationOpenResult.missingTarget,
    );
    expect(
      await handler.handle(deletedPayload),
      NotificationOpenResult.ignoredDuplicate,
    );
    expect(opened, hasLength(4));
    expect(
      Uri.parse(opened.last).queryParameters['notificationTodo'],
      'deleted_todo',
    );
    final afterSnapshot = await SqliteWorkspaceCommandStore(db).load();
    expect(afterSnapshot.todos, hasLength(todoCountBeforeDeletedTap));
    expect(
      afterSnapshot.find(WorkspaceEntityKind.todo, 'deleted_todo')?.isDeleted,
      isTrue,
    );
  });

  test('payload and route contracts parse legacy todo, new monthly review, and reject wrong epoch or invalid year-month', () {
    // 1. Legacy todo payloads (explicit kind=due and legacy omitted kind).
    final dueExplicit = parseNotificationPayload(
      '{"towork":1,"job_id":"job_due","epoch":2,"todo_id":"todo_1","kind":"due"}',
    );
    expect(dueExplicit, isA<TodoNotificationTarget>());
    expect((dueExplicit! as TodoNotificationTarget).todoId, 'todo_1');
    expect(dueExplicit.jobId, 'job_due');
    expect(dueExplicit.epoch, 2);

    final dueLegacy = parseNotificationPayload(
      '{"towork":1,"job_id":"job_old","epoch":0,"todo_id":"todo_legacy"}',
    );
    expect(dueLegacy, isA<TodoNotificationTarget>());
    expect((dueLegacy! as TodoNotificationTarget).todoId, 'todo_legacy');

    // 2. New monthly review payload and route request.
    final review = parseNotificationPayload(
      '{"towork":1,"job_id":"job_m4","epoch":3,"kind":"monthly_review","target_month":"2026-12","timezone":"Asia/Shanghai"}',
    );
    expect(review, isA<MonthlyReviewNotificationTarget>());
    final monthly = review! as MonthlyReviewNotificationTarget;
    expect(monthly.jobId, 'job_m4');
    expect(monthly.epoch, 3);
    expect(monthly.period.ym, '2026-12');
    expect(monthly.timezone, 'Asia/Shanghai');

    final routeUrl = AppRoutes.monthlyReview(
      targetMonth: '2026-12',
      jobId: 'job_m4',
      epoch: 3,
      timezone: 'Asia/Shanghai',
      noticeToken: 'open_1',
    );
    final parsedRoute = MonthlyReviewRouteRequest.tryParseUri(
      Uri.parse(routeUrl),
    );
    expect(parsedRoute, isNotNull);
    expect(parsedRoute!.period.ym, '2026-12');
    expect(parsedRoute.jobId, 'job_m4');
    expect(parsedRoute.epoch, 3);
    expect(parsedRoute.timezone, 'Asia/Shanghai');
    expect(parsedRoute.noticeToken, 'open_1');

    // 3. Wrong or malformed epochs.
    for (final badEpoch in [
      '{"towork":1,"job_id":"job_m4","epoch":-1,"kind":"monthly_review","target_month":"2026-12"}',
      '{"towork":1,"job_id":"job_m4","epoch":"3","kind":"monthly_review","target_month":"2026-12"}',
      '{"towork":1,"job_id":"job_m4","kind":"monthly_review","target_month":"2026-12"}',
    ]) {
      expect(parseNotificationPayload(badEpoch), isNull, reason: badEpoch);
    }
    expect(
      MonthlyReviewRouteRequest.tryParseUri(
        Uri.parse('/reports?reviewMonth=2026-12&jobId=job_m4&epoch=-1'),
      ),
      isNull,
    );
    expect(
      MonthlyReviewRouteRequest.tryParseUri(
        Uri.parse('/reports?reviewMonth=2026-12&jobId=job_m4'),
      ),
      isNull,
    );

    // 4. Invalid year-months, invalid timezones, or mixed todo/review fields.
    for (final badMonth in [
      '{"towork":1,"job_id":"j","epoch":1,"kind":"monthly_review","target_month":"2026-13"}',
      '{"towork":1,"job_id":"j","epoch":1,"kind":"monthly_review","target_month":"2026-00"}',
      '{"towork":1,"job_id":"j","epoch":1,"kind":"monthly_review","target_month":"2026-1"}',
      '{"towork":1,"job_id":"j","epoch":1,"kind":"monthly_review","target_month":"1969-12"}',
      '{"towork":1,"job_id":"j","epoch":1,"kind":"monthly_review","target_month":"2026-12-01"}',
      '{"towork":1,"job_id":"j","epoch":1,"kind":"monthly_review"}',
      '{"towork":1,"job_id":"j","epoch":1,"kind":"monthly_review","target_month":"2026-12","todo_id":"t1"}',
      '{"towork":1,"job_id":"j","epoch":1,"kind":"monthly_review","target_month":"2026-12","timezone":"Mars/Base"}',
    ]) {
      expect(parseNotificationPayload(badMonth), isNull, reason: badMonth);
    }
    for (final badUri in [
      '/reports?reviewMonth=2026-13',
      '/reports?reviewMonth=2026-00',
      '/reports?reviewMonth=2026-1',
      '/reports?reviewMonth=2026-12&timezone=Mars/Base',
    ]) {
      expect(
        MonthlyReviewRouteRequest.tryParseUri(Uri.parse(badUri)),
        isNull,
        reason: badUri,
      );
    }
    expect(
      () => AppRoutes.monthlyReview(targetMonth: '2026-13'),
      throwsArgumentError,
    );
  });

  test('monthly 1st review shares the 30-day/60-item quota, toggles and replenishes across months without pre-generating reports', () async {
    now = DateTime.utc(2026, 12, 25, 2); // 2026-12-25 10:00 Asia/Shanghai
    worker.dispose();
    worker = NotificationCoordinator(
      jobs,
      native,
      onOpen: (_) {},
      clock: () => now,
      automatic: false,
      deviceTimezone: () async => 'Asia/Shanghai',
    );
    await prefs({'notify_due': true, 'notify_report': true});
    await worker.refresh();

    // Scheduled for 2027-01-01 09:00 Asia/Shanghai (2027-01-01T01:00:00Z).
    expect(native.notices, hasLength(1));
    final janNotice = native.notices.values.single;
    expect(janNotice.at, DateTime.utc(2027, 1, 1, 1));
    expect(janNotice.exact, isFalse);
    final janPayload = jsonDecode(janNotice.payload) as Map<String, Object?>;
    expect(janPayload['kind'], 'monthly_review');
    expect(janPayload['target_month'], '2026-12');
    expect(janPayload['timezone'], 'Asia/Shanghai');

    // Re-refreshing does not duplicate OS scheduling and generates 0 reports.
    final schedulesAfterFirst = native.schedules;
    await worker.refresh();
    expect(native.schedules, schedulesAfterFirst);
    expect(await SqliteReportStore(db).list(), isEmpty);

    // Turning off notify_report cancels OS registration; re-enabling increments epoch.
    final firstJobId = janPayload['job_id']! as String;
    final firstEpoch = janPayload['epoch']! as int;
    await prefs({'notify_report': false});
    await worker.refresh();
    expect(native.notices, isEmpty);

    await prefs({'notify_report': true});
    await worker.refresh();
    expect(native.notices, hasLength(1));
    final reenabledPayload = jsonDecode(
      native.notices.values.single.payload,
    ) as Map<String, Object?>;
    expect(reenabledPayload['job_id'], firstJobId);
    expect(reenabledPayload['epoch']! as int, greaterThan(firstEpoch));
    final savedJanTapPayload = native.notices.values.single.payload;

    // Shared 60-item cap: 60 earlier due reminders defer the Jan 1 review notice.
    for (var i = 0; i < 60; i++) {
      await todo(
        id: 'cap_$i',
        patch: {
          'due_at': now.add(Duration(hours: i + 1)).toIso8601String(),
          'remind_rules': [
            {'id': 'r', 'offset_minutes': 0},
          ],
        },
      );
    }
    await worker.refresh();
    expect(native.notices, hasLength(60));
    expect(
      native.notices.values.any(
        (n) => (jsonDecode(n.payload) as Map)['kind'] == 'monthly_review',
      ),
      isFalse,
    );
    expect(worker.current.deferred, 1);

    // Completing one due task admits the monthly review notice back into the 60 cap.
    await todo(id: 'cap_0', patch: {'status': 'done'});
    await worker.refresh();
    expect(native.notices, hasLength(60));
    expect(
      native.notices.values.any(
        (n) => (jsonDecode(n.payload) as Map)['kind'] == 'monthly_review',
      ),
      isTrue,
    );
    await prefs({'notify_due': false});
    await worker.refresh();
    expect(native.notices, hasLength(1));
    final validJanPayload = native.notices.values.single.payload;

    // Cross-month replenishment: in February, March 1 (reviewing 2027-02) is
    // scheduled while the already-delivered Jan 1 (2026-12) job remains valid.
    // The platform removes fired notifications from the pending queue.
    native.notices.removeWhere(
      (_, notice) => notice.payload == validJanPayload,
    );
    now = DateTime.utc(2027, 2, 10, 2);
    await worker.refresh();
    expect(native.notices, hasLength(1));
    final marPayload = jsonDecode(
      native.notices.values.single.payload,
    ) as Map<String, Object?>;
    expect(marPayload['target_month'], '2027-02');
    expect(await SqliteReportStore(db).list(), isEmpty);

    // Delayed tap in February on the Jan 1 notification still opens 2026-12,
    // deduplicates cold-start/runtime repeat callbacks, and rejects stale epochs.
    final opened = <String>[];
    final handler = NotificationOpenHandler(
      jobs,
      onNavigate: opened.add,
      clock: () => now,
      inspectAccess: () async => native.access,
    );

    // Stale epoch from before toggle-off / 60-cap churn is rejected.
    expect(
      await handler.handle(savedJanTapPayload),
      NotificationOpenResult.ignoredStale,
    );
    expect(opened, isEmpty);

    // Legitimate Jan 1 payload opens 2026-12 once, duplicate callback ignored.
    expect(
      await handler.handle(validJanPayload),
      NotificationOpenResult.openedMonthlyReview,
    );
    expect(
      await handler.handle(validJanPayload),
      NotificationOpenResult.ignoredDuplicate,
    );
    expect(opened, hasLength(1));
    final openedRequest = MonthlyReviewRouteRequest.tryParseUri(
      Uri.parse(opened.single),
    );
    expect(openedRequest, isNotNull);
    expect(openedRequest!.period.ym, '2026-12');
    expect(openedRequest.timezone, 'Asia/Shanghai');

    // Revoking OS notification permission blocks tapping remaining notices.
    final marTapPayload = native.notices.values.single.payload;
    native.access = const NotificationAccess(enabled: false, exact: false);
    expect(
      await handler.handle(marTapPayload),
      NotificationOpenResult.ignoredStale,
    );
    expect(opened, hasLength(1));
    expect(await SqliteReportStore(db).list(), isEmpty);
  });
}
