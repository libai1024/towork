import 'activity_projector.dart';
import 'app_database.dart';

export 'activity_projector.dart'
    show ActivityEventProjector, defaultActivityBackfillBatchSize;

const String activityEventsTable = 'activity_events';
const String activityMetaTable = 'activity_timeline_meta';
const String activityRestoredTable = 'activity_restored_todos';
const String activityPrefsTable = 'activity_timeline_prefs';

const List<String> activitySchemaTables = [
  activityEventsTable,
  activityMetaTable,
  activityRestoredTable,
  activityPrefsTable,
];

const List<String> activitySchemaTriggers = [
  'activity_after_operation_insert',
  'activity_after_todo_tombstone',
  'activity_after_todo_restore',
  'activity_after_todo_delete',
  'activity_after_todo_meta_change',
];

/// Installs rebuildable raw SQL tables, indexes, and lightweight invalidation
/// triggers for the D3 activity timeline.
///
/// None of these tables enter portable backup archives: they are derived solely
/// from `workspace_operations.changes` and live `work_todos` visibility, plus
/// a local single-row card-dismiss preference.
Future<void> installActivitySchema(
  AppDatabase db, {
  bool backfill = true,
}) async {
  await db.customStatement('''
CREATE TABLE IF NOT EXISTS activity_events (
  event_id TEXT NOT NULL PRIMARY KEY,
  operation_id TEXT NOT NULL,
  op_rowid INTEGER NOT NULL,
  entity_id TEXT NOT NULL,
  event_kind TEXT NOT NULL,
  occurred_at INTEGER NOT NULL,
  committed_at INTEGER NOT NULL,
  title TEXT NOT NULL,
  category_id TEXT,
  operation_source TEXT NOT NULL,
  todo_source TEXT NOT NULL,
  source_message_id TEXT,
  previous_due_at INTEGER,
  due_at INTEGER,
  is_undone INTEGER NOT NULL DEFAULT 0,
  undone_by_operation_id TEXT,
  undone_at INTEGER,
  UNIQUE (operation_id, entity_id, event_kind)
)
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS activity_events_time
ON activity_events (occurred_at DESC, event_id DESC)
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS activity_events_entity
ON activity_events (entity_id, occurred_at DESC)
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS activity_events_operation
ON activity_events (operation_id)
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS activity_events_undone_by
ON activity_events (undone_by_operation_id)
WHERE undone_by_operation_id IS NOT NULL
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS activity_events_category_time
ON activity_events (category_id, occurred_at DESC, event_id DESC)
''');

  await db.customStatement('''
CREATE TABLE IF NOT EXISTS activity_timeline_meta (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  backfill_rowid INTEGER NOT NULL DEFAULT 0,
  revision INTEGER NOT NULL DEFAULT 0
)
''');
  await db.customStatement(
    'INSERT OR IGNORE INTO activity_timeline_meta '
    '(id, backfill_rowid, revision) VALUES (1, 0, 0)',
  );

  await db.customStatement('''
CREATE TABLE IF NOT EXISTS activity_restored_todos (
  todo_id TEXT NOT NULL PRIMARY KEY
)
''');

  await db.customStatement('''
CREATE TABLE IF NOT EXISTS activity_timeline_prefs (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  on_this_day_dismissed INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0
)
''');
  await db.customStatement(
    'INSERT OR IGNORE INTO activity_timeline_prefs '
    '(id, on_this_day_dismissed, updated_at) VALUES (1, 0, 0)',
  );

  await db.customStatement('''
CREATE TRIGGER IF NOT EXISTS activity_after_operation_insert
AFTER INSERT ON workspace_operations
BEGIN
  UPDATE activity_events
  SET is_undone = 1,
      undone_by_operation_id = NEW.operation_id,
      undone_at = NEW.committed_at
  WHERE NEW.undo_of IS NOT NULL AND operation_id = NEW.undo_of;

  UPDATE activity_timeline_meta
  SET revision = revision + 1
  WHERE id = 1;
END
''');

  await db.customStatement('''
CREATE TRIGGER IF NOT EXISTS activity_after_todo_tombstone
AFTER UPDATE OF deleted_at ON work_todos
WHEN NEW.deleted_at IS NOT NULL
BEGIN
  DELETE FROM activity_events WHERE entity_id = NEW.id;
  DELETE FROM activity_restored_todos WHERE todo_id = NEW.id;
  UPDATE activity_timeline_meta SET revision = revision + 1 WHERE id = 1;
END
''');

  await db.customStatement('''
CREATE TRIGGER IF NOT EXISTS activity_after_todo_restore
AFTER UPDATE OF deleted_at ON work_todos
WHEN OLD.deleted_at IS NOT NULL AND NEW.deleted_at IS NULL
BEGIN
  INSERT OR IGNORE INTO activity_restored_todos (todo_id) VALUES (NEW.id);
  UPDATE activity_timeline_meta SET revision = revision + 1 WHERE id = 1;
END
''');

  await db.customStatement('''
CREATE TRIGGER IF NOT EXISTS activity_after_todo_delete
AFTER DELETE ON work_todos
BEGIN
  DELETE FROM activity_events WHERE entity_id = OLD.id;
  DELETE FROM activity_restored_todos WHERE todo_id = OLD.id;
  UPDATE activity_timeline_meta SET revision = revision + 1 WHERE id = 1;
END
''');

  await db.customStatement('''
CREATE TRIGGER IF NOT EXISTS activity_after_todo_meta_change
AFTER UPDATE ON work_todos
WHEN OLD.deleted_at IS NULL AND NEW.deleted_at IS NULL
  AND (OLD.category_id IS NOT NEW.category_id OR OLD.payload IS NOT NEW.payload)
BEGIN
  UPDATE activity_timeline_meta SET revision = revision + 1 WHERE id = 1;
END
''');

  await db
      .customSelect(
        'SELECT event_id, operation_id, op_rowid, entity_id, event_kind, '
        'occurred_at, committed_at, title, category_id, operation_source, '
        'todo_source, source_message_id, previous_due_at, due_at, is_undone, '
        'undone_by_operation_id, undone_at FROM activity_events LIMIT 0',
      )
      .get();
  await db
      .customSelect(
        'SELECT id, backfill_rowid, revision FROM activity_timeline_meta LIMIT 0',
      )
      .get();
  await db
      .customSelect(
        'SELECT id, on_this_day_dismissed, updated_at '
        'FROM activity_timeline_prefs LIMIT 0',
      )
      .get();

  // Drift starts its own transaction for every batch. The native version
  // lock already owns a transaction. First use resumes from the saved cursor.
  if (backfill) await ActivityEventProjector(db).syncAll();
}

/// Drops and deterministically rebuilds all `activity_events` from
/// `workspace_operations.changes` while preserving `activity_timeline_prefs`
/// and reconciling capture transcripts and local search indices.
Future<void> rebuildActivityTimeline(
  AppDatabase db, {
  void Function()? afterClear,
}) async {
  await installActivitySchema(db);
  await ActivityEventProjector(db).rebuild(afterClear: afterClear);
}
