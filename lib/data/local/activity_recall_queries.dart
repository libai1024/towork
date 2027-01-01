import 'package:drift/drift.dart' show Variable;

import '../../domain/activity/activity_models.dart';
import 'activity_source_inspector.dart';
import 'app_database.dart';

/// D5 bounded read-only recall search against live non-deleted, non-undone
/// activity events.
Future<ActivityRecallResult> runActivityRecallSearch(
  AppDatabase db, {
  required ActivityRecallQuery query,
  required DateTime Function() clock,
  bool fullTextEnabled = true,
}) async {
  final trimmed = query.query.trim();
  final boundedQuery = trimmed.length <= ActivityRecallQuery.maxQueryChars
      ? trimmed
      : String.fromCharCodes(
          trimmed.runes.take(ActivityRecallQuery.maxQueryChars),
        );
  final hasTerms =
      boundedQuery.isNotEmpty ||
      (query.terms != null && query.terms!.isNotEmpty);
  final hasFilters =
      query.start != null ||
      query.end != null ||
      query.kinds != null ||
      query.categoryIds != null;
  if (!hasTerms && !hasFilters) {
    return ActivityRecallResult(hits: const [], fullText: false);
  }
  if ((query.kinds != null && query.kinds!.isEmpty) ||
      (query.categoryIds != null && query.categoryIds!.isEmpty)) {
    return ActivityRecallResult(hits: const [], fullText: false);
  }

  final excerpts = <String, String>{};
  var usedFullText = false;
  Set<String>? candidateIds;
  if (hasTerms) {
    final matched = await matchActivityTodoIds(
      db,
      query: boundedQuery,
      terms: query.terms,
      clock: clock,
      fullTextEnabled: fullTextEnabled,
      excerptsOut: excerpts,
    );
    usedFullText = matched.fullText;
    if (matched.todoIds.isEmpty) {
      return ActivityRecallResult(hits: const [], fullText: usedFullText);
    }
    candidateIds = matched.todoIds;
  }

  final hasCapture = await hasCaptureSchemaTables(db);
  final clauses = <String>['e.is_undone = 0'];
  final args = <Variable<Object>>[];
  if (query.start != null) {
    clauses.add('e.occurred_at >= ?');
    args.add(Variable.withInt(query.start!.toUtc().microsecondsSinceEpoch));
  }
  if (query.end != null) {
    clauses.add('e.occurred_at < ?');
    args.add(Variable.withInt(query.end!.toUtc().microsecondsSinceEpoch));
  }
  if (query.kinds != null) {
    clauses.add(
      'e.event_kind IN (${List.filled(query.kinds!.length, '?').join(', ')})',
    );
    for (final k in query.kinds!) {
      args.add(Variable.withString(k.wire));
    }
  }
  if (query.categoryIds != null) {
    clauses.add(
      't.category_id IN (${List.filled(query.categoryIds!.length, '?').join(', ')})',
    );
    for (final id in query.categoryIds!) {
      args.add(Variable.withString(id));
    }
  }
  if (candidateIds != null) {
    final list = candidateIds.toList();
    clauses.add('e.entity_id IN (${List.filled(list.length, '?').join(', ')})');
    for (final id in list) {
      args.add(Variable.withString(id));
    }
  }
  args.add(Variable.withInt(query.limit));

  final rows = await db
      .customSelect(
        '${activityEventSelectSql(hasCapture: hasCapture)} '
        'WHERE ${clauses.join(' AND ')} '
        'ORDER BY e.occurred_at DESC, e.event_id DESC LIMIT ?',
        variables: args,
      )
      .get();

  final hits = <ActivityRecallHit>[];
  for (final row in rows) {
    final ev = decodeActivityEventRow(row);
    hits.add(
      ActivityRecallHit(
        eventId: ev.eventId,
        operationId: ev.operationId,
        todoId: ev.entityId,
        todoVersion: ev.todoVersion,
        kind: ev.kind,
        occurredAtMicros: ev.occurredAtMicros,
        title: ev.displayTitle,
        excerpt:
            excerpts[ev.entityId] ?? clipActivityRunes(ev.displayTitle, 120),
        categoryId: ev.categoryId,
        captureId: ev.captureId,
        hasTranscript: ev.hasRawTranscript,
        sourceMessageId: ev.sourceMessageId,
      ),
    );
  }
  return ActivityRecallResult(hits: hits, fullText: usedFullText);
}

/// D5 bounded verify-by-ID re-check before rendering or opening citations.
Future<Map<String, ActivityVerifiedEvent>> verifyActivityEventsByIds(
  AppDatabase db, {
  required Iterable<String> eventIds,
  Map<String, int>? expectedTodoVersions,
}) => db.transaction(() async {
  final requested = eventIds
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet()
      .take(ActivityQueryStore.maxVerifyBatch)
      .toList();
  if (requested.isEmpty) return const {};

  final hasCapture = await hasCaptureSchemaTables(db);
  final placeholders = List.filled(requested.length, '?').join(', ');
  final rows = await db
      .customSelect(
        '${activityEventSelectSql(hasCapture: hasCapture)} '
        'WHERE e.event_id IN ($placeholders)',
        variables: [for (final id in requested) Variable.withString(id)],
      )
      .get();
  final byId = {
    for (final r in rows) r.read<String>('event_id'): decodeActivityEventRow(r),
  };

  final result = <String, ActivityVerifiedEvent>{};
  for (final id in requested) {
    final ev = byId[id];
    if (ev == null) {
      final todoId = parseEntityIdFromActivityEventId(id);
      var deleted = false;
      if (todoId.isNotEmpty) {
        final tRow = await db
            .customSelect(
              'SELECT deleted_at FROM work_todos WHERE id = ?',
              variables: [Variable.withString(todoId)],
            )
            .getSingleOrNull();
        deleted = tRow != null && tRow.readNullable<int>('deleted_at') != null;
      }
      result[id] = ActivityVerifiedEvent(
        eventId: id,
        status: deleted
            ? ActivityVerificationStatus.deleted
            : ActivityVerificationStatus.notFound,
      );
      continue;
    }
    if (ev.isUndone) {
      result[id] = ActivityVerifiedEvent(
        eventId: id,
        status: ActivityVerificationStatus.undone,
        todoVersion: ev.todoVersion,
      );
      continue;
    }
    final expected =
        expectedTodoVersions?[id] ?? expectedTodoVersions?[ev.entityId];
    if (expected != null && expected != ev.todoVersion) {
      result[id] = ActivityVerifiedEvent(
        eventId: id,
        status: ActivityVerificationStatus.versionMismatch,
        event: ev,
        todoVersion: ev.todoVersion,
        hasOpenableTranscript: ev.hasRawTranscript,
      );
      continue;
    }
    var openableChat = false;
    if (ev.sourceMessageId != null) {
      openableChat =
          (await db
                  .customSelect(
                    'SELECT 1 FROM chat_turns p '
                    'JOIN chat_conversations c ON c.id = p.session_id '
                    'WHERE p.input_id = ? AND p.undone_at IS NULL AND c.deleted_at IS NULL',
                    variables: [Variable.withString(ev.sourceMessageId!)],
                  )
                  .get())
              .isNotEmpty;
    }
    result[id] = ActivityVerifiedEvent(
      eventId: id,
      status: ActivityVerificationStatus.valid,
      event: ev,
      todoVersion: ev.todoVersion,
      hasOpenableTranscript: ev.hasRawTranscript,
      hasOpenableChat: openableChat,
    );
  }
  return Map.unmodifiable(result);
});
