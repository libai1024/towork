import 'app_database.dart';

const String captureMainTable = 'capture_log';
const String captureLinksTable = 'capture_todo_links';
const String captureMetricEventsTable = 'capture_metric_events';

const List<String> captureSchemaTables = [
  captureMainTable,
  captureLinksTable,
  captureMetricEventsTable,
];

const List<String> captureSchemaTriggers = [
  'capture_log_raw_immutable',
  'capture_log_raw_no_revive',
  'capture_links_after_todo_tombstone',
  'capture_links_after_todo_delete',
  'capture_log_after_series_tombstone',
  'capture_log_after_series_delete',
  'capture_log_after_operation_undo',
];

/// Installs V1/V2 quick-capture tables, indexes, and deletion/undo triggers
/// using raw SQL statements.
///
/// Designed to be invoked by `AppDatabase` creation and the 16 -> 17 schema
/// upgrade transaction, as well as isolated test databases. Contains no audio
/// columns or binary blobs: only textual transcripts (cleared on user purge,
/// source deletion, or receipt undo) and sanitized operational metadata.
Future<void> installCaptureSchema(AppDatabase db) async {
  await db.customStatement('''
CREATE TABLE IF NOT EXISTS capture_log (
  capture_id TEXT NOT NULL PRIMARY KEY,
  operation_id TEXT NOT NULL UNIQUE,
  entry_source TEXT NOT NULL,
  raw_text TEXT,
  parse_state TEXT NOT NULL,
  commit_state TEXT NOT NULL,
  item_count INTEGER NOT NULL DEFAULT 0,
  series_id TEXT,
  attempt_count INTEGER NOT NULL DEFAULT 0,
  first_attempt_failed INTEGER NOT NULL DEFAULT 0,
  last_failure_code TEXT,
  latency_ms INTEGER,
  staged_command_json TEXT,
  created_at INTEGER NOT NULL,
  committed_at INTEGER,
  undone_at INTEGER,
  raw_cleared_at INTEGER,
  deleted_at INTEGER
)
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS capture_log_entry_created
ON capture_log (entry_source, created_at DESC)
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS capture_log_commit_state
ON capture_log (commit_state, created_at DESC)
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS capture_log_series
ON capture_log (series_id)
WHERE series_id IS NOT NULL
''');

  await db.customStatement('''
CREATE TABLE IF NOT EXISTS capture_todo_links (
  capture_id TEXT NOT NULL,
  operation_id TEXT NOT NULL,
  todo_id TEXT NOT NULL PRIMARY KEY,
  series_id TEXT,
  item_index INTEGER NOT NULL,
  is_primary INTEGER NOT NULL DEFAULT 1,
  parse_state TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  deleted_at INTEGER
)
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS capture_todo_links_capture
ON capture_todo_links (capture_id, item_index)
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS capture_todo_links_series
ON capture_todo_links (series_id)
WHERE series_id IS NOT NULL
''');

  await db.customStatement('''
CREATE TABLE IF NOT EXISTS capture_metric_events (
  event_key TEXT NOT NULL PRIMARY KEY,
  capture_id TEXT NOT NULL,
  entry_source TEXT NOT NULL,
  outcome TEXT NOT NULL,
  failure_code TEXT,
  recorded_at INTEGER NOT NULL
)
''');

  await db.customStatement('''
CREATE INDEX IF NOT EXISTS capture_metric_events_source
ON capture_metric_events (entry_source, outcome)
''');

  // Raw transcript immutability: once stored, raw_text can never be rewritten
  // to a different string by task edits or model refinement—only wiped to NULL.
  await db.customStatement('''
CREATE TRIGGER IF NOT EXISTS capture_log_raw_immutable
BEFORE UPDATE OF raw_text ON capture_log
WHEN OLD.raw_text IS NOT NULL
  AND NEW.raw_text IS NOT NULL
  AND NEW.raw_text != OLD.raw_text
BEGIN
  SELECT RAISE(ABORT, 'capture_raw_text_immutable');
END
''');

  await db.customStatement('''
CREATE TRIGGER IF NOT EXISTS capture_log_raw_no_revive
BEFORE UPDATE OF raw_text ON capture_log
WHEN OLD.raw_cleared_at IS NOT NULL
  AND NEW.raw_text IS NOT NULL
BEGIN
  SELECT RAISE(ABORT, 'capture_raw_text_cleared');
END
''');

  // Source todo soft-delete propagation (FC1 writes tombstones via deleted_at).
  await db.customStatement('''
CREATE TRIGGER IF NOT EXISTS capture_links_after_todo_tombstone
AFTER UPDATE OF deleted_at ON work_todos
WHEN NEW.deleted_at IS NOT NULL
BEGIN
  UPDATE capture_todo_links
  SET deleted_at = COALESCE(deleted_at, NEW.deleted_at)
  WHERE todo_id = NEW.id;

  UPDATE capture_log
  SET raw_text = NULL,
      raw_cleared_at = COALESCE(raw_cleared_at, NEW.deleted_at),
      deleted_at = CASE
        WHEN NOT EXISTS (
          SELECT 1 FROM capture_todo_links
          WHERE capture_todo_links.capture_id = capture_log.capture_id
            AND capture_todo_links.deleted_at IS NULL
        ) THEN COALESCE(deleted_at, NEW.deleted_at)
        ELSE deleted_at
      END,
      parse_state = CASE
        WHEN NOT EXISTS (
          SELECT 1 FROM capture_todo_links
          WHERE capture_todo_links.capture_id = capture_log.capture_id
            AND capture_todo_links.deleted_at IS NULL
        ) AND parse_state != 'undone' THEN 'deleted'
        ELSE parse_state
      END
  WHERE capture_id IN (
    SELECT capture_id FROM capture_todo_links WHERE todo_id = NEW.id
  );
END
''');

  await db.customStatement('''
CREATE TRIGGER IF NOT EXISTS capture_links_after_todo_delete
AFTER DELETE ON work_todos
BEGIN
  UPDATE capture_todo_links
  SET deleted_at = COALESCE(deleted_at, strftime('%s', 'now') * 1000000)
  WHERE todo_id = OLD.id;

  UPDATE capture_log
  SET raw_text = NULL,
      raw_cleared_at = COALESCE(raw_cleared_at, strftime('%s', 'now') * 1000000),
      deleted_at = CASE
        WHEN NOT EXISTS (
          SELECT 1 FROM capture_todo_links
          WHERE capture_todo_links.capture_id = capture_log.capture_id
            AND capture_todo_links.deleted_at IS NULL
        ) THEN COALESCE(deleted_at, strftime('%s', 'now') * 1000000)
        ELSE deleted_at
      END,
      parse_state = CASE
        WHEN NOT EXISTS (
          SELECT 1 FROM capture_todo_links
          WHERE capture_todo_links.capture_id = capture_log.capture_id
            AND capture_todo_links.deleted_at IS NULL
        ) AND parse_state != 'undone' THEN 'deleted'
        ELSE parse_state
      END
  WHERE capture_id IN (
    SELECT capture_id FROM capture_todo_links WHERE todo_id = OLD.id
  );
END
''');

  await db.customStatement('''
CREATE TRIGGER IF NOT EXISTS capture_log_after_series_tombstone
AFTER UPDATE OF deleted_at ON work_todo_series
WHEN NEW.deleted_at IS NOT NULL
BEGIN
  UPDATE capture_todo_links
  SET deleted_at = COALESCE(deleted_at, NEW.deleted_at)
  WHERE series_id = NEW.id;

  UPDATE capture_log
  SET raw_text = NULL,
      raw_cleared_at = COALESCE(raw_cleared_at, NEW.deleted_at),
      deleted_at = COALESCE(deleted_at, NEW.deleted_at),
      parse_state = CASE WHEN parse_state != 'undone' THEN 'deleted' ELSE parse_state END
  WHERE series_id = NEW.id;
END
''');

  await db.customStatement('''
CREATE TRIGGER IF NOT EXISTS capture_log_after_series_delete
AFTER DELETE ON work_todo_series
BEGIN
  UPDATE capture_todo_links
  SET deleted_at = COALESCE(deleted_at, strftime('%s', 'now') * 1000000)
  WHERE series_id = OLD.id;

  UPDATE capture_log
  SET raw_text = NULL,
      raw_cleared_at = COALESCE(raw_cleared_at, strftime('%s', 'now') * 1000000),
      deleted_at = COALESCE(deleted_at, strftime('%s', 'now') * 1000000),
      parse_state = CASE WHEN parse_state != 'undone' THEN 'deleted' ELSE parse_state END
  WHERE series_id = OLD.id;
END
''');

  // Receipt undo propagation (both single undo and undoMany).
  await db.customStatement('''
CREATE TRIGGER IF NOT EXISTS capture_log_after_operation_undo
AFTER INSERT ON workspace_operations
WHEN NEW.undo_of IS NOT NULL OR json_array_length(NEW.receipt, '\$.undo_of') > 0
BEGIN
  UPDATE capture_log
  SET commit_state = 'undone',
      parse_state = 'undone',
      undone_at = COALESCE(undone_at, NEW.committed_at),
      raw_text = NULL,
      raw_cleared_at = COALESCE(raw_cleared_at, NEW.committed_at),
      deleted_at = COALESCE(deleted_at, NEW.committed_at)
  WHERE operation_id = NEW.undo_of
     OR operation_id IN (SELECT value FROM json_each(NEW.receipt,'\$.undo_of'));
END
''');

  // Verify required columns before returning so any incompatible leftover table
  // aborts the enclosing migration transaction immediately.
  await db
      .customSelect(
        'SELECT capture_id, operation_id, entry_source, raw_text, parse_state, '
        'commit_state, item_count, series_id, attempt_count, first_attempt_failed, '
        'last_failure_code, latency_ms, staged_command_json, created_at, '
        'committed_at, undone_at, raw_cleared_at, deleted_at '
        'FROM capture_log LIMIT 0',
      )
      .get();
  await db
      .customSelect(
        'SELECT capture_id, operation_id, todo_id, series_id, item_index, '
        'is_primary, parse_state, created_at, deleted_at '
        'FROM capture_todo_links LIMIT 0',
      )
      .get();
  await db
      .customSelect(
        'SELECT event_key, capture_id, entry_source, outcome, failure_code, '
        'recorded_at FROM capture_metric_events LIMIT 0',
      )
      .get();
}
