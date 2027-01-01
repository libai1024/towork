import 'app_database.dart';

const String memoryReviewsTable = 'memory_reviews';
const String memoryEntitiesTable = 'memory_entities';

const List<String> memoryReviewSchemaTables = [
  memoryReviewsTable,
  memoryEntitiesTable,
];

const List<String> memoryReviewSchemaTriggers = [
  'memory_review_after_memory_tombstone',
  'memory_review_after_memory_delete',
];

final Expando<Future<void>> _installedMemoryReviewSchema = Expando(
  'memory_review_schema',
);

/// Installs D4 memory review and entity association tables, indexes, and
/// deletion triggers using raw SQLite statements, then backfills pre-existing
/// `local_memories` rows as `'confirmed'` (or `'discarded'` when tombstoned)
/// while keeping missing `occurred_at` values `NULL` (unknown).
///
/// Designed to be invoked inside `AppDatabase` creation/upgrade transactions
/// (`workspace_evolution.dart`) as well as isolated test databases.
Future<void> installMemoryReviewSchema(AppDatabase db) async {
  await db.customStatement('''
CREATE TABLE IF NOT EXISTS memory_reviews (
  memory_id TEXT NOT NULL PRIMARY KEY,
  status TEXT NOT NULL CHECK (status IN ('pending', 'confirmed', 'discarded')),
  occurred_at INTEGER,
  source_todo_id TEXT,
  source_capture_id TEXT,
  reviewed_at INTEGER,
  updated_at INTEGER NOT NULL
)
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS memory_reviews_status_updated
ON memory_reviews (status, updated_at DESC)
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS memory_reviews_todo
ON memory_reviews (source_todo_id)
WHERE source_todo_id IS NOT NULL
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS memory_reviews_capture
ON memory_reviews (source_capture_id)
WHERE source_capture_id IS NOT NULL
''');

  await db.customStatement('''
CREATE TABLE IF NOT EXISTS memory_entities (
  memory_id TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  entity_label TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (memory_id, entity_type, entity_id)
)
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS memory_entities_lookup
ON memory_entities (entity_type, entity_id)
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS memory_entities_label
ON memory_entities (entity_label COLLATE NOCASE)
''');

  await db.customStatement('''
CREATE TRIGGER IF NOT EXISTS memory_review_after_memory_tombstone
AFTER UPDATE OF deleted_at ON local_memories
WHEN NEW.deleted_at IS NOT NULL
BEGIN
  INSERT INTO memory_reviews (memory_id, status, updated_at)
  VALUES (NEW.id, 'discarded', NEW.updated_at)
  ON CONFLICT(memory_id) DO UPDATE SET
    status = 'discarded',
    updated_at = NEW.updated_at;
  DELETE FROM memory_entities WHERE memory_id = NEW.id;
END
''');

  await db.customStatement('''
CREATE TRIGGER IF NOT EXISTS memory_review_after_memory_delete
AFTER DELETE ON local_memories
BEGIN
  DELETE FROM memory_reviews WHERE memory_id = OLD.id;
  DELETE FROM memory_entities WHERE memory_id = OLD.id;
END
''');

  // Legacy memories become visible ('confirmed'); missing occurred_at stays NULL.
  await db.customStatement('''
INSERT OR IGNORE INTO memory_reviews (
  memory_id,
  status,
  occurred_at,
  source_todo_id,
  source_capture_id,
  reviewed_at,
  updated_at
)
SELECT
  id,
  CASE WHEN deleted_at IS NULL THEN 'confirmed' ELSE 'discarded' END,
  NULL,
  NULL,
  NULL,
  NULL,
  updated_at
FROM local_memories
''');

  await _verifyColumns(db);
  _installedMemoryReviewSchema[db] = Future<void>.value();
}

Future<void> _verifyColumns(AppDatabase db) async {
  await db
      .customSelect(
        'SELECT memory_id, status, occurred_at, source_todo_id, '
        'source_capture_id, reviewed_at, updated_at '
        'FROM memory_reviews LIMIT 0',
      )
      .get();
  await db
      .customSelect(
        'SELECT memory_id, entity_type, entity_id, entity_label, created_at '
        'FROM memory_entities LIMIT 0',
      )
      .get();
}

/// Ensures D4 schema and legacy backfill are ready on [db] without taking a
/// write lock when another connection or migration has already installed them.
Future<void> ensureMemoryReviewSchema(AppDatabase db) {
  final cached = _installedMemoryReviewSchema[db];
  if (cached != null) return cached;
  final pending = () async {
    final tables = await db
        .customSelect(
          "SELECT COUNT(*) AS total FROM sqlite_master "
          "WHERE type = 'table' AND name IN ('memory_reviews', 'memory_entities')",
        )
        .getSingle();
    if (tables.read<int>('total') == 2) {
      await _verifyColumns(db);
      final missing = await db
          .customSelect(
            'SELECT 1 FROM local_memories m '
            'WHERE NOT EXISTS ('
            '  SELECT 1 FROM memory_reviews r WHERE r.memory_id = m.id'
            ') LIMIT 1',
          )
          .get();
      if (missing.isEmpty) return;
    }
    await installMemoryReviewSchema(db);
  }();
  _installedMemoryReviewSchema[db] = pending;
  return pending.catchError((Object error) {
    if (identical(_installedMemoryReviewSchema[db], pending)) {
      _installedMemoryReviewSchema[db] = null;
    }
    throw error;
  });
}
