import 'package:drift/drift.dart';

import '../../domain/workspace/workspace_commands.dart';
import 'app_database.dart';
import 'workspace_snapshot_reader.dart';

const recentTodoDays = 90;
const todoHistoryPageSize = 50;

/// Parse the canonical UTC timestamp without round-tripping a Julian-day
/// double. The fractional part participates in the cursor down to 1 µs.
String _timestamp(String source, String field) {
  final value = "json_extract($source.payload,'\$.$field')";
  return "CAST(strftime('%s',substr($value,1,19)) AS INTEGER)*1000000 + "
      "CAST(substr(rtrim(substr($value,21),'Z')||'000000',1,6) AS INTEGER)";
}

String _project(String source) {
  final done = _timestamp(source, 'completed_at');
  final cancelled = _timestamp(source, 'cancelled_at');
  return """SELECT $source.id,$source.version,$source.status,$source.due_at,
    $done,$cancelled,$source.deleted_at,
    CASE WHEN $source.deleted_at IS NOT NULL THEN $source.deleted_at
         WHEN $source.status='done' THEN COALESCE($done,$source.updated_at)
         WHEN $source.status='cancelled' THEN COALESCE($cancelled,$source.updated_at)
    END""";
}

Future<void> installTodoHistory(AppDatabase db) async {
  await db.customStatement(
    '''CREATE TABLE todo_history (
    id TEXT PRIMARY KEY NOT NULL, version INTEGER NOT NULL, status TEXT NOT NULL,
    due_at INTEGER, completed_at INTEGER, cancelled_at INTEGER, deleted_at INTEGER, closed_at INTEGER)''',
  );
  await db.customStatement(
    'CREATE INDEX todo_history_time ON todo_history(closed_at DESC,id DESC)',
  );
  await db.customStatement(
    'CREATE INDEX todo_history_due ON todo_history(status,due_at,id)',
  );
  await db.customStatement(
    'CREATE TABLE todo_history_meta (id INTEGER PRIMARY KEY CHECK(id=1), revision INTEGER NOT NULL)',
  );
  await db.customStatement('INSERT INTO todo_history_meta VALUES(1,0)');
  for (final op in ['insert', 'update']) {
    await db.customStatement(
      """CREATE TRIGGER todo_history_$op AFTER $op ON work_todos BEGIN
      INSERT INTO todo_history ${_project('NEW')}
      ON CONFLICT(id) DO UPDATE SET version=excluded.version,status=excluded.status,
        due_at=excluded.due_at,completed_at=excluded.completed_at,cancelled_at=excluded.cancelled_at,
        deleted_at=excluded.deleted_at,closed_at=excluded.closed_at
        WHERE excluded.version>=todo_history.version;
      UPDATE todo_history_meta SET revision=revision+1;
    END""",
    );
  }
  await db.customStatement(
    '''CREATE TRIGGER todo_history_delete AFTER DELETE ON work_todos BEGIN
      DELETE FROM todo_history WHERE id=OLD.id;
      UPDATE todo_history_meta SET revision=revision+1;
    END''',
  );
  // Already in the migration transaction. Reopening retries the entire copy.
  await db.customStatement(
    "INSERT INTO todo_history ${_project('t')} FROM work_todos t",
  );
}

typedef TodoHistoryCursor = ({int at, String id, int revision});
typedef TodoHistoryPage = ({
  List<WorkspaceEntity> items,
  TodoHistoryCursor? next,
});

class HistoryChanged implements Exception {
  const HistoryChanged();
}

class TodoHistory {
  const TodoHistory(this.db);
  final AppDatabase db;
  static const selection = """SELECT 'todo' AS kind,t.id,t.version,t.payload,t.created_at,t.updated_at,t.deleted_at,h.closed_at
    FROM todo_history h INDEXED BY todo_history_time JOIN work_todos t ON t.id=h.id AND t.version=h.version
    WHERE h.deleted_at IS NULL AND h.closed_at>=? AND h.closed_at<?""";

  Future<void> rebuild({void Function()? afterClear}) =>
      db.transaction(() async {
        await db.customStatement('DELETE FROM todo_history');
        afterClear?.call();
        await db.customStatement(
          "INSERT INTO todo_history ${_project('t')} FROM work_todos t",
        );
        await db.customStatement(
          'UPDATE todo_history_meta SET revision=revision+1',
        );
        db.markTablesUpdated([db.workTodos]);
      });

  Future<TodoHistoryPage> page({
    DateTime? start,
    DateTime? end,
    TodoHistoryCursor? after,
    int limit = todoHistoryPageSize,
  }) => db.transaction(() async {
    if (limit < 1 || limit > 200) throw RangeError.range(limit, 1, 200);
    final revision =
        (await db
                .customSelect(
                  'SELECT revision FROM todo_history_meta WHERE id=1',
                )
                .getSingle())
            .read<int>('revision');
    if (after != null && after.revision != revision) {
      throw const HistoryChanged();
    }
    final rows = await db
        .customSelect(
          '$selection ${after == null ? '' : 'AND (h.closed_at,h.id)<(?,?)'} ORDER BY h.closed_at DESC,h.id DESC LIMIT ?',
          variables: [
            Variable.withInt(
              start?.microsecondsSinceEpoch ?? -8640000000000000000,
            ),
            Variable.withInt(
              end?.microsecondsSinceEpoch ?? 8640000000000000000,
            ),
            if (after != null) ...[
              Variable.withInt(after.at),
              Variable.withString(after.id),
            ],
            Variable.withInt(limit + 1),
          ],
        )
        .get();
    final data = rows.take(limit).toList();
    final items = WorkspaceSnapshotReader.decode(data).todos
        .toList(growable: false);
    return (
      items: items,
      next: rows.length <= limit
          ? null
          : (
              at: data.last.read<int>('closed_at'),
              id: items.last.id,
              revision: revision,
            ),
    );
  });
}
