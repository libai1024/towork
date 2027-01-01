import 'dart:convert';

import '../../domain/chat/local_chat.dart';
import 'app_database.dart';

/// Result cards share the durable receipts used by undo and replay.
Future<LocalChatSnapshot> withChatResults(
  AppDatabase db,
  LocalChatSnapshot snapshot,
) async {
  final receiptIds = {
    for (final turn in snapshot.turns)
      if (turn.undoneAt == null) ...turn.run.receipts,
  }.toList();
  if (receiptIds.isEmpty) return snapshot;
  final changesByReceipt = <String, List<Map<Object?, Object?>>>{};
  // A long-lived workspace can exceed the SQLite bind limit in a single IN.
  // Load only change data and combine it in each run's original receipt order.
  const batchSize = 500;
  final table = db.workspaceOperations;
  for (var i = 0; i < receiptIds.length; i += batchSize) {
    final chunk = receiptIds.skip(i).take(batchSize);
    final query = db.selectOnly(table)
      ..addColumns([table.operationId, table.changes])
      ..where(table.operationId.isIn(chunk));
    for (final row in await query.get()) {
      try {
        final changes = jsonDecode(row.read(table.changes)!) as List;
        changesByReceipt[row.read(table.operationId)!] = changes
            .cast<Map<Object?, Object?>>()
            .toList();
      } catch (_) {
        // Historical corrupt receipts must not prevent conversations loading.
      }
    }
  }
  return LocalChatSnapshot(snapshot.conversations, [
    for (final turn in snapshot.turns)
      turn.run.receipts.isEmpty ? turn : _withResults(turn, changesByReceipt),
  ], deletedInputIds: snapshot.deletedInputIds);
}

LocalChatTurn _withResults(
  LocalChatTurn turn,
  Map<String, List<Map<Object?, Object?>>> changesByReceipt,
) {
  final tables = <(String, String?), ChatTableChange>{};
  final firstBefore = <String, Map<Object?, Object?>?>{};
  final lastAfter = <String, Map<Object?, Object?>?>{};
  if (turn.undoneAt == null) {
    for (final receipt in turn.run.receipts) {
      for (final change in changesByReceipt[receipt] ?? const []) {
        final before = change['before'];
        final after = change['after'];
        final entity = after ?? before;
        if (entity is! Map || entity['id'] is! String) continue;
        if (before != null && before is! Map ||
            after != null && after is! Map) {
          continue;
        }
        final id = entity['id'] as String;
        final kind = entity['kind'];
        if (kind == 'dataRow' || kind == 'dataTable') {
          final data = entity['data'];
          final parent = kind == 'dataTable'
              ? id
              : data is Map
              ? data['table_id']
              : null;
          if (parent is! String || parent.isEmpty || id.isEmpty) continue;
          final row = kind == 'dataRow' ? id : null;
          final key = (parent, row);
          tables[key] = (
            tableId: parent,
            rowId: row,
            created: tables[key]?.created ?? (before == null),
            deleted: after == null || (after as Map)['deleted_at'] != null,
          );
          continue;
        }
        if (kind != 'todo') continue;
        firstBefore.putIfAbsent(id, () => before as Map?);
        lastAfter[id] = after as Map?;
      }
    }
  }
  final created = <String>[];
  final completed = <String>[];
  for (final entry in lastAfter.entries) {
    final after = entry.value;
    if (after == null || after['deleted_at'] != null) continue;
    final before = firstBefore[entry.key];
    final oldData = before?['data'];
    final newData = after['data'];
    // The recurrence window stores future slots in the same receipt. Only
    // the anchor is a new user-facing task, including after a series split.
    final generated =
        newData is Map &&
        newData['series_id'] != null &&
        newData['occurrence_index'] is int &&
        (newData['occurrence_index'] as int) > 0;
    if (before == null && !generated) created.add(entry.key);
    if (newData is Map &&
        newData['status'] == 'done' &&
        !(oldData is Map && oldData['status'] == 'done')) {
      completed.add(entry.key);
    }
  }
  return LocalChatTurn(
    inputId: turn.inputId,
    sessionId: turn.sessionId,
    content: turn.content,
    position: turn.position,
    historyStart: turn.historyStart,
    createdAt: turn.createdAt,
    agentEnabled: turn.agentEnabled,
    run: turn.run,
    undoneAt: turn.undoneAt,
    createdTodoIds: List.unmodifiable(created),
    completedTodoIds: List.unmodifiable(completed),
    tableChanges: List.unmodifiable(tables.values),
  );
}
