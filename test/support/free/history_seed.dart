import 'dart:convert';

import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/domain/workspace/workspace_validation.dart';

final historyNow = DateTime.utc(2026, 12, 29, 9);
const historyWords = ['房租', '过敏', '咖啡', '开题报告'];

WorkspaceMutation seedMutation(
  WorkspaceEntityKind kind,
  String id,
  Map<String, Object?> patch, {
  int? version,
}) => WorkspaceMutation(
  actionId: 'edit_$id',
  kind: kind,
  entityId: id,
  patch: patch,
  expectedVersion: version,
  mutation: version == null
      ? WorkspaceMutationKind.create
      : WorkspaceMutationKind.update,
);

/// Fixed timestamps include equal cursors, month boundaries, deleted and
/// cancelled rows. The live input set never changes with the history length.
Future<void> seedHistory(AppDatabase db, int history) async {
  final store = SqliteWorkspaceCommandStore(db, clock: () => historyNow);
  await store.execute(
    WorkspaceCommand(
      operationId: 'seed_live',
      actions: [
        for (var i = 0; i < 32; i++)
          seedMutation(WorkspaceEntityKind.todo, 'live_$i', {
            'title': '本周工作 $i',
          }),
        seedMutation(WorkspaceEntityKind.dataTable, 'records', {
          'name': '费用',
          'fields': [
            {'id': 'title', 'type': 'text', 'name': '项目', 'required': true},
          ],
        }),
        seedMutation(WorkspaceEntityKind.dataRow, 'row', {
          'table_id': 'records',
          'values': {'title': '茶点'},
        }),
      ],
    ),
  );
  await db.transaction(() async {
    for (int start = 0; start < history; start += 100) {
      final args = <Object?>[];
      for (int i = start; i < history && i < start + 100; i++) {
        final stamp = DateTime.utc(
          2025,
          1,
          1,
          12,
        ).add(Duration(days: (i ~/ 20) % 365));
        final deleted = i % 100 == 99, cancelled = i % 17 == 16;
        final word = i % 500 < 4 ? historyWords[i % 500] : '日常工作';
        final raw = {
          ...todoDefaults,
          'title': '$word $i',
          'status': cancelled ? 'cancelled' : 'done',
          'due_at': stamp.toIso8601String(),
          if (cancelled)
            'cancelled_at': stamp.toIso8601String()
          else
            'completed_at': stamp.toIso8601String(),
        };
        args.addAll([
          'prior_${i.toString().padLeft(5, '0')}',
          raw['status'],
          stamp.microsecondsSinceEpoch,
          jsonEncode(raw),
          stamp.subtract(const Duration(days: 2)).microsecondsSinceEpoch,
          stamp.microsecondsSinceEpoch,
          deleted ? stamp.microsecondsSinceEpoch : null,
        ]);
      }
      final tuples = List.filled(
        args.length ~/ 7,
        '(?,1,?,?,0,?,?,?,?)',
      ).join(',');
      await db.customStatement(
        'INSERT INTO work_todos(id,version,status,due_at,sort_order,payload,created_at,updated_at,deleted_at) VALUES $tuples',
        args,
      );
    }
  });
}

WorkspaceCommand editHistoryFixture(String operation, int i) =>
    WorkspaceCommand(
      operationId: '${operation}_$i',
      actions: [
        switch (operation) {
          'row' => seedMutation(WorkspaceEntityKind.dataRow, 'row', {
            'values': {'title': '费用 $i'},
          }, version: i + 1),
          'done' => seedMutation(WorkspaceEntityKind.todo, 'live_$i', {
            'status': 'done',
          }, version: 1),
          _ => seedMutation(WorkspaceEntityKind.todo, 'live_31', {
            'title': '跨窗 $i',
          }, version: i + 1),
        },
      ],
    );
