import 'dart:convert';

import 'package:drift/drift.dart' show QueryRow, Variable;

import '../../domain/capture/capture_models.dart';
import '../../domain/models/todo.dart';
import '../../domain/workspace/workspace_commands.dart';
import '../../domain/workspace/workspace_validation.dart';
import 'app_database.dart';
import 'workspace_model_codec.dart';

/// Read-side projection queries for `capture_log` and `capture_todo_links`.
class CaptureTraceReader {
  const CaptureTraceReader(this.db);

  final AppDatabase db;

  Future<QueryRow?> selectLogRow(String captureId) => db
      .customSelect(
        'SELECT * FROM capture_log WHERE capture_id = ?',
        variables: [Variable(captureId)],
      )
      .getSingleOrNull();

  Future<WorkspaceReceipt?> readReceipt(String operationId) async {
    final row = await db
        .customSelect(
          'SELECT receipt FROM workspace_operations WHERE operation_id = ?',
          variables: [Variable(operationId)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    final json = (jsonDecode(row.read<String>('receipt')) as Map)
        .cast<String, Object?>();
    return WorkspaceReceipt.fromJson(json);
  }

  Future<List<Todo>> loadPrimaryTodos(
    String captureId,
    WorkspaceReceipt receipt,
  ) async {
    final linkRows = await db
        .customSelect(
          'SELECT todo_id FROM capture_todo_links '
          'WHERE capture_id = ? AND is_primary = 1 ORDER BY item_index ASC',
          variables: [Variable(captureId)],
        )
        .get();
    final primaryIds = linkRows.map((r) => r.read<String>('todo_id')).toSet();
    final affectedById = {
      for (final e in receipt.affected)
        if (e.kind == WorkspaceEntityKind.todo) e.id: workspaceTodo(e),
    };
    return [
      for (final row in linkRows) ?affectedById[row.read<String>('todo_id')],
      if (primaryIds.isEmpty)
        for (final e in receipt.affected)
          if (e.kind == WorkspaceEntityKind.todo) workspaceTodo(e),
    ];
  }

  Future<CaptureTrace?> traceByCaptureId(String captureId) async {
    final row = await selectLogRow(captureId);
    return row == null ? null : decodeTrace(row);
  }

  Future<CaptureTrace?> traceForTodo(String todoId) async {
    validateWorkspaceId(todoId);
    final direct = await db
        .customSelect(
          'SELECT l.*, k.parse_state AS item_parse_state '
          'FROM capture_todo_links k '
          'JOIN capture_log l ON l.capture_id = k.capture_id '
          'WHERE k.todo_id = ? AND k.deleted_at IS NULL AND l.deleted_at IS NULL',
          variables: [Variable(todoId)],
        )
        .getSingleOrNull();
    if (direct != null) return decodeTrace(direct);

    final bySeries = await db
        .customSelect(
          'SELECT l.*, l.parse_state AS item_parse_state '
          'FROM work_todos t '
          'JOIN capture_log l ON l.series_id = t.series_id '
          'WHERE t.id = ? AND t.deleted_at IS NULL '
          '  AND t.series_id IS NOT NULL AND l.deleted_at IS NULL',
          variables: [Variable(todoId)],
        )
        .getSingleOrNull();
    return bySeries == null ? null : decodeTrace(bySeries);
  }

  CaptureTrace decodeTrace(QueryRow row) {
    DateTime? ts(String key) {
      final v = row.readNullable<int>(key);
      return v == null
          ? null
          : DateTime.fromMicrosecondsSinceEpoch(v, isUtc: true).toLocal();
    }

    final itemStateRaw = row.data.containsKey('item_parse_state')
        ? row.readNullable<String>('item_parse_state')
        : null;
    return CaptureTrace(
      captureId: row.read<String>('capture_id'),
      operationId: row.read<String>('operation_id'),
      source: CaptureSource.fromWire(row.read<String>('entry_source')),
      parseStatus: CaptureParseStatus.fromWire(row.read<String>('parse_state')),
      todoParseStatus: itemStateRaw == null
          ? null
          : CaptureParseStatus.fromWire(itemStateRaw),
      commitState: CaptureCommitState.fromWire(
        row.read<String>('commit_state'),
      ),
      itemCount: row.read<int>('item_count'),
      createdAt: DateTime.fromMicrosecondsSinceEpoch(
        row.read<int>('created_at'),
        isUtc: true,
      ).toLocal(),
      rawText: row.readNullable<String>('raw_text'),
      rawClearedAt: ts('raw_cleared_at'),
      committedAt: ts('committed_at'),
      undoneAt: ts('undone_at'),
      deletedAt: ts('deleted_at'),
      latencyMs: row.readNullable<int>('latency_ms'),
    );
  }
}
