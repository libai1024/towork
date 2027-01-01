import 'dart:convert';

import '../../domain/capture/capture_command_planner.dart';
import '../../domain/capture/capture_models.dart';
import '../../domain/workspace/workspace_commands.dart';
import 'package_manifest.dart';
import 'package_schema.dart';

/// A transcript may only reference the operation that created its tasks.
/// Draft commands and local measurement events never cross this boundary.
void validateCaptureBackup(Map<String, List<Map<String, Object?>>> tables) {
  final logs = tables['capture_log'];
  if (logs == null) return;
  Never bad() =>
      throw const BackupFormatException(BackupFormatException.invalidFormat);
  Never invalid() =>
      throw const BackupFormatException(BackupFormatException.invalidReference);
  final operations = {
    for (final row in tables['workspace_operations']!) row['operation_id']: row,
  };
  final todos = {for (final row in tables['work_todos']!) row['id']: row};
  final series = {
    for (final row in tables['work_todo_series']!) row['id']: row,
  };
  final captures = <String, Map<String, Object?>>{};
  final sources = <String, Set<String>>{};
  final linked = <String>{};
  final seen = <String>{};
  void check(
    Map<String, Object?> row,
    List<String> strings,
    List<String> ints,
  ) {
    for (final k in strings) {
      if (row[k] is! String) bad();
    }
    for (final k in ints) {
      if (row[k] is! int || (row[k] as int) < 0) bad();
    }
    for (final k in [
      'latency_ms',
      'deleted_at',
      'raw_cleared_at',
      'undone_at',
    ]) {
      if (row[k] != null && row[k] is! int) bad();
    }
    if (row['series_id'] != null && !series.containsKey(row['series_id'])) {
      invalid();
    }
  }

  for (final log in logs) {
    check(
      log,
      [
        'capture_id',
        'operation_id',
        'entry_source',
        'parse_state',
        'commit_state',
      ],
      [
        'item_count',
        'attempt_count',
        'first_attempt_failed',
        'created_at',
        'committed_at',
      ],
    );
    final id = BackupSchema.requireIdentifier(log['capture_id']);
    if (captures.containsKey(id) ||
        !['committed', 'undone'].contains(log['commit_state']) ||
        !CaptureSource.values.any((e) => e.wire == log['entry_source']) ||
        ![0, 1].contains(log['first_attempt_failed']) ||
        log['item_count'] == 0 ||
        (log['last_failure_code'] != null &&
            log['last_failure_code'] is! String)) {
      bad();
    }
    final raw = log['raw_text'];
    if (raw != null &&
        (raw is! String ||
            log['deleted_at'] != null ||
            log['raw_cleared_at'] != null ||
            log['undone_at'] != null ||
            log['commit_state'] != 'committed')) {
      bad();
    }
    final operation = operations[log['operation_id']];
    if (operation == null || log['operation_id'] != operationIdForCapture(id)) {
      invalid();
    }
    final receipt = WorkspaceReceipt.fromJson(
      (jsonDecode(operation['receipt']! as String) as Map)
          .cast<String, Object?>(),
    );
    sources[id] = {
      for (final e in receipt.affected)
        if (e.kind == WorkspaceEntityKind.todo) e.id,
    };
    captures[id] = log;
  }
  for (final row
      in tables['capture_todo_links'] ?? const <Map<String, Object?>>[]) {
    check(
      row,
      ['operation_id', 'parse_state'],
      ['item_index', 'is_primary', 'created_at'],
    );
    final id = BackupSchema.requireIdentifier(row['capture_id']);
    final todo = BackupSchema.requireIdentifier(row['todo_id']);
    final log = captures[id];
    if (log == null ||
        !seen.add(todo) ||
        log['operation_id'] != row['operation_id'] ||
        !todos.containsKey(todo) ||
        !sources[id]!.contains(todo)) {
      invalid();
    }
    if (![0, 1].contains(row['is_primary']) ||
        (row['item_index']! as int) >= (log['item_count']! as int)) {
      bad();
    }
    if (log['raw_text'] != null &&
        (todos[todo]!['deleted_at'] != null || row['deleted_at'] != null)) {
      invalid();
    }
    linked.add(id);
  }
  if (linked.length != captures.length) invalid();
}
