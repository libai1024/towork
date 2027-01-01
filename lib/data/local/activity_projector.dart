import 'package:drift/drift.dart' show QueryRow, Variable;

import '../../domain/activity/activity_models.dart';
import 'activity_reconcile.dart';
import 'app_database.dart';
import 'local_text_search.dart';

const int defaultActivityBackfillBatchSize = 250;

class ActivityEventProjector {
  const ActivityEventProjector(this.db, {this.clock = DateTime.now});

  final AppDatabase db;
  final DateTime Function() clock;

  int _nowMicros() => clock().toUtc().microsecondsSinceEpoch;

  Future<bool> hasPendingBackfill() async {
    final row = await db
        .customSelect(
          'SELECT m.backfill_rowid AS cursor, '
          'COALESCE((SELECT MAX(rowid) FROM workspace_operations), 0) AS max_id, '
          'EXISTS (SELECT 1 FROM activity_restored_todos LIMIT 1) AS has_restored '
          'FROM activity_timeline_meta m WHERE m.id = 1',
        )
        .getSingle();
    return row.read<int>('cursor') < row.read<int>('max_id') ||
        row.read<int>('has_restored') != 0;
  }

  /// Incrementally replays up to [maxBatches] atomic batches of [batchSize]
  /// operations from `workspace_operations` in causal `rowid ASC` order.
  Future<int> sync({
    int batchSize = defaultActivityBackfillBatchSize,
    int? maxBatches,
    void Function(int batchIndex)? beforeBatchCommit,
  }) async {
    if (batchSize < 1 || batchSize > 2000) {
      throw RangeError.range(batchSize, 1, 2000, 'batchSize');
    }
    var processed = 0;
    var batches = 0;
    while (maxBatches == null || batches < maxBatches) {
      final count = await _runSingleBatch(
        batchSize,
        onBeforeCommit: beforeBatchCommit == null
            ? null
            : () => beforeBatchCommit(batches),
      );
      processed += count;
      batches++;
      if (count < batchSize) break;
    }
    return processed;
  }

  Future<int> syncAll({int batchSize = defaultActivityBackfillBatchSize}) =>
      sync(batchSize: batchSize);

  Future<void> rebuild({void Function()? afterClear}) async {
    await db.transaction(() async {
      await db.customStatement('DELETE FROM activity_events');
      await db.customStatement('DELETE FROM activity_restored_todos');
      await db.customStatement(
        'UPDATE activity_timeline_meta '
        'SET backfill_rowid = 0, revision = revision + 1 WHERE id = 1',
      );
      afterClear?.call();
      final liveTodos = await _loadLiveTodoIds();
      var cursor = 0;
      while (true) {
        final ops = await _selectOperationsAfter(
          cursor,
          defaultActivityBackfillBatchSize,
        );
        if (ops.isEmpty) break;
        final batch = await _applyOperationsInTransaction(
          ops: ops,
          liveTodos: liveTodos,
        );
        await reconcileUndoneActivityCaptures(db, batch.undoneOps);
        cursor = batch.lastRowId;
        await db.customStatement(
          'UPDATE activity_timeline_meta SET backfill_rowid = ? WHERE id = 1',
          [cursor],
        );
      }
      await reconcileActivityDeletionsAndCaptures(db, nowUs: _nowMicros());
      await db.customStatement(
        'UPDATE activity_timeline_meta SET revision = revision + 1 WHERE id = 1',
      );
    });
    if (await activityTableExists(db, 'search_refs')) {
      await LocalTextSearch(db, now: clock).sync();
    }
  }

  Future<int> _runSingleBatch(
    int batchSize, {
    void Function()? onBeforeCommit,
  }) => db.transaction(() async {
    final meta = await db
        .customSelect(
          'SELECT backfill_rowid FROM activity_timeline_meta WHERE id = 1',
        )
        .getSingle();
    final cursor = meta.read<int>('backfill_rowid');
    final ops = await _selectOperationsAfter(cursor, batchSize);
    final restoredRows = await db
        .customSelect('SELECT todo_id FROM activity_restored_todos')
        .get();
    final restoredIds = <String>{
      for (final r in restoredRows) r.read<String>('todo_id'),
    };

    if (ops.isEmpty && restoredIds.isEmpty) {
      await reconcileActivityDeletionsAndCaptures(db, nowUs: _nowMicros());
      onBeforeCommit?.call();
      return 0;
    }

    final liveTodos = await _loadLiveTodoIds();
    final batch = await _applyOperationsInTransaction(
      ops: ops,
      liveTodos: liveTodos,
    );
    final newlyRestored = <String>{...restoredIds, ...batch.restoredIds};
    final nextCursor = ops.isEmpty ? cursor : batch.lastRowId;

    if (newlyRestored.isNotEmpty) {
      await _replayEntitiesUpTo(newlyRestored, nextCursor, liveTodos);
      await db.customStatement('DELETE FROM activity_restored_todos');
    }
    await reconcileActivityDeletionsAndCaptures(
      db,
      nowUs: _nowMicros(),
      undoneOps: batch.undoneOps,
    );
    await db.customStatement(
      'UPDATE activity_timeline_meta '
      'SET backfill_rowid = ?, revision = revision + 1 WHERE id = 1',
      [nextCursor],
    );
    onBeforeCommit?.call();
    return ops.length;
  });

  Future<List<QueryRow>> _selectOperationsAfter(int cursor, int limit) => db
      .customSelect(
        'SELECT rowid AS op_rowid, operation_id, source, undo_of, receipt, '
        'changes, committed_at FROM workspace_operations '
        'WHERE rowid > ? ORDER BY rowid ASC LIMIT ?',
        variables: [Variable.withInt(cursor), Variable.withInt(limit)],
      )
      .get();

  Future<
    ({
      int lastRowId,
      Set<String> restoredIds,
      Map<String, ({String byOp, int at})> undoneOps,
    })
  >
  _applyOperationsInTransaction({
    required List<QueryRow> ops,
    required Set<String> liveTodos,
  }) async {
    var lastRowId = 0;
    final restoredIds = <String>{};
    final undoneOps = <String, ({String byOp, int at})>{};
    for (final row in ops) {
      lastRowId = row.read<int>('op_rowid');
      final opId = row.read<String>('operation_id');
      final opSource = row.read<String>('source');
      final committedAt = row.read<int>('committed_at');
      final targets = extractOperationUndoTargets(
        row.readNullable<String>('undo_of'),
        row.read<String>('receipt'),
      );
      final rawChanges = decodeOperationChanges(row.read<String>('changes'));
      for (final change in rawChanges) {
        if (extractRestoredTodoId(change) case final String id
            when liveTodos.contains(id)) {
          restoredIds.add(id);
        }
      }
      if (targets.isNotEmpty) {
        for (final target in targets) {
          undoneOps[target] = (byOp: opId, at: committedAt);
          await _applyUndoToEvents(target, opId, committedAt);
        }
      } else {
        await _insertOperationEvents(
          opRowId: lastRowId,
          opId: opId,
          opSource: opSource,
          committedAt: committedAt,
          changes: rawChanges,
          liveTodos: liveTodos,
        );
      }
    }
    return (
      lastRowId: lastRowId,
      restoredIds: restoredIds,
      undoneOps: undoneOps,
    );
  }

  Future<void> _replayEntitiesUpTo(
    Set<String> entityIds,
    int maxRowId,
    Set<String> liveTodos,
  ) async {
    final activeIds = entityIds.intersection(liveTodos);
    if (activeIds.isEmpty) return;
    final ops = await db
        .customSelect(
          'SELECT rowid AS op_rowid, operation_id, source, undo_of, receipt, '
          'changes, committed_at FROM workspace_operations '
          'WHERE rowid <= ? ORDER BY rowid ASC',
          variables: [Variable.withInt(maxRowId)],
        )
        .get();
    for (final row in ops) {
      final opId = row.read<String>('operation_id');
      final committedAt = row.read<int>('committed_at');
      final targets = extractOperationUndoTargets(
        row.readNullable<String>('undo_of'),
        row.read<String>('receipt'),
      );
      if (targets.isNotEmpty) {
        for (final target in targets) {
          await _applyUndoToEvents(target, opId, committedAt);
        }
        continue;
      }
      final filtered = [
        for (final c in decodeOperationChanges(row.read<String>('changes')))
          if (extractAfterTodoId(c) case final String id
              when activeIds.contains(id))
            c,
      ];
      if (filtered.isEmpty) continue;
      await _insertOperationEvents(
        opRowId: row.read<int>('op_rowid'),
        opId: opId,
        opSource: row.read<String>('source'),
        committedAt: committedAt,
        changes: filtered,
        liveTodos: activeIds,
      );
    }
  }

  Future<void> _applyUndoToEvents(
    String targetOpId,
    String undoOpId,
    int undoneAt,
  ) async {
    await db.customStatement(
      'UPDATE activity_events '
      'SET is_undone = 1, undone_by_operation_id = ?, undone_at = ? '
      'WHERE operation_id = ?',
      [undoOpId, undoneAt, targetOpId],
    );
    await db.customStatement(
      'UPDATE activity_events '
      'SET is_undone = 0, undone_by_operation_id = NULL, undone_at = NULL '
      'WHERE undone_by_operation_id = ?',
      [targetOpId],
    );
  }

  Future<void> _insertOperationEvents({
    required int opRowId,
    required String opId,
    required String opSource,
    required int committedAt,
    required List<Map<String, Object?>> changes,
    required Set<String> liveTodos,
  }) async {
    for (final change in changes) {
      final afterRaw = change['after'];
      if (afterRaw is! Map) continue;
      final after = afterRaw.cast<String, Object?>();
      if (after['kind'] != 'todo') continue;
      final entityId = after['id'];
      if (entityId is! String || entityId.isEmpty) continue;
      if (!liveTodos.contains(entityId)) {
        await db.customStatement(
          'DELETE FROM activity_events WHERE entity_id = ?',
          [entityId],
        );
        continue;
      }
      if (after['deleted_at'] != null) continue;
      final afterDataRaw = after['data'];
      if (afterDataRaw is! Map) continue;
      final afterData = afterDataRaw.cast<String, Object?>();

      final beforeRaw = change['before'];
      final before = beforeRaw is Map
          ? beforeRaw.cast<String, Object?>()
          : null;
      final beforeDeleted = before == null || before['deleted_at'] != null;
      final beforeData = !beforeDeleted && before['data'] is Map
          ? (before['data']! as Map).cast<String, Object?>()
          : null;

      final title = (afterData['title'] as String?)?.trim() ?? '';
      if (title.isEmpty) continue;
      final afterDueUs = parseActivityIsoMicros(afterData['due_at']);
      final beforeDueUs = parseActivityIsoMicros(beforeData?['due_at']);
      final isGeneratedFutureSlot =
          opSource == 'system' ||
          (afterData['series_id'] != null &&
              afterData['occurrence_index'] is int &&
              (afterData['occurrence_index']! as int) > 0);

      final extracted = <(ActivityEventKind, int, int?, int?)>[
        if (before == null && !isGeneratedFutureSlot)
          (
            ActivityEventKind.created,
            parseActivityIsoMicros(after['created_at']) ?? committedAt,
            null,
            afterDueUs,
          ),
        if (beforeData != null && beforeDueUs != afterDueUs)
          (ActivityEventKind.rescheduled, committedAt, beforeDueUs, afterDueUs),
        if (afterData['status'] == 'done' && beforeData?['status'] != 'done')
          (
            ActivityEventKind.completed,
            parseActivityIsoMicros(afterData['completed_at']) ?? committedAt,
            null,
            afterDueUs,
          ),
        if (afterData['status'] == 'cancelled' &&
            beforeData?['status'] != 'cancelled')
          (
            ActivityEventKind.cancelled,
            parseActivityIsoMicros(afterData['cancelled_at']) ?? committedAt,
            null,
            afterDueUs,
          ),
      ];

      for (final (kind, occurredAt, prevDue, nextDue) in extracted) {
        await db.customStatement(
          'INSERT INTO activity_events ('
          'event_id, operation_id, op_rowid, entity_id, event_kind, '
          'occurred_at, committed_at, title, category_id, operation_source, '
          'todo_source, source_message_id, previous_due_at, due_at'
          ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) '
          'ON CONFLICT(event_id) DO UPDATE SET '
          'op_rowid = excluded.op_rowid, '
          'occurred_at = excluded.occurred_at, '
          'committed_at = excluded.committed_at, '
          'title = excluded.title, '
          'category_id = excluded.category_id, '
          'operation_source = excluded.operation_source, '
          'todo_source = excluded.todo_source, '
          'source_message_id = excluded.source_message_id, '
          'previous_due_at = excluded.previous_due_at, '
          'due_at = excluded.due_at',
          [
            buildActivityEventId(
              operationId: opId,
              entityId: entityId,
              kind: kind,
            ),
            opId,
            opRowId,
            entityId,
            kind.wire,
            occurredAt,
            committedAt,
            title,
            afterData['category_id'] as String?,
            opSource,
            (afterData['source'] as String?) ?? 'manual',
            afterData['source_message_id'] as String?,
            prevDue,
            nextDue,
          ],
        );
      }
    }
  }

  Future<Set<String>> _loadLiveTodoIds() async {
    final rows = await db
        .customSelect('SELECT id FROM work_todos WHERE deleted_at IS NULL')
        .get();
    return {for (final r in rows) r.read<String>('id')};
  }
}
