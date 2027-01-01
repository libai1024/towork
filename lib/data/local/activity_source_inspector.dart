import 'package:drift/drift.dart' show QueryRow, Variable;

import '../../domain/activity/activity_models.dart';
import 'app_database.dart';
import 'capture_schema.dart';
import 'local_text_search.dart';

Future<bool> hasCaptureSchemaTables(AppDatabase db) async {
  final rows = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN (?, ?)",
        variables: [
          Variable.withString(captureMainTable),
          Variable.withString(captureLinksTable),
        ],
      )
      .get();
  return rows.length == 2;
}

String activityEventSelectSql({required bool hasCapture}) {
  final captureColumns = hasCapture
      ? 'COALESCE(cl.capture_id, cls.capture_id) AS capture_id, '
            'COALESCE(cl.entry_source, cls.entry_source) AS capture_source, '
            'CASE WHEN (cl.raw_text IS NOT NULL AND length(cl.raw_text) > 0) '
            '  OR (cls.raw_text IS NOT NULL AND length(cls.raw_text) > 0) '
            'THEN 1 ELSE 0 END AS has_raw_text, '
            'CASE WHEN ((cl.capture_id IS NOT NULL AND cl.raw_text IS NULL '
            '    AND cl.raw_cleared_at IS NOT NULL) '
            '  OR (cl.capture_id IS NULL AND cls.capture_id IS NOT NULL '
            '    AND cls.raw_text IS NULL AND cls.raw_cleared_at IS NOT NULL)) '
            'THEN 1 ELSE 0 END AS is_raw_cleared'
      : 'NULL AS capture_id, NULL AS capture_source, '
            '0 AS has_raw_text, 0 AS is_raw_cleared';
  final captureJoins = hasCapture
      ? 'LEFT JOIN capture_todo_links k '
            'ON k.todo_id = e.entity_id AND k.deleted_at IS NULL '
            'LEFT JOIN capture_log cl '
            'ON cl.capture_id = k.capture_id AND cl.deleted_at IS NULL '
            'LEFT JOIN capture_log cls '
            'ON k.capture_id IS NULL AND t.series_id IS NOT NULL '
            'AND cls.capture_id = ('
            '  SELECT c2.capture_id FROM capture_log c2 '
            '  WHERE c2.series_id = t.series_id AND c2.deleted_at IS NULL '
            '  ORDER BY c2.created_at DESC LIMIT 1)'
      : '';
  return 'SELECT e.event_id, e.operation_id, e.entity_id, e.event_kind, '
      'e.occurred_at, e.committed_at, e.title, '
      'e.category_id AS snapshot_category_id, '
      'e.operation_source, e.todo_source, e.source_message_id, '
      'e.previous_due_at, e.due_at, e.is_undone, e.undone_by_operation_id, '
      'e.undone_at, t.version AS todo_version, '
      't.category_id AS current_category_id, '
      "COALESCE(json_extract(t.payload, '\$.title'), e.title) AS current_title, "
      "COALESCE(json_extract(t.payload, '\$.source_message_id'), "
      '  e.source_message_id) AS live_source_message_id, '
      '$captureColumns '
      'FROM activity_events e '
      'JOIN work_todos t ON t.id = e.entity_id AND t.deleted_at IS NULL '
      '$captureJoins';
}

ActivityEvent decodeActivityEventRow(QueryRow row) => ActivityEvent(
  eventId: row.read<String>('event_id'),
  operationId: row.read<String>('operation_id'),
  entityId: row.read<String>('entity_id'),
  kind: ActivityEventKind.fromWire(row.read<String>('event_kind')),
  occurredAtMicros: row.read<int>('occurred_at'),
  committedAtMicros: row.read<int>('committed_at'),
  title: row.read<String>('title'),
  currentTitle: row.read<String>('current_title'),
  todoVersion: row.read<int>('todo_version'),
  categoryId: row.readNullable<String>('current_category_id'),
  snapshotCategoryId: row.readNullable<String>('snapshot_category_id'),
  operationSource: row.read<String>('operation_source'),
  todoSource: row.read<String>('todo_source'),
  sourceMessageId: row.readNullable<String>('live_source_message_id'),
  captureId: row.readNullable<String>('capture_id'),
  captureSource: row.readNullable<String>('capture_source'),
  hasRawTranscript: row.read<int>('has_raw_text') != 0,
  isRawTranscriptCleared: row.read<int>('is_raw_cleared') != 0,
  previousDueAtMicros: row.readNullable<int>('previous_due_at'),
  dueAtMicros: row.readNullable<int>('due_at'),
  isUndone: row.read<int>('is_undone') != 0,
  undoneByOperationId: row.readNullable<String>('undone_by_operation_id'),
  undoneAtMicros: row.readNullable<int>('undone_at'),
);

Future<bool> _hasSearchTable(AppDatabase db) async =>
    (await db
            .customSelect(
              "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'search_refs'",
            )
            .get())
        .isNotEmpty;

String _escapeLike(String term) =>
    '%${term.replaceAll('!', '!!').replaceAll('%', '!%').replaceAll('_', '!_')}%';

/// Matches live non-deleted todo IDs using D2 [LocalTextSearch] plus live V1
/// `capture_log.raw_text` literal matching.
Future<({Set<String> todoIds, bool fullText})> matchActivityTodoIds(
  AppDatabase db, {
  required String query,
  required DateTime Function() clock,
  List<String>? terms,
  bool fullTextEnabled = true,
  Map<String, String>? excerptsOut,
}) async {
  final trimmed = query.trim();
  final words = (terms ?? (trimmed.isEmpty ? const <String>[] : [trimmed]))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .take(ActivityRecallQuery.maxTerms)
      .toList();
  if (words.isEmpty) return (todoIds: const <String>{}, fullText: false);

  final matched = <String>{};
  var usedFullText = false;

  if (await _hasSearchTable(db)) {
    final search = LocalTextSearch(db, enabled: fullTextEnabled, now: clock);
    for (var offset = 0; offset < 200; offset += 50) {
      final res = await search.search(
        trimmed,
        kinds: const {'todo'},
        terms: words,
        limit: 50,
        offset: offset,
      );
      if (offset == 0) usedFullText = res.fullText;
      for (final hit in res.hits) {
        matched.add(hit.id);
        excerptsOut?.putIfAbsent(hit.id, () => hit.excerpt);
      }
      if (res.hits.length < 50) break;
    }
  } else {
    final predicates = words
        .map(
          (_) =>
              "(COALESCE(json_extract(t.payload, '\$.title'), '') || char(10) || "
              "COALESCE(json_extract(t.payload, '\$.note'), '')) "
              "LIKE ? ESCAPE '!'",
        )
        .join(' OR ');
    final rows = await db
        .customSelect(
          'SELECT t.id, '
          "COALESCE(json_extract(t.payload, '\$.title'), '') AS title "
          'FROM work_todos t WHERE t.deleted_at IS NULL AND ($predicates) LIMIT 200',
          variables: [
            for (final w in words) Variable.withString(_escapeLike(w)),
          ],
        )
        .get();
    for (final r in rows) {
      final id = r.read<String>('id');
      matched.add(id);
      excerptsOut?.putIfAbsent(
        id,
        () => clipActivityRunes(r.read<String>('title'), 120),
      );
    }
  }

  if (await hasCaptureSchemaTables(db)) {
    final predicates = words
        .map((_) => "cl.raw_text LIKE ? ESCAPE '!'")
        .join(' OR ');
    final captureRows = await db
        .customSelect(
          'SELECT k.todo_id, '
          "COALESCE(json_extract(t.payload, '\$.title'), '') AS title "
          'FROM capture_todo_links k '
          'JOIN capture_log cl ON cl.capture_id = k.capture_id '
          'JOIN work_todos t ON t.id = k.todo_id '
          'WHERE k.deleted_at IS NULL AND cl.deleted_at IS NULL '
          '  AND t.deleted_at IS NULL AND cl.raw_text IS NOT NULL '
          '  AND ($predicates) LIMIT 200',
          variables: [
            for (final w in words) Variable.withString(_escapeLike(w)),
          ],
        )
        .get();
    for (final r in captureRows) {
      final id = r.read<String>('todo_id');
      matched.add(id);
      excerptsOut?.putIfAbsent(
        id,
        () => clipActivityRunes(r.read<String>('title'), 120),
      );
    }
  }
  return (todoIds: matched, fullText: usedFullText);
}

Future<ActivitySourceInspection> inspectActivityEventSource(
  AppDatabase db, {
  required String eventId,
  int? expectedTodoVersion,
}) => db.transaction(() async {
  final parsedTodoId = parseEntityIdFromActivityEventId(eventId);
  final hasCapture = await hasCaptureSchemaTables(db);
  final rows = await db
      .customSelect(
        '${activityEventSelectSql(hasCapture: hasCapture)} WHERE e.event_id = ?',
        variables: [Variable.withString(eventId)],
      )
      .get();

  if (rows.isEmpty) {
    return ActivitySourceInspection(
      eventId: eventId,
      todoId: parsedTodoId,
      status: ActivitySourceStatus.sourceDeleted,
    );
  }

  final event = decodeActivityEventRow(rows.single);
  if (hasCapture) {
    final captureRows = await db
        .customSelect(
          'SELECT cl.capture_id, cl.entry_source, cl.raw_text, '
          'cl.raw_cleared_at, cl.created_at, cl.deleted_at, cl.undone_at '
          'FROM capture_todo_links k '
          'JOIN capture_log cl ON cl.capture_id = k.capture_id '
          'WHERE k.todo_id = ? '
          'UNION ALL '
          'SELECT cl2.capture_id, cl2.entry_source, cl2.raw_text, '
          'cl2.raw_cleared_at, cl2.created_at, cl2.deleted_at, cl2.undone_at '
          'FROM work_todos t '
          'JOIN capture_log cl2 ON cl2.series_id = t.series_id '
          'WHERE t.id = ? AND t.series_id IS NOT NULL LIMIT 1',
          variables: [
            Variable.withString(event.entityId),
            Variable.withString(event.entityId),
          ],
        )
        .get();

    if (captureRows.isNotEmpty) {
      final cap = captureRows.first;
      final capId = cap.read<String>('capture_id');
      final capSource = cap.read<String>('entry_source');
      final capCreated = cap.read<int>('created_at');
      final raw = cap.readNullable<String>('raw_text');
      final capDeleted = cap.readNullable<int>('deleted_at') != null;
      final capUndone = cap.readNullable<int>('undone_at') != null;
      final rawCleared = cap.readNullable<int>('raw_cleared_at') != null;

      if (!capDeleted && !capUndone && raw != null && raw.isNotEmpty) {
        return ActivitySourceInspection(
          eventId: eventId,
          todoId: event.entityId,
          status: ActivitySourceStatus.available,
          event: event,
          currentTodoVersion: event.todoVersion,
          rawTranscript: raw,
          captureId: capId,
          captureSource: capSource,
          captureCreatedAtMicros: capCreated,
        );
      }
      if (rawCleared || capDeleted || capUndone) {
        return ActivitySourceInspection(
          eventId: eventId,
          todoId: event.entityId,
          status: ActivitySourceStatus.transcriptCleared,
          event: event,
          currentTodoVersion: event.todoVersion,
          captureId: capId,
          captureSource: capSource,
          captureCreatedAtMicros: capCreated,
        );
      }
    }
  }

  final msgId = event.sourceMessageId;
  if (msgId != null && msgId.isNotEmpty) {
    final turnRows = await db
        .customSelect(
          'SELECT p.session_id, p.content FROM chat_turns p '
          'JOIN chat_conversations c ON c.id = p.session_id '
          'WHERE p.input_id = ? AND p.undone_at IS NULL AND c.deleted_at IS NULL',
          variables: [Variable.withString(msgId)],
        )
        .get();
    if (turnRows.isNotEmpty) {
      final turn = turnRows.single;
      return ActivitySourceInspection(
        eventId: eventId,
        todoId: event.entityId,
        status: ActivitySourceStatus.available,
        event: event,
        currentTodoVersion: event.todoVersion,
        sourceMessageId: msgId,
        sourceSessionId: turn.read<String>('session_id'),
        chatPromptExcerpt: clipActivityRunes(turn.read<String>('content'), 240),
      );
    }
    return ActivitySourceInspection(
      eventId: eventId,
      todoId: event.entityId,
      status: ActivitySourceStatus.chatUnavailable,
      event: event,
      currentTodoVersion: event.todoVersion,
      sourceMessageId: msgId,
    );
  }

  return ActivitySourceInspection(
    eventId: eventId,
    todoId: event.entityId,
    status: ActivitySourceStatus.noTranscript,
    event: event,
    currentTodoVersion: event.todoVersion,
  );
});

String parseEntityIdFromActivityEventId(String eventId) {
  final first = eventId.indexOf(':');
  final last = eventId.lastIndexOf(':');
  if (first <= 0 || last <= first + 1) return '';
  return eventId.substring(first + 1, last);
}

String clipActivityRunes(String text, int maxRunes) {
  final cleaned = text.trim();
  final runes = cleaned.runes;
  return runes.length <= maxRunes
      ? cleaned
      : String.fromCharCodes(runes.take(maxRunes));
}
