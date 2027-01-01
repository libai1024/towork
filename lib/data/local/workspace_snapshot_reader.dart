import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/workspace/workspace_commands.dart';
import 'app_database.dart';

class WorkspaceSnapshotReader {
  WorkspaceSnapshotReader(this.db);
  final AppDatabase db;

  // A single SELECT gives one consistent SQLite snapshot without acquiring a
  // write lock, so existing records remain readable on read-only storage.
  Selectable<QueryRow> _snapshotQuery({int? cutoff}) => db.customSelect(
    "SELECT 'todo' AS kind, id, version, payload, created_at, updated_at, deleted_at FROM work_todos "
    "${cutoff == null ? '' : 'WHERE id IN (SELECT id FROM todo_history WHERE closed_at IS NULL OR closed_at >= ?) '}"
    "UNION ALL SELECT 'category' AS kind, id, version, payload, created_at, updated_at, deleted_at FROM work_categories "
    "UNION ALL SELECT 'series' AS kind, id, version, payload, created_at, updated_at, deleted_at FROM work_todo_series "
    "UNION ALL SELECT 'dataTable' AS kind, id, version, payload, created_at, updated_at, deleted_at FROM work_data_tables "
    "UNION ALL SELECT 'dataRow' AS kind, id, version, payload, created_at, updated_at, deleted_at FROM work_data_rows "
    "UNION ALL SELECT 'tableType' AS kind, id, version, payload, created_at, updated_at, deleted_at FROM work_table_types",
    variables: [if (cutoff != null) Variable.withInt(cutoff)],
    readsFrom: {
      db.workTodos,
      db.workCategories,
      db.workTodoSeries,
      db.workDataTables,
      db.workDataRows,
      db.workTableTypes,
    },
  );

  static WorkspaceSnapshot decode(List<QueryRow> rows) => WorkspaceSnapshot([
    for (final row in rows)
      WorkspaceEntity(
        kind: WorkspaceEntityKind.values.byName(row.read<String>('kind')),
        id: row.read<String>('id'),
        version: row.read<int>('version'),
        data: (jsonDecode(row.read<String>('payload')) as Map)
            .cast<String, Object?>(),
        createdAt: DateTime.fromMicrosecondsSinceEpoch(
          row.read<int>('created_at'),
          isUtc: true,
        ),
        updatedAt: DateTime.fromMicrosecondsSinceEpoch(
          row.read<int>('updated_at'),
          isUtc: true,
        ),
        deletedAt: row.readNullable<int>('deleted_at') == null
            ? null
            : DateTime.fromMicrosecondsSinceEpoch(
                row.read<int>('deleted_at'),
                isUtc: true,
              ),
      ),
  ]);

  Selectable<QueryRow> todosById(Iterable<String> ids) => db.customSelect(
    "SELECT 'todo' AS kind,id,version,payload,created_at,updated_at,deleted_at FROM work_todos WHERE id IN (${ids.map((_) => '?').join(',')})",
    variables: ids.map(Variable.withString).toList(),
    readsFrom: {db.workTodos},
  );

  Future<WorkspaceSnapshot> active(int cutoff) async =>
      _recover(decode(await _snapshotQuery(cutoff: cutoff).get()));

  Future<WorkspaceSnapshot> read() async =>
      decode(await _snapshotQuery().get());

  Future<WorkspaceSnapshot> load() async => _recover(await read());

  /// Table and type entities only. Bounded read paths that page rows directly
  /// in SQL use this instead of materializing every row in Dart.
  Future<WorkspaceSnapshot> loadTables() async => decode(
    await db
        .customSelect(
          "SELECT 'dataTable' AS kind, id, version, payload, created_at, updated_at, deleted_at FROM work_data_tables "
          "UNION ALL SELECT 'tableType' AS kind, id, version, payload, created_at, updated_at, deleted_at FROM work_table_types",
          readsFrom: {db.workDataTables, db.workTableTypes},
        )
        .get(),
  );

  Stream<WorkspaceSnapshot> watch({int? cutoff}) =>
      _snapshotQuery(
        cutoff: cutoff,
      ).watch().map(decode).asyncMap(_recover).handleError((Object error) {
        if (error is WorkspaceFailure) throw error;
        throw const WorkspaceFailure(WorkspaceFailureCode.storageUnavailable);
      });

  // Keep derived dates out of mutation preimages, receipts and undo checks.
  // A gap in the version chain makes the original cancellation unknowable.
  Future<WorkspaceSnapshot> _recover(WorkspaceSnapshot raw) async {
    final pending = {
      for (final todo in raw.todos)
        if (todo.data['status'] == 'cancelled' &&
            todo.data['cancelled_at'] == null)
          todo.id: todo.version,
    };
    if (pending.isEmpty) return raw;
    final rows = await db
        .customSelect(
          r'''
      SELECT committed_at, undo_of, json_extract(c.value, '$.after.id') AS id,
             json_extract(c.value, '$.after.version') AS version,
             json_extract(c.value, '$.before.version') AS prior,
             json_extract(c.value, '$.before.data.status') AS status
      FROM workspace_operations AS o,
           json_each(CASE WHEN json_valid(o.changes) THEN o.changes END) AS c
      WHERE c.type = 'object' AND typeof(c.key) = 'integer'
        AND json_extract(c.value, '$.after.kind') = 'todo'
        AND json_type(c.value, '$.after.version') = 'integer'
        AND json_type(c.value, '$.after.id') = 'text'
        AND (json_extract(c.value, '$.before') IS NULL OR (
          json_extract(c.value, '$.before.kind') = 'todo'
          AND json_extract(c.value, '$.before.id') = json_extract(c.value, '$.after.id')
          AND json_type(c.value, '$.before.version') = 'integer'
          AND json_extract(c.value, '$.before.data.status') IN ('pending','inProgress','done','cancelled')
        ))
        AND json_extract(c.value, '$.after.data.status') = 'cancelled'
        AND json_extract(c.value, '$.after.id') IN (SELECT value FROM json_each(?))
      ORDER BY version DESC
    ''',
          variables: [Variable.withString(jsonEncode(pending.keys.toList()))],
        )
        .get();
    final events = <String, String>{};
    for (final row in rows) {
      final id = row.read<String>('id');
      final version = row.data['version'];
      if (version is! int || pending[id] != version) continue;
      pending.remove(id);
      final prior = row.data['prior'];
      if (version == 1 ? prior != null : prior != version - 1) continue;
      if (row.readNullable<String>('status') == 'cancelled') {
        pending[id] = version - 1;
      } else if (row.readNullable<String>('undo_of') == null) {
        final committedAt = row.data['committed_at'];
        if (committedAt is! int || committedAt.abs() > 8640000000000000000) {
          continue;
        }
        events[id] = DateTime.fromMicrosecondsSinceEpoch(
          committedAt,
          isUtc: true,
        ).toIso8601String();
      }
    }
    if (events.isEmpty) return raw;
    return WorkspaceSnapshot([
      for (final e in raw.entities.values)
        if (e.kind == WorkspaceEntityKind.todo && events.containsKey(e.id))
          WorkspaceEntity.fromJson({
            ...e.toJson(),
            'data': {...e.data, 'cancelled_at': events[e.id]},
          })
        else
          e,
    ]);
  }
}
