import 'package:drift/drift.dart';

import 'app_database.dart';
import 'memory_review_queries.dart';

Future<bool> isMemoryOnlyV14(AppDatabase db) async {
  final rows = await db.customSelect("""
    SELECT 1 FROM pragma_table_info('local_memories')
    WHERE name='superseded_by'
      AND NOT EXISTS (SELECT 1 FROM pragma_table_info('local_reports')
                      WHERE name='period_state')
  """).get();
  return rows.isNotEmpty;
}

/// Runs inside the workspace migration lock. The alternate v14 already has
/// seven memory columns, but lacks all the reporting and review tables.
Future<void> installStructuredMemories(
  AppDatabase db,
  Migrator m,
  int version,
) async {
  final t = db.localMemories;
  if (version >= 11) {
    final columns = await db
        .customSelect('PRAGMA table_info(local_memories)')
        .get();
    final existing = columns.map((row) => row.read<String>('name')).toSet();
    final incoming = [
      t.topicKey,
      t.scope,
      t.aliases,
      t.pinned,
      t.supersededBy,
      t.useCount,
      t.lastUsedAt,
    ];
    final count = incoming.where((c) => existing.contains(c.$name)).length;
    if (count != 0 && (version != 14 || count != incoming.length)) {
      throw StateError('Unexpected memory schema');
    }
    for (final column in [
      if (count == 0) ...incoming,
      t.replacesId,
      t.replacesVersion,
    ]) {
      await m.addColumn(t, column);
    }
  }
  await db.customStatement(
    'CREATE INDEX IF NOT EXISTS local_memories_active_topic '
    'ON local_memories (topic_key, scope, deleted_at)',
  );
  await db.customStatement("""
    CREATE TRIGGER memory_review_after_supersession
    AFTER UPDATE OF superseded_by ON local_memories
    WHEN NEW.superseded_by IS NOT NULL
    BEGIN
      UPDATE memory_reviews SET status='discarded', updated_at=NEW.updated_at
        WHERE memory_id=NEW.id;
      DELETE FROM memory_entities WHERE memory_id=NEW.id;
    END
  """);
  if (version == 14) {
    // Reconcile legacy conflicts deterministically, without destroying history.
    await db.customStatement("""
      UPDATE local_memories AS m SET superseded_by=(
        SELECT n.id FROM local_memories n
        WHERE n.scope=m.scope AND n.topic_key=m.topic_key
          AND n.deleted_at IS NULL AND n.superseded_by IS NULL
        ORDER BY n.updated_at DESC,n.id DESC LIMIT 1
      ) WHERE m.topic_key IS NOT NULL AND m.deleted_at IS NULL
        AND m.superseded_by IS NULL AND EXISTS(
          SELECT 1 FROM local_memories n
          WHERE n.scope=m.scope AND n.topic_key=m.topic_key
            AND n.deleted_at IS NULL AND n.superseded_by IS NULL
            AND (n.updated_at>m.updated_at OR (n.updated_at=m.updated_at AND n.id>m.id)))
    """);
    await db.customStatement(
      "UPDATE memory_reviews SET status='discarded' "
      'WHERE memory_id IN (SELECT id FROM local_memories WHERE superseded_by IS NOT NULL)',
    );
    await purgeMemorySearchTokens(db);
    await db.customStatement(
      "UPDATE search_refs SET dirty=1 WHERE kind='memory'",
    );
  }
}
