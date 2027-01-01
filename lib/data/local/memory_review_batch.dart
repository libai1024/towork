import 'dart:math';

import 'package:drift/drift.dart';

import '../../domain/repositories/memory_persistence.dart';
import 'app_database.dart';
import 'memory_review_queries.dart';
import 'memory_rules.dart';

Future<List<PersistedMemory>> queryMemoriesForEntity(
  AppDatabase db, {
  required int nowUs,
  String? entityType,
  String? entityId,
  String? labelQuery,
  int limit = 20,
}) async {
  final cleanType = entityType?.trim().toLowerCase();
  final cleanId = entityId?.trim();
  final cleanLabel = labelQuery?.trim();
  if (limit < 1 ||
      ((cleanType == null || cleanType.isEmpty) &&
          (cleanId == null || cleanId.isEmpty) &&
          (cleanLabel == null || cleanLabel.isEmpty))) {
    return const [];
  }
  final clauses = <String>[
    'm.deleted_at IS NULL AND m.superseded_by IS NULL',
    "COALESCE(r.status, 'confirmed') = 'confirmed'",
    '(m.expires_at IS NULL OR m.expires_at > ?)',
  ];
  final vars = <Variable<Object>>[Variable.withInt(nowUs)];
  if (cleanType != null && cleanType.isNotEmpty) {
    clauses.add('e.entity_type = ?');
    vars.add(Variable.withString(cleanType));
  }
  if (cleanId != null && cleanId.isNotEmpty) {
    clauses.add('e.entity_id = ?');
    vars.add(Variable.withString(cleanId));
  }
  if (cleanLabel != null && cleanLabel.isNotEmpty) {
    final escaped = cleanLabel
        .replaceAll('!', '!!')
        .replaceAll('%', '!%')
        .replaceAll('_', '!_');
    clauses.add("e.entity_label LIKE ? ESCAPE '!' COLLATE NOCASE");
    vars.add(Variable.withString('%$escaped%'));
  }
  vars.add(Variable.withInt(min(limit * 2, 100)));
  final idRows = await db
      .customSelect(
        'SELECT m.id AS id '
        'FROM memory_entities e '
        'JOIN local_memories m ON m.id = e.memory_id '
        'LEFT JOIN memory_reviews r ON r.memory_id = m.id '
        'WHERE ${clauses.join(' AND ')} '
        'GROUP BY m.id '
        'ORDER BY m.updated_at DESC, m.id ASC '
        'LIMIT ?',
        variables: vars,
      )
      .get();
  if (idRows.isEmpty) return const [];
  final orderedIds = [for (final row in idRows) row.read<String>('id')];
  final rows = await (db.select(
    db.localMemories,
  )..where((r) => r.id.isIn(orderedIds) & r.deletedAt.isNull())).get();
  final hydrated = await hydratePersistedMemories(db, rows);
  final nowUtc = DateTime.fromMicrosecondsSinceEpoch(nowUs, isUtc: true);
  final byId = {
    for (final item in hydrated)
      if (item.isRecallableAt(nowUtc)) item.id: item,
  };
  return [for (final id in orderedIds) ?byId[id]].take(limit).toList();
}

Future<List<PersistedMemory>> executeMemoryReviewBatch(
  AppDatabase db, {
  required List<MemoryVersionTarget> targets,
  required MemoryReviewDecision decision,
  required int? expectedEpoch,
  required ({int epoch, bool paused, int updatedAt}) state,
  required int nowUs,
  required Future<void> Function(int epoch, bool paused, int updatedAt)
  writeState,
}) async {
  Never fail(
    MemoryPersistenceFailureCode code, {
    List<MemoryItemConflict> conflicts = const [],
  }) => throw MemoryPersistenceFailure(code, conflicts: conflicts);

  if (targets.isEmpty) fail(MemoryPersistenceFailureCode.validation);
  final ids = <String>[];
  final seen = <String>{};
  for (final target in targets) {
    final clean = target.id.trim();
    if (clean.isEmpty || target.expectedVersion < 1 || !seen.add(clean)) {
      fail(MemoryPersistenceFailureCode.validation);
    }
    ids.add(clean);
  }

  if (decision == MemoryReviewDecision.confirm && state.paused) {
    fail(MemoryPersistenceFailureCode.paused);
  }

  final rows = await (db.select(
    db.localMemories,
  )..where((r) => r.id.isIn(ids))).get();
  final hydrated = {
    for (final item in await hydratePersistedMemories(db, rows)) item.id: item,
  };

  final conflicts = <MemoryItemConflict>[];
  for (final target in targets) {
    final item = hydrated[target.id.trim()];
    if (item == null || item.isDeleted) {
      conflicts.add(
        MemoryItemConflict(
          id: target.id.trim(),
          reason: MemoryConflictReason.deletedOrReviewed,
          expectedVersion: target.expectedVersion,
          currentVersion: item?.version,
          currentStatus: item?.reviewStatus,
        ),
      );
      continue;
    }
    if (item.reviewStatus != MemoryReviewStatus.pending) {
      conflicts.add(
        MemoryItemConflict(
          id: item.id,
          reason: MemoryConflictReason.deletedOrReviewed,
          expectedVersion: target.expectedVersion,
          currentVersion: item.version,
          currentContent: item.content,
          currentStatus: item.reviewStatus,
        ),
      );
      continue;
    }
    if (item.version != target.expectedVersion) {
      conflicts.add(
        MemoryItemConflict(
          id: item.id,
          reason: MemoryConflictReason.modified,
          expectedVersion: target.expectedVersion,
          currentVersion: item.version,
          currentContent: item.content,
          currentStatus: item.reviewStatus,
        ),
      );
      continue;
    }
    if (decision == MemoryReviewDecision.confirm && !item.hasValidSource) {
      conflicts.add(
        MemoryItemConflict(
          id: item.id,
          reason: MemoryConflictReason.sourceUnavailable,
          expectedVersion: target.expectedVersion,
          currentVersion: item.version,
          currentContent: item.content,
          currentStatus: item.reviewStatus,
        ),
      );
    }
  }

  if (conflicts.isNotEmpty) {
    final allSource = conflicts.every(
      (c) => c.reason == MemoryConflictReason.sourceUnavailable,
    );
    fail(
      allSource
          ? MemoryPersistenceFailureCode.sourceUnavailable
          : MemoryPersistenceFailureCode.versionConflict,
      conflicts: List<MemoryItemConflict>.unmodifiable(conflicts),
    );
  }
  if (expectedEpoch != null && expectedEpoch != state.epoch) {
    fail(MemoryPersistenceFailureCode.epochChanged);
  }

  if (decision == MemoryReviewDecision.confirm) {
    final slots = <(String, String)>{};
    for (final target in targets) {
      final id = target.id.trim();
      final current = hydrated[id]!;
      final topic = current.topicKey;
      if (topic != null && !slots.add((current.scope, topic))) {
        fail(MemoryPersistenceFailureCode.versionConflict);
      }
      await activateMemory(
        db,
        id: id,
        scope: current.scope,
        topic: topic,
        now: nowUs,
        replaces: current.replaces,
        reviewing: true,
      );
      final changed =
          await (db.update(db.localMemories)..where(
                (r) =>
                    r.id.equals(id) &
                    r.version.equals(target.expectedVersion) &
                    r.deletedAt.isNull(),
              ))
              .write(
                LocalMemoriesCompanion(
                  replacesId: const Value(null),
                  replacesVersion: const Value(null),
                  version: Value(target.expectedVersion + 1),
                  updatedAt: Value(nowUs),
                ),
              );
      if (changed != 1) fail(MemoryPersistenceFailureCode.versionConflict);
      await db.customStatement(
        'INSERT INTO memory_reviews ('
        'memory_id, status, occurred_at, source_todo_id, source_capture_id, '
        'reviewed_at, updated_at'
        ') VALUES (?, ?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(memory_id) DO UPDATE SET '
        'status = excluded.status, '
        'reviewed_at = excluded.reviewed_at, '
        'updated_at = excluded.updated_at',
        [
          id,
          MemoryReviewStatus.confirmed.wire,
          current.occurredAt?.toUtc().microsecondsSinceEpoch,
          current.sourceTodoId,
          current.sourceCaptureId,
          nowUs,
          nowUs,
        ],
      );
    }
  } else {
    for (final target in targets) {
      final id = target.id.trim();
      final current = hydrated[id]!;
      final changed =
          await (db.update(db.localMemories)..where(
                (r) =>
                    r.id.equals(id) &
                    r.version.equals(target.expectedVersion) &
                    r.deletedAt.isNull(),
              ))
              .write(
                LocalMemoriesCompanion(
                  deletedAt: Value(nowUs),
                  version: Value(target.expectedVersion + 1),
                  updatedAt: Value(nowUs),
                ),
              );
      if (changed != 1) fail(MemoryPersistenceFailureCode.versionConflict);
      await db.customStatement(
        'INSERT INTO memory_reviews ('
        'memory_id, status, occurred_at, source_todo_id, source_capture_id, '
        'reviewed_at, updated_at'
        ') VALUES (?, ?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(memory_id) DO UPDATE SET '
        'status = excluded.status, '
        'reviewed_at = excluded.reviewed_at, '
        'updated_at = excluded.updated_at',
        [
          id,
          MemoryReviewStatus.discarded.wire,
          current.occurredAt?.toUtc().microsecondsSinceEpoch,
          current.sourceTodoId,
          current.sourceCaptureId,
          nowUs,
          nowUs,
        ],
      );
      await db.customStatement(
        'DELETE FROM memory_entities WHERE memory_id = ?',
        [id],
      );
    }
    await purgeMemorySearchTokens(db, memoryIds: ids);
    await writeState(state.epoch + 1, state.paused, nowUs);
  }

  final afterRows = await (db.select(
    db.localMemories,
  )..where((r) => r.id.isIn(ids))).get();
  final afterMap = {
    for (final item in await hydratePersistedMemories(db, afterRows))
      item.id: item,
  };
  return [for (final id in ids) ?afterMap[id]];
}
