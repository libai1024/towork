import 'package:drift/drift.dart';

import 'app_database.dart';

/// Keep invalidations in ordinary SQLite. Authoritative writes do not depend
/// on the optional FTS module or on a background process staying alive.
Future<void> installLocalSearch(AppDatabase db) async {
  await db.customStatement('''CREATE TABLE search_refs (
    seq INTEGER PRIMARY KEY, kind TEXT NOT NULL, ref TEXT NOT NULL,
    dirty INTEGER NOT NULL DEFAULT 1, UNIQUE(kind,ref))''');
  await db.customStatement(
    'CREATE INDEX search_pending ON search_refs(dirty,seq)',
  );
  for (final (table, kind) in [
    ('work_todos', 'todo'),
    ('local_memories', 'memory'),
  ]) {
    await db.customStatement(
      "INSERT INTO search_refs(kind,ref) SELECT '$kind',id FROM $table",
    );
    for (final (op, row) in [
      ('insert', 'NEW'),
      ('update', 'NEW'),
      ('delete', 'OLD'),
    ]) {
      await db.customStatement(
        """CREATE TRIGGER search_${kind}_$op AFTER $op ON $table BEGIN
        INSERT INTO search_refs(kind,ref) VALUES('$kind',$row.id)
        ON CONFLICT(kind,ref) DO UPDATE SET dirty=1;
        END""",
      );
    }
  }
}

/// A candidate is not indexed until its approval commits. Invalidating both
/// sides of the transition also covers rows restored by the archive reader.
Future<void> installReviewInvalidation(AppDatabase db) async {
  for (final (op, row) in [
    ('insert', 'NEW'),
    ('update', 'NEW'),
    ('delete', 'OLD'),
  ]) {
    await db.customStatement(
      """CREATE TRIGGER search_review_$op AFTER $op ON memory_reviews BEGIN
      UPDATE search_refs SET dirty=1 WHERE kind='memory' AND ref=$row.memory_id;
    END""",
    );
  }
}

typedef LocalHit = ({
  String kind,
  String id,
  String excerpt,
  int version,
  int updatedAt,
});
typedef LocalSearchResult = ({List<LocalHit> hits, bool fullText});

class LocalTextSearch {
  const LocalTextSearch(
    this.db, {
    this.enabled = true,
    this.now = DateTime.now,
  });
  final AppDatabase db;
  final bool enabled;
  final DateTime Function() now;

  static final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);
  static String tokens(String raw) {
    final result = <String>[];
    for (final word in _word.allMatches(raw.toLowerCase())) {
      final codes = word.group(0)!.runes.toList();
      for (int i = 1; i < codes.length; i++) {
        result.add(String.fromCharCodes(codes, i - 1, i + 1));
      }
    }
    return result.join(' ');
  }

  static const _todoBody = """json_extract(t.payload,'\$.title')||char(10)||
    coalesce(json_extract(t.payload,'\$.note'),'')||char(10)||
    coalesce((SELECT group_concat(json_extract(value,'\$.title'),char(10)) FROM json_each(t.payload,'\$.steps')),'')||char(10)||
    coalesce((SELECT group_concat('#'||value,char(10)) FROM json_each(t.payload,'\$.tags')),'')""";
  static const _memoryVisible =
      '''m.deleted_at IS NULL AND m.superseded_by IS NULL AND m.id IS NOT NULL
    AND EXISTS(SELECT 1 FROM memory_reviews a WHERE a.memory_id=m.id AND a.status='confirmed'
      AND (a.source_todo_id IS NULL OR EXISTS(SELECT 1 FROM work_todos mt WHERE mt.id=a.source_todo_id AND mt.deleted_at IS NULL))
      AND (a.source_capture_id IS NULL OR EXISTS(SELECT 1 FROM capture_log v WHERE v.capture_id=a.source_capture_id
          AND v.deleted_at IS NULL AND v.raw_text IS NOT NULL AND v.commit_state='committed')))
    AND (m.source_session_id IS NULL OR EXISTS (SELECT 1 FROM chat_conversations c WHERE c.id=m.source_session_id AND c.deleted_at IS NULL))
    AND (m.source_message_id IS NULL OR EXISTS (SELECT 1 FROM chat_turns p JOIN chat_conversations c ON c.id=p.session_id WHERE p.input_id=m.source_message_id AND c.deleted_at IS NULL))
    AND (m.source_record_id IS NULL OR EXISTS (SELECT 1 FROM work_data_rows w WHERE w.id=m.source_record_id AND w.deleted_at IS NULL))''';
  static const _join = """LEFT JOIN work_todos t ON r.kind='todo' AND r.ref=t.id AND t.deleted_at IS NULL
    LEFT JOIN local_memories m ON r.kind='memory' AND r.ref=m.id""";
  static const _body =
      "CASE WHEN t.id IS NOT NULL THEN $_todoBody WHEN $_memoryVisible THEN m.content END";

  Future<bool> probe() async {
    if (!enabled) return false;
    try {
      return await db.transaction(() async {
        await db.customStatement(
          'CREATE VIRTUAL TABLE temp.towork_fts_probe USING fts5(body,tokenize="unicode61")',
        );
        await db.customStatement(
          "INSERT INTO temp.towork_fts_probe VALUES('房租')",
        );
        final ok =
            (await db
                    .customSelect(
                      "SELECT rowid FROM temp.towork_fts_probe WHERE body MATCH '房租'",
                    )
                    .get())
                .length ==
            1;
        await db.customStatement('DROP TABLE temp.towork_fts_probe');
        return ok;
      });
    } on Object {
      return false;
    }
  }

  Future<void> _ensure() async {
    if ((await db
            .customSelect(
              "SELECT 1 FROM sqlite_master WHERE name='search_index'",
            )
            .get())
        .isNotEmpty) {
      return;
    }
    await db.transaction(() async {
      await db.customStatement(
        "CREATE VIRTUAL TABLE IF NOT EXISTS search_index USING fts5(tokens,tokenize='unicode61')",
      );
      await db.customStatement('UPDATE search_refs SET dirty=1');
    });
  }

  /// Small atomic batches allow another connection to edit or clear rows
  /// between batches. Cancelling never marks an incomplete batch clean.
  Future<int> _batch() => db.transaction(() async {
    await db.customStatement('UPDATE search_refs SET dirty=dirty WHERE 0');
    final rows = await db.customSelect(
      """SELECT r.seq,$_body AS body FROM search_refs r
      $_join WHERE r.dirty=1 ORDER BY r.seq LIMIT 200""",
    ).get();
    if (rows.isEmpty) return 0;
    final ids = rows.map((r) => r.read<int>('seq')).join(',');
    await db.customStatement('DELETE FROM search_index WHERE rowid IN ($ids)');
    final args = <Object?>[];
    for (final r in rows) {
      final text = r.readNullable<String>('body');
      if (text != null) args.addAll([r.read<int>('seq'), tokens(text)]);
    }
    if (args.isNotEmpty) {
      final values = List.filled(args.length ~/ 2, '(?,?)').join(',');
      await db.customStatement(
        'INSERT INTO search_index(rowid,tokens) VALUES $values',
        args,
      );
    }
    await db.customStatement(
      'UPDATE search_refs SET dirty=0 WHERE seq IN ($ids)',
    );
    return rows.length;
  });

  Future<void> sync({int batches = 2}) async {
    if (!enabled) return;
    await _ensure();
    for (var i = 0; i < batches; i++) {
      if ((await db
              .customSelect('SELECT 1 FROM search_refs WHERE dirty=1 LIMIT 1')
              .get())
          .isEmpty) {
        return;
      }
      if (await _batch() < 200) break;
    }
  }

  Future<void> rebuild({void Function()? beforeCommit}) async {
    if (!enabled) return;
    await _ensure();
    await db.transaction(() async {
      await db.customStatement('UPDATE search_refs SET dirty=1');
      await db.customStatement('DELETE FROM search_index');
      beforeCommit?.call();
    });
    await sync(batches: 5000);
  }

  /// Only use the index as a candidate generator. Read current visibility,
  /// text and version from source in the same SQLite snapshot as the match.
  Future<LocalSearchResult> search(
    String query, {
    Set<String> kinds = const {'todo', 'memory'},
    List<String>? terms,
    int limit = 20,
    int offset = 0,
    bool forPrompt = false,
  }) async {
    final words = (terms ?? [query.trim()])
        .where((w) => w.isNotEmpty)
        .take(24)
        .toList();
    final scopes = kinds.intersection({'todo', 'memory'});
    if (words.isEmpty || scopes.isEmpty || limit < 1 || offset < 0) {
      return (fullText: false, hits: <LocalHit>[]);
    }
    final phrases = words
        .map(
          (e) =>
              tokens(e)
                  .split(' ')
                  .where((s) => s.isNotEmpty)
                  .take(24)
                  .map((s) => '"$s"')
                  .join(' AND '),
        )
        .toList();
    if (enabled && phrases.every((s) => s.isNotEmpty)) {
      try {
        await sync();
        return await db.transaction(() async {
          final dirty = await db
              .customSelect('SELECT 1 FROM search_refs WHERE dirty=1 LIMIT 1')
              .get();
          return _query(
            words,
            scopes,
            limit,
            offset,
            forPrompt,
            dirty.isEmpty ? phrases.map((s) => '($s)').join(' OR ') : null,
          );
        });
      } on Object {
        // The same literal query remains available on builds without FTS.
      }
    }
    return _query(words, scopes, limit, offset, forPrompt, null);
  }

  Future<LocalSearchResult> _query(
    List<String> words,
    Set<String> kinds,
    int limit,
    int offset,
    bool forPrompt,
    String? match,
  ) async {
    final instant = now().toUtc().microsecondsSinceEpoch;
    final literals = words
        .map(
          (e) => Variable.withString(
            '%${e.replaceAll("!", "!!").replaceAll("%", "!%").replaceAll("_", "!_")}%',
          ),
        )
        .toList();
    const like = "body LIKE ? ESCAPE '!'";
    final score = words
        .map((_) => "(CASE WHEN $like THEN 1 ELSE 0 END)")
        .join('+');
    final rank = match == null ? '0.0' : '-bm25(search_index)';
    final source = match == null
        ? 'search_refs r'
        : 'search_index JOIN search_refs r ON search_index.rowid=r.seq';
    final sql =
        """WITH candidates AS MATERIALIZED (
        SELECT r.kind,r.ref,$_body AS body,COALESCE(t.version,m.version) v,
        COALESCE(t.updated_at,m.updated_at) changed,$rank relevance
        FROM $source $_join
        WHERE ${match == null ? '' : 'search_index MATCH ? AND '}
        r.kind IN (${kinds.map((_) => '?').join(',')})
        AND (t.id IS NOT NULL OR ($_memoryVisible AND (m.expires_at IS NULL OR m.expires_at>?)
        ${forPrompt ? ' AND NOT EXISTS (SELECT 1 FROM local_memory_state WHERE paused=1)' : ''}))
      ), hits AS (SELECT *, $score literal FROM candidates)
      SELECT * FROM hits WHERE literal>0
      ORDER BY literal DESC,(relevance + 0.1/(1+max(0,?-changed)/86400000000.0)
          + CASE kind WHEN 'todo' THEN 0.01 ELSE 0 END) DESC,changed DESC,kind,ref LIMIT ? OFFSET ?""";
    final rows = await db
        .customSelect(
          sql,
          variables: [
            if (match != null) Variable.withString(match),
            for (final k in kinds) Variable.withString(k),
            Variable.withInt(instant),
            ...literals,
            Variable.withInt(instant),
            Variable.withInt(limit.clamp(1, forPrompt ? 5 : 50)),
            Variable.withInt(offset),
          ],
        )
        .get();
    return (
      fullText: match != null,
      hits: [
        for (final row in rows)
          (
            kind: row.read<String>('kind'),
            id: row.read<String>('ref'),
            excerpt: String.fromCharCodes(
              row.read<String>('body').runes.take(120),
            ),
            version: row.read<int>('v'),
            updatedAt: row.read<int>('changed'),
          ),
      ],
    );
  }
}
