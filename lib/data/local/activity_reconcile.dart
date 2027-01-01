import 'dart:convert';

import 'package:drift/drift.dart' show Variable;

import 'app_database.dart';
import 'capture_schema.dart';

Future<bool> activityTableExists(AppDatabase db, String name) async =>
    (await db
            .customSelect(
              "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
              variables: [Variable.withString(name)],
            )
            .get())
        .isNotEmpty;

/// Sweeps deleted todos/series and undone operations across `activity_events`,
/// `capture_todo_links`, and `capture_log` inside an active SQLite transaction.
Future<void> reconcileActivityDeletionsAndCaptures(
  AppDatabase db, {
  required int nowUs,
  Map<String, ({String byOp, int at})> undoneOps = const {},
}) async {
  await db.customStatement(
    'DELETE FROM activity_events WHERE NOT EXISTS ('
    '  SELECT 1 FROM work_todos t '
    '  WHERE t.id = activity_events.entity_id AND t.deleted_at IS NULL)',
  );
  if (!await activityTableExists(db, captureMainTable)) return;

  if (await activityTableExists(db, captureLinksTable)) {
    await db.customStatement(
      'UPDATE capture_todo_links SET deleted_at = COALESCE('
      '  deleted_at, '
      '  (SELECT t.deleted_at FROM work_todos t '
      '   WHERE t.id = capture_todo_links.todo_id), ?) '
      'WHERE deleted_at IS NULL AND NOT EXISTS ('
      '  SELECT 1 FROM work_todos t '
      '  WHERE t.id = capture_todo_links.todo_id AND t.deleted_at IS NULL)',
      [nowUs],
    );
    await db.customStatement(
      'UPDATE capture_log '
      'SET raw_text = NULL, '
      '    raw_cleared_at = COALESCE(raw_cleared_at, ?), '
      '    deleted_at = CASE WHEN NOT EXISTS ('
      '      SELECT 1 FROM capture_todo_links k '
      '      WHERE k.capture_id = capture_log.capture_id '
      '        AND k.deleted_at IS NULL'
      '    ) THEN COALESCE(deleted_at, ?) ELSE deleted_at END, '
      '    parse_state = CASE WHEN NOT EXISTS ('
      '      SELECT 1 FROM capture_todo_links k '
      '      WHERE k.capture_id = capture_log.capture_id '
      '        AND k.deleted_at IS NULL'
      "    ) AND parse_state != 'undone' THEN 'deleted' ELSE parse_state END "
      'WHERE EXISTS ('
      '  SELECT 1 FROM capture_todo_links k '
      '  WHERE k.capture_id = capture_log.capture_id '
      '    AND k.deleted_at IS NOT NULL'
      ') AND (raw_text IS NOT NULL OR deleted_at IS NULL)',
      [nowUs, nowUs],
    );
  }

  await db.customStatement(
    'UPDATE capture_log '
    'SET raw_text = NULL, raw_cleared_at = COALESCE(raw_cleared_at, ?), '
    '    deleted_at = COALESCE(deleted_at, ?), '
    "    parse_state = CASE WHEN parse_state != 'undone' THEN 'deleted' "
    '      ELSE parse_state END '
    'WHERE series_id IS NOT NULL AND NOT EXISTS ('
    '  SELECT 1 FROM work_todo_series s '
    '  WHERE s.id = capture_log.series_id AND s.deleted_at IS NULL'
    ') AND (raw_text IS NOT NULL OR deleted_at IS NULL)',
    [nowUs, nowUs],
  );

  await reconcileUndoneActivityCaptures(db, undoneOps);

  await db.customStatement(
    'UPDATE capture_log '
    "SET commit_state = 'undone', parse_state = 'undone', "
    '    undone_at = COALESCE(undone_at, ?), raw_text = NULL, '
    '    raw_cleared_at = COALESCE(raw_cleared_at, ?), '
    '    deleted_at = COALESCE(deleted_at, ?) '
    'WHERE EXISTS ('
    '  SELECT 1 FROM workspace_operations o '
    '  WHERE o.undo_of = capture_log.operation_id'
    ") AND (raw_text IS NOT NULL OR commit_state != 'undone')",
    [nowUs, nowUs, nowUs],
  );
}

Future<void> reconcileUndoneActivityCaptures(
  AppDatabase db,
  Map<String, ({String byOp, int at})> undoneOps,
) async {
  if (undoneOps.isEmpty || !await activityTableExists(db, captureMainTable)) {
    return;
  }
  for (final entry in undoneOps.entries) {
    await db.customStatement(
      'UPDATE capture_log '
      "SET commit_state = 'undone', parse_state = 'undone', "
      '    undone_at = COALESCE(undone_at, ?), raw_text = NULL, '
      '    raw_cleared_at = COALESCE(raw_cleared_at, ?), '
      '    deleted_at = COALESCE(deleted_at, ?) '
      'WHERE operation_id = ?',
      [entry.value.at, entry.value.at, entry.value.at, entry.key],
    );
  }
}

List<String> extractOperationUndoTargets(String? undoOf, String receiptRaw) {
  final result = <String>[if (undoOf != null && undoOf.isNotEmpty) undoOf];
  try {
    final decoded = jsonDecode(receiptRaw);
    if (decoded is Map && decoded['undo_of'] is List) {
      for (final item in decoded['undo_of'] as List) {
        if (item is String && item.isNotEmpty && !result.contains(item)) {
          result.add(item);
        }
      }
    }
  } on Object {
    // Malformed legacy receipt JSON must not abort timeline projection.
  }
  return result;
}

List<Map<String, Object?>> decodeOperationChanges(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      return [
        for (final e in decoded)
          if (e is Map) e.cast<String, Object?>(),
      ];
    }
  } on Object {
    // Skip corrupt change arrays without failing unrelated operations.
  }
  return const [];
}

String? extractRestoredTodoId(Map<String, Object?> change) {
  final before = change['before'], after = change['after'];
  if (before is Map &&
      after is Map &&
      after['kind'] == 'todo' &&
      before['deleted_at'] != null &&
      after['deleted_at'] == null &&
      after['id'] is String) {
    return after['id'] as String;
  }
  return null;
}

String? extractAfterTodoId(Map<String, Object?> change) {
  final after = change['after'];
  return after is Map && after['kind'] == 'todo' && after['id'] is String
      ? after['id'] as String
      : null;
}

int? parseActivityIsoMicros(Object? raw) => raw is String && raw.isNotEmpty
    ? DateTime.tryParse(raw)?.toUtc().microsecondsSinceEpoch
    : null;
