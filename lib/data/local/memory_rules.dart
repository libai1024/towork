import 'package:drift/drift.dart';

import '../../domain/memory/memory_retriever.dart';
import '../../domain/repositories/memory_persistence.dart';
import 'app_database.dart';
import 'memory_review_queries.dart';

/// A suggestion remembers the rule it would replace, including an empty
/// slot. A later manual edit must not be lost when reviewing the inbox.
Future<MemoryVersionTarget?> proposedReplacement(
  AppDatabase db,
  String scope,
  String? topic,
) async {
  if (topic == null) return null;
  final row = await db
      .customSelect(
        """
    SELECT m.id, m.version FROM local_memories m
    JOIN memory_reviews r ON r.memory_id=m.id AND r.status='confirmed'
    WHERE m.deleted_at IS NULL AND m.superseded_by IS NULL
      AND m.scope=? AND m.topic_key=?
  """,
        variables: [Variable.withString(scope), Variable.withString(topic)],
      )
      .getSingleOrNull();
  if (row == null) return null;
  return (
    id: row.read<String>('id'),
    expectedVersion: row.read<int>('version'),
  );
}

/// Every caller holds the workspace write transaction. Only a confirmed row
/// can take over a slot. The previous rule survives a rejected suggestion.
Future<String?> activateMemory(
  AppDatabase db, {
  required String id,
  required String scope,
  required String? topic,
  required int now,
  MemoryVersionTarget? replaces,
  bool reviewing = false,
}) async {
  if (topic == null && replaces == null) return null;
  final rows = await db
      .customSelect(
        """
    SELECT m.id, m.version FROM local_memories m
    JOIN memory_reviews r ON r.memory_id=m.id AND r.status='confirmed'
    WHERE m.deleted_at IS NULL AND m.superseded_by IS NULL AND m.id<>?
      AND ((m.topic_key=? AND m.scope=?) OR m.id=?)
    """,
        variables: [
          Variable.withString(id),
          Variable<String>(topic),
          Variable.withString(scope),
          Variable<String>(replaces?.id),
        ],
      )
      .get();
  if (reviewing && replaces == null && rows.isNotEmpty) {
    throw const MemoryPersistenceFailure(
      MemoryPersistenceFailureCode.versionConflict,
    );
  }
  if (replaces != null &&
      (rows.length != 1 ||
          rows.single.read<String>('id') != replaces.id ||
          rows.single.read<int>('version') != replaces.expectedVersion)) {
    throw const MemoryPersistenceFailure(
      MemoryPersistenceFailureCode.versionConflict,
    );
  }
  final old = rows.map((r) => r.read<String>('id')).toList();
  for (final prior in old) {
    await db.customStatement(
      'UPDATE local_memories SET superseded_by=?, '
      'version=version+1, updated_at=? WHERE id=?',
      [id, now, prior],
    );
  }
  if (old.isNotEmpty) await purgeMemorySearchTokens(db, memoryIds: old);
  return old.firstOrNull;
}

/// Never merge an AI extraction into a user-authored row. True duplicates are
/// no-ops, including usage statistics. A correction must name its base version.
Future<MemoryPersistenceWrite?> duplicateMemory(
  AppDatabase db, {
  required String text,
  required String scope,
  required String? topic,
  required int now,
  required int epoch,
}) async {
  final rows =
      await (db.select(db.localMemories)
            ..where(
              (m) =>
                  m.scope.equals(scope) &
                  m.deletedAt.isNull() &
                  m.supersededBy.isNull() &
                  (m.expiresAt.isNull() | m.expiresAt.isBiggerThanValue(now)) &
                  (topic == null
                      ? m.topicKey.isNull()
                      : m.topicKey.equals(topic)),
            )
            ..orderBy([
              (m) => OrderingTerm.desc(m.updatedAt),
              (m) => OrderingTerm.asc(m.id),
            ]))
          .get();
  final duplicates = rows
      .where((m) => MemoryHygiene.isNearDuplicate(text, m.content))
      .toList();
  if (duplicates.isEmpty) return null;
  for (final m in await hydratePersistedMemories(db, duplicates)) {
    if (!m.isDeleted && m.hasValidSource) {
      return MemoryPersistenceWrite(
        memoryId: m.id,
        version: m.version,
        epoch: epoch,
        reviewStatus: m.reviewStatus,
        deduplicated: true,
      );
    }
  }
  return null;
}

Future<PersistedMemory> currentMemory(
  AppDatabase db,
  String id,
  int version,
) async {
  final row =
      await (db.select(db.localMemories)..where(
            (m) =>
                m.id.equals(id) &
                m.deletedAt.isNull() &
                m.supersededBy.isNull(),
          ))
          .getSingleOrNull();
  if (row == null) {
    throw const MemoryPersistenceFailure(MemoryPersistenceFailureCode.notFound);
  }
  if (row.version != version) {
    throw const MemoryPersistenceFailure(
      MemoryPersistenceFailureCode.versionConflict,
    );
  }
  final record = (await hydratePersistedMemories(db, [row])).single;
  if (record.isDeleted ||
      !record.hasValidSource ||
      record.reviewStatus != MemoryReviewStatus.confirmed) {
    throw const MemoryPersistenceFailure(MemoryPersistenceFailureCode.notFound);
  }
  return record;
}

Future<void> recordMemoryRecall(
  AppDatabase db,
  Iterable<String> ids,
  DateTime now,
) async {
  final targets = ids.toSet();
  if (targets.isEmpty) return;
  final markers = List.filled(targets.length, '?').join(',');
  await db.customUpdate(
    'UPDATE local_memories SET use_count = use_count + 1, last_used_at = ? '
    'WHERE deleted_at IS NULL AND superseded_by IS NULL AND id IN ($markers) '
    'AND (expires_at IS NULL OR expires_at>?) '
    "AND EXISTS(SELECT 1 FROM memory_reviews r WHERE r.memory_id=local_memories.id AND r.status='confirmed') "
    'AND NOT EXISTS(SELECT 1 FROM local_memory_state WHERE paused=1)',
    variables: [
      Variable.withInt(now.microsecondsSinceEpoch),
      for (final id in targets) Variable.withString(id),
      Variable.withInt(now.microsecondsSinceEpoch),
    ],
    updates: {db.localMemories},
  );
}

Future<void> deleteMemory(
  AppDatabase db,
  String id,
  int? expectedVersion,
  int now,
) async {
  Never fail(MemoryPersistenceFailureCode code) =>
      throw MemoryPersistenceFailure(code);
  final row =
      await (db.select(db.localMemories)..where(
            (r) =>
                r.id.equals(id) &
                r.deletedAt.isNull() &
                r.supersededBy.isNull(),
          ))
          .getSingleOrNull();
  if (row == null) fail(MemoryPersistenceFailureCode.notFound);
  if (expectedVersion != null && expectedVersion != row.version) {
    fail(MemoryPersistenceFailureCode.versionConflict);
  }

  final updated =
      await (db.update(
        db.localMemories,
      )..where((r) => r.id.equals(id) & r.version.equals(row.version))).write(
        LocalMemoriesCompanion(
          deletedAt: Value(now),
          version: Value(row.version + 1),
          updatedAt: Value(now),
        ),
      );
  if (updated != 1) {
    fail(MemoryPersistenceFailureCode.versionConflict);
  }
  await db.customStatement(
    "INSERT INTO memory_reviews (memory_id, status, updated_at) "
    "VALUES (?, 'discarded', ?) "
    "ON CONFLICT(memory_id) DO UPDATE SET "
    "status = 'discarded', updated_at = excluded.updated_at",
    [id, now],
  );
  await db.customStatement('DELETE FROM memory_entities WHERE memory_id = ?', [
    id,
  ]);
  await purgeMemorySearchTokens(db, memoryIds: [id]);
}

String validatedMemoryContent(String content) {
  final trimmed = content.trim();
  if (trimmed.isEmpty || trimmed.length > 10000 || content.contains('\u0000')) {
    throw const MemoryPersistenceFailure(
      MemoryPersistenceFailureCode.validation,
    );
  }
  return trimmed;
}

String validatedMemoryKind(String kindId) {
  final trimmed = kindId.trim();
  if (trimmed.isEmpty ||
      trimmed.length > 80 ||
      !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(trimmed)) {
    throw const MemoryPersistenceFailure(
      MemoryPersistenceFailureCode.validation,
    );
  }
  return trimmed;
}
