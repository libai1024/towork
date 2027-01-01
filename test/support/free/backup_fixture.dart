import 'dart:io';

import 'package:towork/app/exports.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/period_reports.dart';
import 'package:towork/app/workspace_backup_runtime.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

/// Uses only disposable synthetic workspaces. The "picker" copies each source
/// to a private selection directory like the platform adapter does.
class BackupFixture {
  BackupFixture(this.base);
  final Directory base;
  late File bundle;
  late WorkspaceConnection connection;
  late WorkspaceBackupRuntime runtime;
  bool canRestart = true, acceptExport = true;
  int restarts = 0;
  DateTime clock = DateTime.utc(2026, 12, 5);

  Future<void> open(String name) async {
    final directory = Directory('${base.path}/$name');
    connection = WorkspaceConnection.open(directory);
    await connection.db.loadOrCreateProfile();
    final output = await Directory('${base.path}/exports')
        .create(recursive: true);
    runtime = WorkspaceBackupRuntime(
      connection,
      FileExport(
        directory: () async => output,
        destination: (file) async {
          if (!acceptExport) return false;
          bundle = await file.copy(
            '${base.path}/${file.uri.pathSegments.last}',
          );
          return true;
        },
      ),
      appVersion: () => '1.2.3+100',
      restart: (commit) async {
        restarts++;
        runtime.dispose();
        return commit();
      },
      ready: () => canRestart,
      now: () => clock,
      pick: () async {
        final dir = await base.createTemp('pick_');
        return (
          file: await bundle.copy('${dir.path}/file.zip'),
          name: 'backup.zip',
        );
      },
    );
  }

  Future<void> add(String id) async {
    await SqliteWorkspaceCommandStore(
      connection.db,
      clock: () => DateTime.utc(2026, 11, 2),
    ).execute(
      WorkspaceCommand(
        operationId: 'seed_$id',
        actions: [
          WorkspaceMutation(
            actionId: 'task_$id',
            kind: WorkspaceEntityKind.todo,
            entityId: id,
            mutation: WorkspaceMutationKind.create,
            patch: {'title': id, 'due_at': '2026-11-25T10:00:00.000Z'},
          ),
        ],
      ),
    );
  }

  Future<ReportDocument> report() async {
    final service = PeriodReports(
      connection.db,
      () => clock,
      () async => 'Asia/Shanghai',
    );
    final first = await service.open(ReportPeriodKind.monthly, previous: true);
    return service.revise(first, 'revise-1');
  }

  Future<List<String>> ids() async => (await SqliteWorkspaceCommandStore(
    connection.db,
  ).load()).todos.map((e) => e.id).toList();
  Future<void> close() async {
    runtime.dispose();
    await connection.close();
  }
}
