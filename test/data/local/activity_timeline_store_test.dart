import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/activity/activity_providers.dart';
import 'package:towork/app/exports.dart';
import 'package:towork/app/period_reports.dart';
import 'package:towork/data/backup/portable_backup.dart';
import 'package:towork/data/local/activity_schema.dart';
import 'package:towork/data/local/activity_store.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/local_text_search.dart';
import 'package:towork/data/local/capture_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/capture/capture_command_planner.dart';
import 'package:towork/domain/capture/capture_models.dart';
import 'package:towork/domain/capture/capture_utterance_parser.dart';
import 'package:towork/domain/recurrence/recurrence_plans.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/l10n/strings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const zone = 'Asia/Shanghai';
  const parser = CaptureUtteranceParser();

  late Directory tempDir;
  late File dbFile;
  final openConnections = <AppDatabase>[];
  final priorWarn = driftRuntimeOptions.dontWarnAboutMultipleDatabases;

  AppDatabase connect([File? target]) {
    final connection = AppDatabase.background(target ?? dbFile);
    openConnections.add(connection);
    return connection;
  }

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tempDir = Directory.systemTemp.createTempSync('activity-timeline-store-');
    dbFile = File('${tempDir.path}/workspace.sqlite');
  });

  tearDown(() async {
    for (final connection in openConnections) {
      await connection.close();
    }
    openConnections.clear();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = priorWarn;
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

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

  Future<List<Map<String, Object?>>> dumpEventRows(AppDatabase db) async {
    final rows = await db
        .customSelect(
          'SELECT event_id, operation_id, entity_id, event_kind, occurred_at, '
          'committed_at, title, category_id, previous_due_at, due_at, '
          'is_undone, undone_by_operation_id, undone_at '
          'FROM activity_events ORDER BY occurred_at DESC, event_id DESC',
        )
        .get();
    return [for (final r in rows) Map<String, Object?>.from(r.data)];
  }

  test('Task 1.1: batch projection, recurrence future-slot suppression, and idempotent replay across create -> reschedule x2 -> complete -> undo & undoMany', () async {
    final db = connect();
    var now = DateTime(2026, 11, 10, 9, 30);
    final commands = SqliteWorkspaceCommandStore(db, clock: () => now);
    await installActivitySchema(db);
    final activity = SqliteActivityStore(db, clock: () => now);

    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    expect(
      tables.map((r) => r.read<String>('name')).toSet(),
      containsAll(activitySchemaTables),
    );

    final triggers = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'trigger'")
        .get();
    expect(
      triggers.map((r) => r.read<String>('name')).toSet(),
      containsAll(activitySchemaTriggers),
    );

    final planRows = await db
        .customSelect(
          'EXPLAIN QUERY PLAN SELECT event_id FROM activity_events '
          'WHERE occurred_at >= 0 AND occurred_at < 9999999999999999 '
          'ORDER BY occurred_at DESC, event_id DESC LIMIT 20',
        )
        .get();
    expect(
      planRows.map((r) => r.data.toString()).join(' '),
      contains('activity_events_time'),
    );

    // Multi-entity batch create + batch status/schedule mutations.
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_batch_create',
        actions: [
          WorkspaceMutation(
            actionId: 'c_work',
            kind: WorkspaceEntityKind.category,
            entityId: 'cat_work',
            mutation: WorkspaceMutationKind.create,
            patch: const {'name': '工作', 'color_value': 0xff2563eb},
          ),
          WorkspaceMutation(
            actionId: 't_alpha',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_alpha',
            mutation: WorkspaceMutationKind.create,
            patch: {
              'title': '提交立项报告',
              'category_id': 'cat_work',
              'due_at': DateTime(2026, 11, 12, 18).toUtc().toIso8601String(),
            },
          ),
          WorkspaceMutation(
            actionId: 't_beta',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_beta',
            mutation: WorkspaceMutationKind.create,
            patch: {'title': '预订会议室'},
          ),
        ],
      ),
    );

    now = DateTime(2026, 11, 10, 10, 15);
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_cancel_beta',
        actions: [
          WorkspaceMutation(
            actionId: 'cancel_beta',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_beta',
            expectedVersion: 1,
            mutation: WorkspaceMutationKind.update,
            patch: const {'status': 'cancelled'},
          ),
        ],
      ),
    );

    // Recurring series: future pre-generated slots must NOT flood `created`,
    // while completing a slot must still emit `completed`.
    now = DateTime(2026, 11, 10, 11, 0);
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_seed_routine',
        actions: [
          WorkspaceMutation(
            actionId: 't_routine_0',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_routine_0',
            mutation: WorkspaceMutationKind.create,
            patch: {
              'title': '水电费核对',
              'due_at': DateTime(2026, 11, 10, 9).toUtc().toIso8601String(),
            },
          ),
        ],
      ),
    );
    await commands.execute(
      RecurrencePlans(await commands.load(), now: now).start(
        'todo_routine_0',
        rule: 'FREQ=DAILY',
        timezone: zone,
        operationId: 'op_start_series',
        through: DateTime(2026, 11, 14, 23).toUtc(),
      ),
    );
    final snapshotAfterSeries = await commands.load();
    final futureSlot = snapshotAfterSeries.todos.firstWhere(
      (t) =>
          t.data['series_id'] != null &&
          ((t.data['occurrence_index'] as int?) ?? 0) > 0,
    );
    now = DateTime(2026, 11, 10, 11, 30);
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_complete_future_slot',
        actions: [
          WorkspaceMutation(
            actionId: 'done_slot',
            kind: WorkspaceEntityKind.todo,
            entityId: futureSlot.id,
            expectedVersion: futureSlot.version,
            mutation: WorkspaceMutationKind.update,
            patch: const {'status': 'done'},
          ),
        ],
      ),
    );

    final routinePage = await activity.queryPage(limit: 50);
    expect(
      routinePage.items.where(
        (e) =>
            e.entityId == futureSlot.id && e.kind == ActivityEventKind.created,
      ),
      isEmpty,
    );
    expect(
      routinePage.items.where(
        (e) =>
            e.entityId == futureSlot.id &&
            e.kind == ActivityEventKind.completed,
      ),
      hasLength(1),
    );

    // Single task: create -> reschedule x2 -> complete -> undo(complete).
    now = DateTime(2026, 11, 11, 9, 0);
    final due1 = DateTime(2026, 11, 13, 10).toUtc();
    final due2 = DateTime(2026, 11, 14, 15).toUtc();
    final due3 = DateTime(2026, 11, 16, 17).toUtc();
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_lifecycle_create',
        actions: [
          WorkspaceMutation(
            actionId: 'lc_create',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_lifecycle',
            mutation: WorkspaceMutationKind.create,
            patch: {
              'title': '季度审计归档',
              'category_id': 'cat_work',
              'due_at': due1.toIso8601String(),
            },
          ),
        ],
      ),
    );

    now = DateTime(2026, 11, 11, 10, 0);
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_lifecycle_resched_1',
        actions: [
          WorkspaceMutation(
            actionId: 'lc_r1',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_lifecycle',
            expectedVersion: 1,
            mutation: WorkspaceMutationKind.update,
            patch: {'due_at': due2.toIso8601String()},
          ),
        ],
      ),
    );

    now = DateTime(2026, 11, 11, 11, 0);
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_lifecycle_resched_2',
        actions: [
          WorkspaceMutation(
            actionId: 'lc_r2',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_lifecycle',
            expectedVersion: 2,
            mutation: WorkspaceMutationKind.update,
            patch: {'due_at': due3.toIso8601String()},
          ),
        ],
      ),
    );

    now = DateTime(2026, 11, 11, 14, 0);
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_lifecycle_complete',
        actions: [
          WorkspaceMutation(
            actionId: 'lc_done',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_lifecycle',
            expectedVersion: 3,
            mutation: WorkspaceMutationKind.update,
            patch: const {'status': 'done'},
          ),
        ],
      ),
    );

    now = DateTime(2026, 11, 11, 14, 5);
    await commands.undo(
      'op_lifecycle_complete',
      operationId: 'op_lifecycle_undo_done',
    );

    final dayBounds = activityPeriodBounds(
      DateTime(2026, 11, 11, 12),
      ActivityPeriodUnit.day,
    );
    final withUndone = await activity.queryPage(
      start: dayBounds.start,
      end: dayBounds.end,
      includeUndone: true,
    );
    final lcEvents = withUndone.items
        .where((e) => e.entityId == 'todo_lifecycle')
        .toList();
    expect(lcEvents, hasLength(4));
    expect(lcEvents.map((e) => e.kind).toList(), [
      ActivityEventKind.completed,
      ActivityEventKind.rescheduled,
      ActivityEventKind.rescheduled,
      ActivityEventKind.created,
    ]);
    final undoneCompleted = lcEvents.first;
    expect(undoneCompleted.isUndone, isTrue);
    expect(undoneCompleted.undoneByOperationId, 'op_lifecycle_undo_done');

    final activeOnly = await activity.queryPage(
      start: dayBounds.start,
      end: dayBounds.end,
      includeUndone: false,
    );
    expect(
      activeOnly.items.where((e) => e.entityId == 'todo_lifecycle'),
      hasLength(3),
    );
    final daySummary = await activity.summarizePeriod(
      start: dayBounds.start,
      end: dayBounds.end,
    );
    expect(daySummary.created, 1);
    expect(daySummary.rescheduled, 2);
    expect(daySummary.completed, 0);

    // Replay / rebuild twice: event count, IDs, timestamps, and fields stay identical.
    final snapshotBeforeRebuild = await dumpEventRows(db);
    await rebuildActivityTimeline(db);
    final snapshotAfterFirstRebuild = await dumpEventRows(db);
    await rebuildActivityTimeline(db);
    final snapshotAfterSecondRebuild = await dumpEventRows(db);
    expect(snapshotAfterFirstRebuild, equals(snapshotBeforeRebuild));
    expect(snapshotAfterSecondRebuild, equals(snapshotBeforeRebuild));

    // The single undo above also advanced the task version. Undoing the old
    // pair now would overwrite a newer version and must be rejected.
    await expectLater(
      commands.undoMany([
        'op_lifecycle_resched_1',
        'op_lifecycle_resched_2',
      ], operationId: 'op_stale_group'),
      throwsA(
        isA<WorkspaceFailure>().having(
          (f) => f.code,
          'code',
          WorkspaceFailureCode.versionConflict,
        ),
      ),
    );
    now = DateTime(2026, 11, 11, 16);
    for (var i = 0; i < 2; i++) {
      await commands.execute(
        WorkspaceCommand(
          operationId: 'fresh_reschedule_$i',
          actions: [
            WorkspaceMutation(
              actionId: 'fresh_$i',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_lifecycle',
              expectedVersion: 5 + i,
              mutation: WorkspaceMutationKind.update,
              patch: {
                'due_at': due3
                    .add(Duration(days: i + 1))
                    .toUtc()
                    .toIso8601String(),
              },
            ),
          ],
        ),
      );
    }
    expect(
      (await activity.summarizePeriod(
        start: dayBounds.start,
        end: dayBounds.end,
      )).rescheduled,
      4,
    );
    await commands.undoMany([
      'fresh_reschedule_0',
      'fresh_reschedule_1',
    ], operationId: 'op_lifecycle_undo_many');
    final afterUndoMany = await activity.summarizePeriod(
      start: dayBounds.start,
      end: dayBounds.end,
    );
    expect(afterUndoMany.rescheduled, daySummary.rescheduled);
    expect(afterUndoMany.created, 1);
  });

  test('Task 1.2: dual-connection sync, V1 transcript wipe on delete & clear, legacy noTranscript, undo-of-delete parity, and FC6 backup restore', () async {
    final db = connect();
    final peer = connect();
    var now = DateTime(2026, 11, 18, 9, 0);

    await installActivitySchema(db);
    await installActivitySchema(peer);

    final mainCommands = SqliteWorkspaceCommandStore(db, clock: () => now);
    final peerCommands = SqliteWorkspaceCommandStore(peer, clock: () => now);
    final captureStore = SqliteCaptureStore(
      db,
      commandStore: mainCommands,
      clock: () => now,
    );
    final mainActivity = SqliteActivityStore(db, clock: () => now);
    final peerActivity = SqliteActivityStore(peer, clock: () => now);

    // 1. V1 voice-captured task (will be deleted from peer window).
    const secretUtterance = '明天上午十点回访华南客户九五二七';
    final parsedDelete = parser.parse(
      secretUtterance,
      now: now,
      timeZoneName: zone,
      captureId: 'cap_to_delete',
    );
    final committedDelete = await captureStore.commitCapture(
      source: CaptureSource.todoVoice,
      parsed: parsedDelete,
      batch: planCapture('cap_to_delete', secretUtterance, now),
      latencyMs: 30,
    );
    final deletedTodoId = committedDelete.primaryTodos.single.id;

    // 2. Second V1 voice-captured task (kept, transcript cleared by user).
    now = DateTime(2026, 11, 18, 9, 15);
    const clearableUtterance = '周五整理法务合同八八四八';
    final parsedKeep = parser.parse(
      clearableUtterance,
      now: now,
      timeZoneName: zone,
      captureId: 'cap_to_clear',
    );
    final committedKeep = await captureStore.commitCapture(
      source: CaptureSource.quickAskVoice,
      parsed: parsedKeep,
      batch: planCapture('cap_to_clear', clearableUtterance, now),
      latencyMs: 25,
    );
    final keptCapturedTodoId = committedKeep.primaryTodos.single.id;

    // 3. Legacy manual task without V1 capture record, completed then undone in peer.
    now = DateTime(2026, 11, 18, 9, 30);
    await mainCommands.execute(
      WorkspaceCommand(
        operationId: 'op_legacy_create',
        actions: [
          WorkspaceMutation(
            actionId: 'legacy_create',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_legacy_manual',
            mutation: WorkspaceMutationKind.create,
            patch: const {'title': '历史手工待办事项'},
          ),
        ],
      ),
    );
    now = DateTime(2026, 11, 18, 10, 0);
    await mainCommands.execute(
      WorkspaceCommand(
        operationId: 'op_legacy_done',
        actions: [
          WorkspaceMutation(
            actionId: 'legacy_done',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_legacy_manual',
            expectedVersion: 1,
            mutation: WorkspaceMutationKind.update,
            patch: const {'status': 'done'},
          ),
        ],
      ),
    );

    final beforeDeletePage = await mainActivity.queryPage();
    final deletedCreatedEventId = beforeDeletePage.items
        .firstWhere((e) => e.entityId == deletedTodoId)
        .eventId;
    final keptCreatedEventId = beforeDeletePage.items
        .firstWhere((e) => e.entityId == keptCapturedTodoId)
        .eventId;
    final legacyCreatedEventId = beforeDeletePage.items
        .firstWhere(
          (e) =>
              e.entityId == 'todo_legacy_manual' &&
              e.kind == ActivityEventKind.created,
        )
        .eventId;

    // Verify V1 transcript is initially inspectable, and legacy task reports `noTranscript`.
    final initialKeptSource = await mainActivity.inspectEventSource(
      keptCreatedEventId,
    );
    expect(initialKeptSource.status, ActivitySourceStatus.available);
    expect(initialKeptSource.rawTranscript, clearableUtterance);

    final legacySource = await mainActivity.inspectEventSource(
      legacyCreatedEventId,
    );
    expect(legacySource.status, ActivitySourceStatus.noTranscript);
    expect(legacySource.todoAvailable, isTrue);

    // Clear raw transcript on kept V1 task without affecting the task or timeline event.
    now = DateTime(2026, 11, 18, 10, 10);
    await mainActivity.clearEventTranscript('cap_to_clear');
    final clearedSource = await peerActivity.inspectEventSource(
      keptCreatedEventId,
    );
    expect(clearedSource.status, ActivitySourceStatus.transcriptCleared);
    expect(clearedSource.rawTranscript, isNull);
    expect(clearedSource.todoAvailable, isTrue);

    // Peer connection undoes completion AND soft-deletes the first V1 task.
    now = DateTime(2026, 11, 18, 10, 30);
    await peerCommands.undo(
      'op_legacy_done',
      operationId: 'op_peer_undo_legacy_done',
    );
    await peerCommands.execute(
      WorkspaceCommand(
        operationId: 'op_peer_delete_v1',
        actions: [
          WorkspaceMutation(
            actionId: 'del_v1',
            kind: WorkspaceEntityKind.todo,
            entityId: deletedTodoId,
            expectedVersion: 1,
            mutation: WorkspaceMutationKind.delete,
          ),
        ],
      ),
    );

    // Main connection immediately sees peer mutations without restart.
    final bounds = activityPeriodBounds(now, ActivityPeriodUnit.day);
    final afterPeerSummary = await mainActivity.summarizePeriod(
      start: bounds.start,
      end: bounds.end,
    );
    expect(afterPeerSummary.completed, 0);
    expect(afterPeerSummary.created, 2);

    final afterPeerPage = await mainActivity.queryPage();
    expect(
      afterPeerPage.items.any((e) => e.entityId == deletedTodoId),
      isFalse,
    );
    final deletedInspection = await mainActivity.inspectEventSource(
      deletedCreatedEventId,
    );
    expect(deletedInspection.status, ActivitySourceStatus.sourceDeleted);
    expect(deletedInspection.todoAvailable, isFalse);
    expect(deletedInspection.rawTranscript, isNull);

    final deletedCapRow = await db
        .customSelect(
          "SELECT raw_text FROM capture_log WHERE capture_id = 'cap_to_delete'",
        )
        .getSingle();
    expect(deletedCapRow.readNullable<String>('raw_text'), isNull);

    await LocalTextSearch(db, now: () => now).rebuild();
    expect((await LocalTextSearch(db).search('九五二七')).hits, isEmpty);

    // Portable backup archive excludes `activity_*` tables; restoring rebuilds
    // identically with undone completions remaining undone and deleted sources absent.
    final backup = PortableBackup(
      db,
      Directory('${tempDir.path}/attachments'),
      appVersion: '1.3.2',
    );
    final archive = await backup.write(
      tempDir,
      conversations: false,
      memories: false,
      captures: true,
    );
    final restoreDir = Directory('${tempDir.path}/restored')..createSync();
    final manifest = await PortableBackup.stage(archive, restoreDir);
    for (final table in activitySchemaTables) {
      expect(manifest.counts.containsKey(table), isFalse);
      expect(manifest.files.containsKey('tables/$table.json'), isFalse);
    }

    final restoredDb = connect(File('${restoreDir.path}/towork-free.sqlite'));
    await installActivitySchema(restoredDb);
    final restoredActivity = SqliteActivityStore(restoredDb, clock: () => now);
    final restoredSummary = await restoredActivity.summarizePeriod(
      start: bounds.start,
      end: bounds.end,
    );
    expect(restoredSummary.completed, 0);
    expect(restoredSummary.created, 2);
    final restoredEvents = await restoredActivity.queryPage(
      includeUndone: true,
    );
    expect(
      restoredEvents.items.any((e) => e.entityId == deletedTodoId),
      isFalse,
    );
    final restoredUndone = restoredEvents.items.singleWhere(
      (e) =>
          e.entityId == 'todo_legacy_manual' &&
          e.kind == ActivityEventKind.completed,
    );
    expect(restoredUndone.isUndone, isTrue);
    final restoredCleared = await restoredActivity.inspectEventSource(
      keptCreatedEventId,
    );
    expect(restoredCleared.status, ActivitySourceStatus.transcriptCleared);
    expect(restoredCleared.rawTranscript, isNull);

    // Undo-of-delete on a manual task replays its history in parity with full rebuild.
    now = DateTime(2026, 11, 18, 11, 0);
    await mainCommands.execute(
      WorkspaceCommand(
        operationId: 'op_del_manual',
        actions: [
          WorkspaceMutation(
            actionId: 'del_manual',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_legacy_manual',
            expectedVersion: 3,
            mutation: WorkspaceMutationKind.delete,
          ),
        ],
      ),
    );
    expect(
      (await mainActivity.queryPage()).items.any(
        (e) => e.entityId == 'todo_legacy_manual',
      ),
      isFalse,
    );
    now = DateTime(2026, 11, 18, 11, 5);
    await mainCommands.undo('op_del_manual', operationId: 'op_undo_del_manual');
    expect(
      (await mainActivity.queryPage()).items.any(
        (e) => e.entityId == 'todo_legacy_manual',
      ),
      isTrue,
    );
    final incrementalRows = await dumpEventRows(db);
    await rebuildActivityTimeline(db);
    final rebuiltRows = await dumpEventRows(db);
    expect(incrementalRows, equals(rebuiltRows));
  });

  test('Task 1.3 & D5 contracts: resumable batched backfill, fault rollback, microsecond tie-breaker pagination, stale cursor, and D5 recall/verify interfaces', () async {
    final db = connect();
    final peer = connect();
    var now = DateTime(2026, 11, 16, 0, 0); // Local Monday 00:00:00.000000
    final commands = SqliteWorkspaceCommandStore(db, clock: () => now);
    final peerCommands = SqliteWorkspaceCommandStore(peer, clock: () => now);

    // Seed categories + 8 operations BEFORE installing activity schema.
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_cats',
        actions: [
          WorkspaceMutation(
            actionId: 'c1',
            kind: WorkspaceEntityKind.category,
            entityId: 'cat_work',
            mutation: WorkspaceMutationKind.create,
            patch: const {'name': '工作'},
          ),
          WorkspaceMutation(
            actionId: 'c2',
            kind: WorkspaceEntityKind.category,
            entityId: 'cat_life',
            mutation: WorkspaceMutationKind.create,
            patch: const {'name': '生活'},
          ),
        ],
      ),
    );

    // Event right before Monday midnight (Sunday 23:59:59.999999 local).
    now = DateTime(2026, 11, 16).subtract(const Duration(microseconds: 1));
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_sunday_last_us',
        actions: [
          WorkspaceMutation(
            actionId: 'sun_todo',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_sunday_edge',
            mutation: WorkspaceMutationKind.create,
            patch: const {'title': '周日临界事项', 'category_id': 'cat_life'},
          ),
        ],
      ),
    );

    // 7 operations sharing the exact same Monday 00:00:00.000000 microsecond!
    now = DateTime(2026, 11, 16, 0, 0);
    for (var i = 0; i < 7; i++) {
      final cat = i % 3 == 0 ? 'cat_work' : (i % 3 == 1 ? 'cat_life' : null);
      await commands.execute(
        WorkspaceCommand(
          operationId: 'op_same_us_$i',
          actions: [
            WorkspaceMutation(
              actionId: 'act_same_$i',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_same_$i',
              mutation: WorkspaceMutationKind.create,
              patch: {
                'title': '并发同刻事项 $i 预算复盘 ${'明细' * 80}',
                'category_id': ?cat,
              },
            ),
          ],
        ),
      );
    }

    // Install schema with backfill deferred, then step in small batches.
    await installActivitySchema(db, backfill: false);
    final projector = ActivityEventProjector(db, clock: () => now);
    expect(await projector.hasPendingBackfill(), isTrue);

    expect(await projector.sync(batchSize: 3, maxBatches: 1), 3);
    expect(await projector.hasPendingBackfill(), isTrue);
    final cursorAfterFirstBatch =
        (await db
                .customSelect(
                  'SELECT backfill_rowid FROM activity_timeline_meta WHERE id = 1',
                )
                .getSingle())
            .read<int>('backfill_rowid');
    expect(cursorAfterFirstBatch, greaterThan(0));

    // Fault injection mid-batch rolls back cursor and projected rows atomically.
    await expectLater(
      projector.sync(
        batchSize: 3,
        maxBatches: 1,
        beforeBatchCommit: (_) => throw StateError('injected_batch_crash'),
      ),
      throwsStateError,
    );
    final cursorAfterCrash =
        (await db
                .customSelect(
                  'SELECT backfill_rowid FROM activity_timeline_meta WHERE id = 1',
                )
                .getSingle())
            .read<int>('backfill_rowid');
    expect(cursorAfterCrash, cursorAfterFirstBatch);

    // Resume remaining batches and verify parity with full rebuild + failed rebuild safety.
    await projector.syncAll(batchSize: 2);
    expect(await projector.hasPendingBackfill(), isFalse);
    final afterIncremental = await dumpEventRows(db);

    await expectLater(
      rebuildActivityTimeline(
        db,
        afterClear: () => throw StateError('injected_rebuild_crash'),
      ),
      throwsStateError,
    );
    expect(await dumpEventRows(db), equals(afterIncremental));

    await rebuildActivityTimeline(db);
    expect(await dumpEventRows(db), equals(afterIncremental));

    // Verify week boundary [Monday 00:00, next Monday 00:00) excludes Sunday 23:59:59.999999
    // and paginates identical-microsecond rows without duplicates or omissions.
    final store = SqliteActivityStore(db, clock: () => now);
    final weekBounds = activityPeriodBounds(
      DateTime(2026, 11, 18, 12),
      ActivityPeriodUnit.week,
    );
    final seenWeekIds = <String>[];
    ActivityCursor? cursor;
    do {
      final page = await store.queryPage(
        start: weekBounds.start,
        end: weekBounds.end,
        after: cursor,
        limit: 2,
      );
      for (final item in page.items) {
        expect(seenWeekIds, isNot(contains(item.eventId)));
        seenWeekIds.add(item.eventId);
      }
      cursor = page.next;
    } while (cursor != null);
    expect(seenWeekIds, hasLength(7));
    expect(seenWeekIds.any((id) => id.contains('todo_sunday_edge')), isFalse);

    // Category filter & uncategorizedOnly filter.
    final workOnly = await store.queryPage(
      start: weekBounds.start,
      end: weekBounds.end,
      categoryIds: const {'cat_work'},
    );
    expect(workOnly.items.map((e) => e.entityId).toSet(), {
      'todo_same_0',
      'todo_same_3',
      'todo_same_6',
    });
    final uncategorized = await store.queryPage(
      start: weekBounds.start,
      end: weekBounds.end,
      uncategorizedOnly: true,
    );
    expect(uncategorized.items.map((e) => e.entityId).toSet(), {
      'todo_same_2',
      'todo_same_5',
    });

    // Stale cursor detection after peer write.
    final firstPage = await store.queryPage(limit: 2);
    expect(firstPage.next, isNotNull);
    await peerCommands.execute(
      WorkspaceCommand(
        operationId: 'op_peer_bump',
        actions: [
          WorkspaceMutation(
            actionId: 'bump_0',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_same_0',
            expectedVersion: 1,
            mutation: WorkspaceMutationKind.update,
            patch: const {'status': 'done'},
          ),
        ],
      ),
    );
    await expectLater(
      store.queryPage(after: firstPage.next, limit: 2),
      throwsA(isA<ActivityTimelineChanged>()),
    );

    // Undo completion on todo_same_0 and delete todo_same_1 to exercise D5 contracts.
    await peerCommands.undo('op_peer_bump', operationId: 'op_undo_bump');
    await peerCommands.execute(
      WorkspaceCommand(
        operationId: 'op_del_same_1',
        actions: [
          WorkspaceMutation(
            actionId: 'del_1',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_same_1',
            expectedVersion: 1,
            mutation: WorkspaceMutationKind.delete,
          ),
        ],
      ),
    );

    await LocalTextSearch(db, now: () => now).rebuild();
    final recall = await store.searchRecallEvidence(
      ActivityRecallQuery(query: '预算复盘', limit: 999),
    );
    expect(recall.hits.length, lessThanOrEqualTo(ActivityRecallQuery.maxLimit));
    expect(recall.hits.any((h) => h.todoId == 'todo_same_1'), isFalse);
    expect(
      recall.hits.any((h) => h.kind == ActivityEventKind.completed),
      isFalse,
    );
    for (final hit in recall.hits) {
      expect(hit.excerpt.runes.length, lessThanOrEqualTo(120));
    }

    // Single-character recall fallback also works without throwing.
    final singleCharRecall = await store.searchRecallEvidence(
      ActivityRecallQuery(query: '周', limit: 5),
    );
    expect(
      singleCharRecall.hits.map((h) => h.todoId),
      contains('todo_sunday_edge'),
    );

    // D5 verifyEventsByIds covers valid, undone, deleted, notFound, and versionMismatch.
    const validId = 'op_same_us_0:todo_same_0:created';
    const undoneId = 'op_peer_bump:todo_same_0:completed';
    const deletedId = 'op_same_us_1:todo_same_1:created';
    const versionMismatchId = 'op_same_us_2:todo_same_2:created';
    const missingId = 'op_missing:todo_none:created';

    final verified = await store.verifyEventsByIds(
      [validId, undoneId, deletedId, versionMismatchId, missingId],
      expectedTodoVersions: {versionMismatchId: 999},
    );
    expect(verified[validId]?.status, ActivityVerificationStatus.valid);
    expect(verified[validId]?.isValid, isTrue);
    expect(verified[undoneId]?.status, ActivityVerificationStatus.undone);
    expect(verified[undoneId]?.isValid, isFalse);
    expect(verified[deletedId]?.status, ActivityVerificationStatus.deleted);
    expect(verified[deletedId]?.event, isNull);
    expect(
      verified[versionMismatchId]?.status,
      ActivityVerificationStatus.versionMismatch,
    );
    expect(verified[missingId]?.status, ActivityVerificationStatus.notFound);
  });

  test('Tasks 2.2 & 2.3: On-This-Day leap/month-end dates + persistent dismiss, and Monthly Markdown export boundaries without touching finalized reports', () async {
    // Pure calendar resolution: leap day Feb 29 and 31-day months never clamp.
    final leapDay = resolveOnThisDayDates(DateTime(2028, 2, 29, 15));
    expect(leapDay.lastMonthDate, DateTime(2028, 1, 29));
    expect(leapDay.lastYearDate, isNull);

    final march31 = resolveOnThisDayDates(DateTime(2026, 3, 31, 8));
    expect(march31.lastMonthDate, isNull);
    expect(march31.lastYearDate, DateTime(2025, 3, 31));

    final may31 = resolveOnThisDayDates(DateTime(2026, 5, 31, 20));
    expect(may31.lastMonthDate, isNull);
    expect(may31.lastYearDate, DateTime(2025, 5, 31));

    final db = connect();
    var now = DateTime(2025, 11, 15, 10, 0);
    final commands = SqliteWorkspaceCommandStore(db, clock: () => now);
    await installActivitySchema(db);

    // Seed last-year-today (2025-11-15) and last-month-today (2026-10-15).
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_last_year',
        actions: [
          WorkspaceMutation(
            actionId: 'ly',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_last_year',
            mutation: WorkspaceMutationKind.create,
            patch: const {'title': '去年今日续签保单'},
          ),
        ],
      ),
    );
    now = DateTime(2026, 10, 15, 14, 0);
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_last_month',
        actions: [
          WorkspaceMutation(
            actionId: 'lm',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_last_month',
            mutation: WorkspaceMutationKind.create,
            patch: const {'title': '上月今日盘点库存'},
          ),
        ],
      ),
    );

    final store = SqliteActivityStore(db, clock: () => now);
    final memories = await store.loadOnThisDay(DateTime(2026, 11, 15, 9));
    expect(memories.hasVisibleMemories, isTrue);
    expect(memories.lastMonthEvents.single.displayTitle, '上月今日盘点库存');
    expect(memories.lastYearEvents.single.displayTitle, '去年今日续签保单');

    // Leap day query returns last-month events (Jan 29) and empty last-year.
    now = DateTime(2028, 1, 29, 11, 0);
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_jan29_2028',
        actions: [
          WorkspaceMutation(
            actionId: 'j29',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_jan29',
            mutation: WorkspaceMutationKind.create,
            patch: const {'title': '闰年一月二十九日记录'},
          ),
        ],
      ),
    );
    final leapMemories = await store.loadOnThisDay(DateTime(2028, 2, 29, 9));
    expect(leapMemories.lastMonthEvents.single.entityId, 'todo_jan29');
    expect(leapMemories.lastYearEvents, isEmpty);

    // Permanent dismiss persists across rebuild AND DB close/reopen.
    await store.setOnThisDayDismissed(true);
    await rebuildActivityTimeline(db);
    expect(await store.isOnThisDayDismissed(), isTrue);
    expect(
      (await store.loadOnThisDay(DateTime(2026, 11, 15, 9))).hasVisibleMemories,
      isFalse,
    );

    await db.close();
    openConnections.remove(db);

    final reopened = connect();
    final reopenedStore = SqliteActivityStore(reopened, clock: () => now);
    expect(await reopenedStore.isOnThisDayDismissed(), isTrue);

    // Seed November 2026 boundaries, long special-char title, V1 raw transcript,
    // undone event, and a finalized November 2026 monthly report.
    final reopenCommands = SqliteWorkspaceCommandStore(
      reopened,
      clock: () => now,
    );
    final reopenCapture = SqliteCaptureStore(
      reopened,
      commandStore: reopenCommands,
      clock: () => now,
    );

    // 1 microsecond before Nov 1 00:00 local -> excluded from Nov export.
    now = DateTime(2026, 11, 1).subtract(const Duration(microseconds: 1));
    await reopenCommands.execute(
      WorkspaceCommand(
        operationId: 'op_oct_last_us',
        actions: [
          WorkspaceMutation(
            actionId: 'oct_edge',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_oct_edge',
            mutation: WorkspaceMutationKind.create,
            patch: const {'title': '十月最后一微秒'},
          ),
        ],
      ),
    );

    // Exact Nov 1 00:00:00.000000 local -> included in Nov export.
    now = DateTime(2026, 11, 1);
    await reopenCommands.execute(
      WorkspaceCommand(
        operationId: 'op_nov_first_us',
        actions: [
          WorkspaceMutation(
            actionId: 'nov_start',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_nov_start',
            mutation: WorkspaceMutationKind.create,
            patch: const {'title': '十一月零点整首条'},
          ),
        ],
      ),
    );

    // Long title with Markdown control chars + V1 secret raw transcript.
    now = DateTime(2026, 11, 12, 15, 30);
    final longSpecialTitle = '项目 [A|B] *重点* _核查_ #标签 `代码` ${'长标题段落' * 110}';
    await reopenCommands.execute(
      WorkspaceCommand(
        operationId: 'op_nov_long',
        actions: [
          WorkspaceMutation(
            actionId: 'nov_long',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_nov_long',
            mutation: WorkspaceMutationKind.create,
            patch: {'title': longSpecialTitle},
          ),
        ],
      ),
    );

    const exportPrivateTranscript = '明天下午三点提醒我交房租';
    final parsedVoice = parser.parse(
      exportPrivateTranscript,
      now: now,
      timeZoneName: zone,
      captureId: 'cap_nov_private',
    );
    await reopenCapture.commitCapture(
      source: CaptureSource.todoVoice,
      parsed: parsedVoice,
      batch: planCapture('cap_nov_private', exportPrivateTranscript, now),
      latencyMs: 18,
    );

    // Exact Dec 1 00:00:00.000000 local -> excluded from Nov export.
    now = DateTime(2026, 12, 1);
    await reopenCommands.execute(
      WorkspaceCommand(
        operationId: 'op_dec_first_us',
        actions: [
          WorkspaceMutation(
            actionId: 'dec_start',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_dec_start',
            mutation: WorkspaceMutationKind.create,
            patch: const {'title': '十二月零点整排除项'},
          ),
        ],
      ),
    );

    // Finalize November 2026 monthly report (when clock is Dec 5, 2026).
    now = DateTime(2026, 12, 5, 10).toUtc();
    final reports = PeriodReports(reopened, () => now, () async => zone);
    final finalizedNovReport = await reports.open(
      ReportPeriodKind.monthly,
      previous: true,
    );
    expect(finalizedNovReport.isDraft, isFalse);

    Future<String> snapshotReportTables() async {
      final r1 = await reopened
          .customSelect('SELECT * FROM local_reports ORDER BY id')
          .get();
      final r2 = await reopened
          .customSelect(
            'SELECT * FROM report_revisions ORDER BY report_id, revision',
          )
          .get();
      return jsonEncode({
        'reports': [for (final r in r1) r.data],
        'revisions': [for (final r in r2) r.data],
      });
    }

    final reportsBeforeExport = await snapshotReportTables();
    final l10n = await AppLocalizations.delegate.load(const Locale('zh'));
    final exportDir = Directory('${tempDir.path}/md_exports')..createSync();

    // 1. User cancels picker -> returns null and leaves export directory empty.
    final cancelledExporter = FileExport(
      directory: () async => exportDir,
      destination: (_) async => false,
    );
    final cancelledReceipt = await exportActivityMonthMarkdown(
      exporter: cancelledExporter,
      store: reopenedStore,
      year: 2026,
      month: 11,
      categoryNames: const {},
      l10n: l10n,
      active: () => true,
    );
    expect(cancelledReceipt, isNull);
    expect(exportDir.listSync(), isEmpty);

    // 2. Confirmed export -> produces valid escaped Markdown, excludes out-of-month
    // events & raw transcripts, and leaves report tables byte-for-byte untouched.
    String? exportedMarkdown;
    final confirmedExporter = FileExport(
      directory: () async => exportDir,
      destination: (file) async {
        exportedMarkdown = await file.readAsString();
        return true;
      },
    );
    final receipt = await exportActivityMonthMarkdown(
      exporter: confirmedExporter,
      store: reopenedStore,
      year: 2026,
      month: 11,
      categoryNames: const {},
      l10n: l10n,
      active: () => true,
    );
    expect(receipt, isNotNull);
    expect(exportedMarkdown, isNotNull);
    expect(exportedMarkdown, contains('# '));
    expect(exportedMarkdown, contains('2026-11'));
    expect(exportedMarkdown, contains('十一月零点整首条'));
    expect(exportedMarkdown, contains('长标题段落' * 110));
    expect(exportedMarkdown, contains(r'\[A\|B\]'));
    expect(exportedMarkdown, isNot(contains('十月最后一微秒')));
    expect(exportedMarkdown, isNot(contains('十二月零点整排除项')));
    expect(exportedMarkdown, contains('交房租'));
    expect(exportedMarkdown, isNot(contains(exportPrivateTranscript)));
    expect(await snapshotReportTables(), equals(reportsBeforeExport));
  });
}
