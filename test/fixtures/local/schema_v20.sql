-- Drift schema 20, DDL only, from a fresh AppDatabase.
CREATE TABLE activity_events (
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
);
CREATE TABLE activity_restored_todos (
  todo_id TEXT NOT NULL PRIMARY KEY
);
CREATE TABLE activity_timeline_meta (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  backfill_rowid INTEGER NOT NULL DEFAULT 0,
  revision INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE activity_timeline_prefs (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  on_this_day_dismissed INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE "agent_run_events" ("run_id" TEXT NOT NULL, "sequence" INTEGER NOT NULL, "payload" TEXT NOT NULL, PRIMARY KEY ("run_id", "sequence"));
CREATE TABLE "agent_run_rows" ("id" TEXT NOT NULL, "session_id" TEXT NOT NULL, "input_id" TEXT NOT NULL, "revision" INTEGER NOT NULL, "status" TEXT NOT NULL, "initial_request" TEXT NOT NULL, "payload" TEXT NOT NULL, PRIMARY KEY ("id"), UNIQUE ("session_id", "input_id"));
CREATE TABLE "app_preference_rows" ("singleton_id" INTEGER NOT NULL, "version" INTEGER NOT NULL, "payload" TEXT NOT NULL, PRIMARY KEY ("singleton_id"));
CREATE TABLE capture_log (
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
);
CREATE TABLE capture_metric_events (
  event_key TEXT NOT NULL PRIMARY KEY,
  capture_id TEXT NOT NULL,
  entry_source TEXT NOT NULL,
  outcome TEXT NOT NULL,
  failure_code TEXT,
  recorded_at INTEGER NOT NULL
);
CREATE TABLE capture_todo_links (
  capture_id TEXT NOT NULL,
  operation_id TEXT NOT NULL,
  todo_id TEXT NOT NULL PRIMARY KEY,
  series_id TEXT,
  item_index INTEGER NOT NULL,
  is_primary INTEGER NOT NULL DEFAULT 1,
  parse_state TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  deleted_at INTEGER
);
CREATE TABLE "chat_conversations" ("id" TEXT NOT NULL, "title" TEXT NOT NULL, "revision" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "chat_turns" ("input_id" TEXT NOT NULL, "session_id" TEXT NOT NULL, "run_id" TEXT NOT NULL UNIQUE, "content" TEXT NOT NULL, "position" INTEGER NOT NULL, "history_start" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, "agent_enabled" INTEGER NOT NULL CHECK ("agent_enabled" IN (0, 1)), "undone_at" INTEGER NULL, PRIMARY KEY ("input_id"), UNIQUE ("session_id", "position"));
CREATE TABLE "credential_cleanup" ("reference" TEXT NOT NULL, PRIMARY KEY ("reference"));
CREATE TABLE "local_attachments" ("id" TEXT NOT NULL, "input_id" TEXT NOT NULL UNIQUE, "table_id" TEXT NOT NULL, "display_name" TEXT NOT NULL, "mime" TEXT NOT NULL, "original_hash" TEXT NOT NULL, "original_size" INTEGER NOT NULL, "model_hash" TEXT NOT NULL, "model_size" INTEGER NOT NULL, "width" INTEGER NOT NULL, "height" INTEGER NOT NULL, "state" TEXT NOT NULL, "created_at" INTEGER NOT NULL, PRIMARY KEY ("id"));
CREATE TABLE "local_job_rows" ("id" TEXT NOT NULL, "unique_key" TEXT NOT NULL UNIQUE, "type" TEXT NOT NULL, "payload" TEXT NOT NULL, "digest" TEXT NOT NULL, "status" TEXT NOT NULL, "due_at" INTEGER NOT NULL, "next_attempt_at" INTEGER NOT NULL, "attempts" INTEGER NOT NULL, "max_attempts" INTEGER NOT NULL, "lease_epoch" INTEGER NOT NULL, "lease_owner" TEXT NULL, "lease_expires_at" INTEGER NULL, "lease_started_at" INTEGER NULL, "outcome" TEXT NULL, "error_code" TEXT NULL, PRIMARY KEY ("id"));
CREATE TABLE "local_memories" ("id" TEXT NOT NULL, "epoch" INTEGER NOT NULL, "kind_id" TEXT NOT NULL, "content" TEXT NOT NULL, "source" TEXT NOT NULL, "source_message_id" TEXT NULL, "source_session_id" TEXT NULL, "source_record_id" TEXT NULL, "confidence" REAL NOT NULL, "expires_at" INTEGER NULL, "topic_key" TEXT NULL, "scope" TEXT NOT NULL DEFAULT 'global', "aliases" TEXT NOT NULL DEFAULT '[]', "pinned" INTEGER NOT NULL DEFAULT 0 CHECK ("pinned" IN (0, 1)), "superseded_by" TEXT NULL, "use_count" INTEGER NOT NULL DEFAULT 0, "last_used_at" INTEGER NULL, "replaces_id" TEXT NULL, "replaces_version" INTEGER NULL, "version" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "local_memory_state" ("id" INTEGER NOT NULL DEFAULT 1, "epoch" INTEGER NOT NULL, "paused" INTEGER NOT NULL CHECK ("paused" IN (0, 1)), "updated_at" INTEGER NOT NULL, PRIMARY KEY ("id"));
CREATE TABLE "local_profiles" ("singleton_id" INTEGER NOT NULL, "local_user_id" TEXT NOT NULL UNIQUE, "nickname" TEXT NOT NULL, "version" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, PRIMARY KEY ("singleton_id"));
CREATE TABLE "local_reports" ("id" TEXT NOT NULL, "kind" TEXT NOT NULL, "start_at" INTEGER NOT NULL, "end_at" INTEGER NOT NULL, "timezone" TEXT NOT NULL, "snapshot" TEXT NOT NULL, "status" TEXT NOT NULL, "summary" TEXT NULL, "template_id" TEXT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "period_state" TEXT NOT NULL DEFAULT 'finalized', "revision" INTEGER NOT NULL DEFAULT 1, "metrics_hash" TEXT NOT NULL DEFAULT '', "metrics_version" INTEGER NOT NULL DEFAULT 1, "summary_hash" TEXT NULL, "summary_revision" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE memory_entities (
  memory_id TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  entity_label TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (memory_id, entity_type, entity_id)
);
CREATE TABLE memory_reviews (
  memory_id TEXT NOT NULL PRIMARY KEY,
  status TEXT NOT NULL CHECK (status IN ('pending', 'confirmed', 'discarded')),
  occurred_at INTEGER,
  source_todo_id TEXT,
  source_capture_id TEXT,
  reviewed_at INTEGER,
  updated_at INTEGER NOT NULL
);
CREATE TABLE "notification_attempts" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "job_id" TEXT NOT NULL, "lease_epoch" INTEGER NOT NULL, "payload" TEXT NOT NULL, "cancelled" INTEGER NOT NULL DEFAULT 0 CHECK ("cancelled" IN (0, 1)), UNIQUE ("job_id", "lease_epoch"));
CREATE TABLE "provider_accounts" ("id" TEXT NOT NULL, "product" TEXT NOT NULL, "region" TEXT NOT NULL, "model" TEXT NOT NULL, "base_url" TEXT NULL, "disable_thinking" INTEGER NOT NULL CHECK ("disable_thinking" IN (0, 1)), "credential_ref" TEXT NULL, "position" INTEGER NOT NULL, "auto_route" INTEGER NOT NULL CHECK ("auto_route" IN (0, 1)), "cooldown_until" INTEGER NULL, "cooldown_reason" TEXT NULL, "quota_payload" TEXT NULL, PRIMARY KEY ("id"));
CREATE TABLE "provider_configurations" ("id" INTEGER NOT NULL, "product" TEXT NOT NULL, "region" TEXT NOT NULL, "model" TEXT NOT NULL, "disable_thinking" INTEGER NOT NULL CHECK ("disable_thinking" IN (0, 1)), "version" INTEGER NOT NULL, "credential_ref" TEXT NULL, "account_id" TEXT NULL, PRIMARY KEY ("id"));
CREATE TABLE "report_periods" ("period_key" TEXT NOT NULL, "report_id" TEXT NOT NULL UNIQUE, PRIMARY KEY ("period_key"));
CREATE TABLE "report_revisions" ("report_id" TEXT NOT NULL, "revision" INTEGER NOT NULL, "document" TEXT NOT NULL, "operation_id" TEXT NOT NULL UNIQUE, PRIMARY KEY ("report_id", "revision"));
CREATE TABLE search_refs (
    seq INTEGER PRIMARY KEY, kind TEXT NOT NULL, ref TEXT NOT NULL,
    dirty INTEGER NOT NULL DEFAULT 1, UNIQUE(kind,ref));
CREATE TABLE todo_history (
    id TEXT PRIMARY KEY NOT NULL, version INTEGER NOT NULL, status TEXT NOT NULL,
    due_at INTEGER, completed_at INTEGER, cancelled_at INTEGER, deleted_at INTEGER, closed_at INTEGER);
CREATE TABLE todo_history_meta (id INTEGER PRIMARY KEY CHECK(id=1), revision INTEGER NOT NULL);
CREATE TABLE "work_categories" ("id" TEXT NOT NULL, "version" INTEGER NOT NULL, "parent_id" TEXT NULL, "archived" INTEGER NOT NULL CHECK ("archived" IN (0, 1)), "sort_order" INTEGER NOT NULL, "payload" TEXT NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "work_data_rows" ("table_id" TEXT NOT NULL, "id" TEXT NOT NULL, "version" INTEGER NOT NULL, "payload" TEXT NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "work_data_tables" ("type_id" TEXT NULL, "archived" INTEGER NOT NULL CHECK ("archived" IN (0, 1)), "schema_revision" INTEGER NOT NULL, "id" TEXT NOT NULL, "version" INTEGER NOT NULL, "payload" TEXT NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "work_table_types" ("id" TEXT NOT NULL, "version" INTEGER NOT NULL, "payload" TEXT NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "work_todo_series" ("id" TEXT NOT NULL, "version" INTEGER NOT NULL, "payload" TEXT NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "work_todos" ("series_id" TEXT NULL, "occurrence_key" TEXT NULL, "occurrence_index" INTEGER NULL, "id" TEXT NOT NULL, "version" INTEGER NOT NULL, "category_id" TEXT NULL, "status" TEXT NOT NULL, "due_at" INTEGER NULL, "sort_order" INTEGER NOT NULL, "payload" TEXT NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("id"));
CREATE TABLE "workspace_operations" ("operation_id" TEXT NOT NULL, "request_digest" TEXT NOT NULL, "source" TEXT NOT NULL, "undo_of" TEXT NULL, "receipt" TEXT NOT NULL, "changes" TEXT NOT NULL, "committed_at" INTEGER NOT NULL, PRIMARY KEY ("operation_id"));
CREATE INDEX activity_events_category_time
ON activity_events (category_id, occurred_at DESC, event_id DESC)
;
CREATE INDEX activity_events_entity
ON activity_events (entity_id, occurred_at DESC)
;
CREATE INDEX activity_events_operation
ON activity_events (operation_id)
;
CREATE INDEX activity_events_time
ON activity_events (occurred_at DESC, event_id DESC)
;
CREATE INDEX activity_events_undone_by
ON activity_events (undone_by_operation_id)
WHERE undone_by_operation_id IS NOT NULL
;
CREATE INDEX capture_log_commit_state
ON capture_log (commit_state, created_at DESC)
;
CREATE INDEX capture_log_entry_created
ON capture_log (entry_source, created_at DESC)
;
CREATE INDEX capture_log_series
ON capture_log (series_id)
WHERE series_id IS NOT NULL
;
CREATE INDEX capture_metric_events_source
ON capture_metric_events (entry_source, outcome)
;
CREATE INDEX capture_todo_links_capture
ON capture_todo_links (capture_id, item_index)
;
CREATE INDEX capture_todo_links_series
ON capture_todo_links (series_id)
WHERE series_id IS NOT NULL
;
CREATE INDEX local_memories_active_topic ON local_memories (topic_key, scope, deleted_at);
CREATE INDEX memory_entities_label
ON memory_entities (entity_label COLLATE NOCASE)
;
CREATE INDEX memory_entities_lookup
ON memory_entities (entity_type, entity_id)
;
CREATE INDEX memory_reviews_capture
ON memory_reviews (source_capture_id)
WHERE source_capture_id IS NOT NULL
;
CREATE INDEX memory_reviews_status_updated
ON memory_reviews (status, updated_at DESC)
;
CREATE INDEX memory_reviews_todo
ON memory_reviews (source_todo_id)
WHERE source_todo_id IS NOT NULL
;
CREATE INDEX search_pending ON search_refs(dirty,seq);
CREATE INDEX todo_history_due ON todo_history(status,due_at,id);
CREATE INDEX todo_history_time ON todo_history(closed_at DESC,id DESC);
CREATE INDEX work_categories_parent ON work_categories (parent_id, deleted_at);
CREATE INDEX work_data_rows_table ON work_data_rows (table_id, deleted_at);
CREATE INDEX work_data_tables_type ON work_data_tables (type_id, deleted_at);
CREATE INDEX work_todos_category ON work_todos (category_id, deleted_at);
CREATE INDEX work_todos_due ON work_todos (status, due_at, deleted_at);
CREATE UNIQUE INDEX work_todos_occurrence_index ON work_todos (series_id, occurrence_index);
CREATE UNIQUE INDEX work_todos_occurrence_key ON work_todos (series_id, occurrence_key);
CREATE TRIGGER activity_after_operation_insert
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
END;
CREATE TRIGGER activity_after_todo_delete
AFTER DELETE ON work_todos
BEGIN
  DELETE FROM activity_events WHERE entity_id = OLD.id;
  DELETE FROM activity_restored_todos WHERE todo_id = OLD.id;
  UPDATE activity_timeline_meta SET revision = revision + 1 WHERE id = 1;
END;
CREATE TRIGGER activity_after_todo_meta_change
AFTER UPDATE ON work_todos
WHEN OLD.deleted_at IS NULL AND NEW.deleted_at IS NULL
  AND (OLD.category_id IS NOT NEW.category_id OR OLD.payload IS NOT NEW.payload)
BEGIN
  UPDATE activity_timeline_meta SET revision = revision + 1 WHERE id = 1;
END;
CREATE TRIGGER activity_after_todo_restore
AFTER UPDATE OF deleted_at ON work_todos
WHEN OLD.deleted_at IS NOT NULL AND NEW.deleted_at IS NULL
BEGIN
  INSERT OR IGNORE INTO activity_restored_todos (todo_id) VALUES (NEW.id);
  UPDATE activity_timeline_meta SET revision = revision + 1 WHERE id = 1;
END;
CREATE TRIGGER activity_after_todo_tombstone
AFTER UPDATE OF deleted_at ON work_todos
WHEN NEW.deleted_at IS NOT NULL
BEGIN
  DELETE FROM activity_events WHERE entity_id = NEW.id;
  DELETE FROM activity_restored_todos WHERE todo_id = NEW.id;
  UPDATE activity_timeline_meta SET revision = revision + 1 WHERE id = 1;
END;
CREATE TRIGGER capture_links_after_todo_delete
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
END;
CREATE TRIGGER capture_links_after_todo_tombstone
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
END;
CREATE TRIGGER capture_log_after_operation_undo
AFTER INSERT ON workspace_operations
WHEN NEW.undo_of IS NOT NULL OR json_array_length(NEW.receipt, '$.undo_of') > 0
BEGIN
  UPDATE capture_log
  SET commit_state = 'undone',
      parse_state = 'undone',
      undone_at = COALESCE(undone_at, NEW.committed_at),
      raw_text = NULL,
      raw_cleared_at = COALESCE(raw_cleared_at, NEW.committed_at),
      deleted_at = COALESCE(deleted_at, NEW.committed_at)
  WHERE operation_id = NEW.undo_of
     OR operation_id IN (SELECT value FROM json_each(NEW.receipt,'$.undo_of'));
END;
CREATE TRIGGER capture_log_after_series_delete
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
END;
CREATE TRIGGER capture_log_after_series_tombstone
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
END;
CREATE TRIGGER capture_log_raw_immutable
BEFORE UPDATE OF raw_text ON capture_log
WHEN OLD.raw_text IS NOT NULL
  AND NEW.raw_text IS NOT NULL
  AND NEW.raw_text != OLD.raw_text
BEGIN
  SELECT RAISE(ABORT, 'capture_raw_text_immutable');
END;
CREATE TRIGGER capture_log_raw_no_revive
BEFORE UPDATE OF raw_text ON capture_log
WHEN OLD.raw_cleared_at IS NOT NULL
  AND NEW.raw_text IS NOT NULL
BEGIN
  SELECT RAISE(ABORT, 'capture_raw_text_cleared');
END;
CREATE TRIGGER memory_review_after_memory_delete
AFTER DELETE ON local_memories
BEGIN
  DELETE FROM memory_reviews WHERE memory_id = OLD.id;
  DELETE FROM memory_entities WHERE memory_id = OLD.id;
END;
CREATE TRIGGER memory_review_after_memory_tombstone
AFTER UPDATE OF deleted_at ON local_memories
WHEN NEW.deleted_at IS NOT NULL
BEGIN
  INSERT INTO memory_reviews (memory_id, status, updated_at)
  VALUES (NEW.id, 'discarded', NEW.updated_at)
  ON CONFLICT(memory_id) DO UPDATE SET
    status = 'discarded',
    updated_at = NEW.updated_at;
  DELETE FROM memory_entities WHERE memory_id = NEW.id;
END;
CREATE TRIGGER memory_review_after_supersession
    AFTER UPDATE OF superseded_by ON local_memories
    WHEN NEW.superseded_by IS NOT NULL
    BEGIN
      UPDATE memory_reviews SET status='discarded', updated_at=NEW.updated_at
        WHERE memory_id=NEW.id;
      DELETE FROM memory_entities WHERE memory_id=NEW.id;
    END;
CREATE TRIGGER search_memory_delete AFTER delete ON local_memories BEGIN
        INSERT INTO search_refs(kind,ref) VALUES('memory',OLD.id)
        ON CONFLICT(kind,ref) DO UPDATE SET dirty=1;
        END;
CREATE TRIGGER search_memory_insert AFTER insert ON local_memories BEGIN
        INSERT INTO search_refs(kind,ref) VALUES('memory',NEW.id)
        ON CONFLICT(kind,ref) DO UPDATE SET dirty=1;
        END;
CREATE TRIGGER search_memory_update AFTER update ON local_memories BEGIN
        INSERT INTO search_refs(kind,ref) VALUES('memory',NEW.id)
        ON CONFLICT(kind,ref) DO UPDATE SET dirty=1;
        END;
CREATE TRIGGER search_review_delete AFTER delete ON memory_reviews BEGIN
      UPDATE search_refs SET dirty=1 WHERE kind='memory' AND ref=OLD.memory_id;
    END;
CREATE TRIGGER search_review_insert AFTER insert ON memory_reviews BEGIN
      UPDATE search_refs SET dirty=1 WHERE kind='memory' AND ref=NEW.memory_id;
    END;
CREATE TRIGGER search_review_update AFTER update ON memory_reviews BEGIN
      UPDATE search_refs SET dirty=1 WHERE kind='memory' AND ref=NEW.memory_id;
    END;
CREATE TRIGGER search_todo_delete AFTER delete ON work_todos BEGIN
        INSERT INTO search_refs(kind,ref) VALUES('todo',OLD.id)
        ON CONFLICT(kind,ref) DO UPDATE SET dirty=1;
        END;
CREATE TRIGGER search_todo_insert AFTER insert ON work_todos BEGIN
        INSERT INTO search_refs(kind,ref) VALUES('todo',NEW.id)
        ON CONFLICT(kind,ref) DO UPDATE SET dirty=1;
        END;
CREATE TRIGGER search_todo_update AFTER update ON work_todos BEGIN
        INSERT INTO search_refs(kind,ref) VALUES('todo',NEW.id)
        ON CONFLICT(kind,ref) DO UPDATE SET dirty=1;
        END;
CREATE TRIGGER todo_history_delete AFTER DELETE ON work_todos BEGIN
      DELETE FROM todo_history WHERE id=OLD.id;
      UPDATE todo_history_meta SET revision=revision+1;
    END;
CREATE TRIGGER todo_history_insert AFTER insert ON work_todos BEGIN
      INSERT INTO todo_history SELECT NEW.id,NEW.version,NEW.status,NEW.due_at,
    CAST(strftime('%s',substr(json_extract(NEW.payload,'$.completed_at'),1,19)) AS INTEGER)*1000000 + CAST(substr(rtrim(substr(json_extract(NEW.payload,'$.completed_at'),21),'Z')||'000000',1,6) AS INTEGER),CAST(strftime('%s',substr(json_extract(NEW.payload,'$.cancelled_at'),1,19)) AS INTEGER)*1000000 + CAST(substr(rtrim(substr(json_extract(NEW.payload,'$.cancelled_at'),21),'Z')||'000000',1,6) AS INTEGER),NEW.deleted_at,
    CASE WHEN NEW.deleted_at IS NOT NULL THEN NEW.deleted_at
         WHEN NEW.status='done' THEN COALESCE(CAST(strftime('%s',substr(json_extract(NEW.payload,'$.completed_at'),1,19)) AS INTEGER)*1000000 + CAST(substr(rtrim(substr(json_extract(NEW.payload,'$.completed_at'),21),'Z')||'000000',1,6) AS INTEGER),NEW.updated_at)
         WHEN NEW.status='cancelled' THEN COALESCE(CAST(strftime('%s',substr(json_extract(NEW.payload,'$.cancelled_at'),1,19)) AS INTEGER)*1000000 + CAST(substr(rtrim(substr(json_extract(NEW.payload,'$.cancelled_at'),21),'Z')||'000000',1,6) AS INTEGER),NEW.updated_at)
    END
      ON CONFLICT(id) DO UPDATE SET version=excluded.version,status=excluded.status,
        due_at=excluded.due_at,completed_at=excluded.completed_at,cancelled_at=excluded.cancelled_at,
        deleted_at=excluded.deleted_at,closed_at=excluded.closed_at
        WHERE excluded.version>=todo_history.version;
      UPDATE todo_history_meta SET revision=revision+1;
    END;
CREATE TRIGGER todo_history_update AFTER update ON work_todos BEGIN
      INSERT INTO todo_history SELECT NEW.id,NEW.version,NEW.status,NEW.due_at,
    CAST(strftime('%s',substr(json_extract(NEW.payload,'$.completed_at'),1,19)) AS INTEGER)*1000000 + CAST(substr(rtrim(substr(json_extract(NEW.payload,'$.completed_at'),21),'Z')||'000000',1,6) AS INTEGER),CAST(strftime('%s',substr(json_extract(NEW.payload,'$.cancelled_at'),1,19)) AS INTEGER)*1000000 + CAST(substr(rtrim(substr(json_extract(NEW.payload,'$.cancelled_at'),21),'Z')||'000000',1,6) AS INTEGER),NEW.deleted_at,
    CASE WHEN NEW.deleted_at IS NOT NULL THEN NEW.deleted_at
         WHEN NEW.status='done' THEN COALESCE(CAST(strftime('%s',substr(json_extract(NEW.payload,'$.completed_at'),1,19)) AS INTEGER)*1000000 + CAST(substr(rtrim(substr(json_extract(NEW.payload,'$.completed_at'),21),'Z')||'000000',1,6) AS INTEGER),NEW.updated_at)
         WHEN NEW.status='cancelled' THEN COALESCE(CAST(strftime('%s',substr(json_extract(NEW.payload,'$.cancelled_at'),1,19)) AS INTEGER)*1000000 + CAST(substr(rtrim(substr(json_extract(NEW.payload,'$.cancelled_at'),21),'Z')||'000000',1,6) AS INTEGER),NEW.updated_at)
    END
      ON CONFLICT(id) DO UPDATE SET version=excluded.version,status=excluded.status,
        due_at=excluded.due_at,completed_at=excluded.completed_at,cancelled_at=excluded.cancelled_at,
        deleted_at=excluded.deleted_at,closed_at=excluded.closed_at
        WHERE excluded.version>=todo_history.version;
      UPDATE todo_history_meta SET revision=revision+1;
    END;
