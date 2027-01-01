import 'package:drift/drift.dart';

import '../../domain/chat/recall.dart';
import 'app_database.dart';
import 'activity_schema.dart';
import 'local_text_search.dart';
import 'report_store.dart';

class SqliteRecallReader implements RecallReader {
  const SqliteRecallReader(this.db);
  final AppDatabase db;

  @override
  Future<List<RecallEvidence>> search(RecallQuery query) async {
    switch (query.intent) {
      case RecallIntent.period:
        final month = query.from!.toIso8601String().substring(0, 7);
        final current = await SqliteReportStore(db).current('monthly:$month');
        if (current == null ||
            current.isDraft ||
            current.categoryScope != null) {
          return [];
        }
        return [
          RecallEvidence(
            kind: RecallKind.period,
            id: current.id,
            version: '${current.revision}/${current.metricsHash}',
            date: query.from,
            completed: current.metrics.completed,
            total: current.metrics.completion.denominator,
          ),
        ];
      case RecallIntent.memory:
        final results = await LocalTextSearch(db).search(
          query.query,
          kinds: {'memory'},
          limit: query.limit,
          forPrompt: true,
        );
        return [
          for (final hit in results.hits)
            RecallEvidence(
              kind: RecallKind.memory,
              id: hit.id,
              version: hit.version.toString(),
              label: hit.excerpt,
            ),
        ];
      case RecallIntent.completion:
        return _completions(query);
      default:
        return [];
    }
  }

  /// Dates must be backed by the actual completion, never by an edit stamp.
  Future<List<RecallEvidence>> _completions(RecallQuery query) async {
    final events = ActivityEventProjector(db);
    if (await events.hasPendingBackfill()) await events.syncAll();
    final rows = await db
        .customSelect(
          """SELECT t.id,t.version,e.event_id,e.occurred_at completed_at,e.title
      FROM activity_events e JOIN work_todos t ON t.id=e.entity_id
        JOIN todo_history h ON t.id=h.id AND h.version=t.version
      WHERE e.event_kind='completed' AND e.is_undone=0 AND t.deleted_at IS NULL
      AND h.status='done' AND h.completed_at=e.occurred_at
      AND e.occurred_at>=? AND e.occurred_at<? AND instr(lower(e.title), lower(?))>0
      ORDER BY e.occurred_at DESC,e.event_id DESC LIMIT ?""",
          variables: [
            Variable.withInt(
              query.from?.microsecondsSinceEpoch ?? -8640000000000000000,
            ),
            Variable.withInt(
              query.before?.microsecondsSinceEpoch ?? 8640000000000000,
            ),
            Variable.withString(query.query),
            Variable.withInt(query.limit),
          ],
        )
        .get();
    return [
      for (final row in rows)
        RecallEvidence(
          kind: RecallKind.completion,
          id: row.read<String>('id'),
          version:
              "${row.read<String>('event_id')}/${row.read<int>('version')}",
          date: DateTime.fromMicrosecondsSinceEpoch(
            row.read<int>('completed_at'),
          ),
          label: String.fromCharCodes(
            row.read<String>('title').runes.take(120),
          ),
        ),
    ];
  }
}
