import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/period_reports.dart';
import 'package:towork/app/report_carry_commands.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

void main() {
  test('逐项顺延和放弃检查版本，撤销保留其他待办和原定稿', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final store = SqliteWorkspaceCommandStore(
      db,
      clock: () => DateTime.utc(2026, 11, 3),
    );
    final reports = PeriodReports(
      db,
      () => DateTime.utc(2026, 12, 3),
      () async => 'Asia/Shanghai',
    );
    const due = '2026-11-21T10:00:00.000Z';
    await store.execute(
      WorkspaceCommand(
        operationId: 'seed',
        actions: [
          for (final id in ['a', 'b'])
            WorkspaceMutation(
              actionId: id,
              kind: WorkspaceEntityKind.todo,
              entityId: id,
              mutation: WorkspaceMutationKind.create,
              patch: {'title': id, 'due_at': due},
            ),
        ],
      ),
    );
    final session = LocalWorkspaceSession(store, await store.load());
    addTearDown(() async {
      await session.dispose();
      await db.close();
    });
    final report = await reports.open(ReportPeriodKind.monthly, previous: true);
    expect(report.metrics.carryItems, hasLength(2));
    expect(report.isDraft, isFalse);
    final selected = report.metrics.carryItems.singleWhere((x) => x.id == 'a');
    final cmd = ReportCarryCommands(session, report.endAt);
    await store.execute(
      WorkspaceCommand(
        operationId: 'external',
        actions: [
          WorkspaceMutation(
            actionId: 'rename',
            kind: WorkspaceEntityKind.todo,
            entityId: 'a',
            expectedVersion: selected.version,
            mutation: WorkspaceMutationKind.update,
            patch: const {'title': '已改名'},
          ),
        ],
      ),
    );
    await expectLater(
      cmd.apply(selected),
      throwsA(
        isA<WorkspaceFailure>().having(
          (f) => f.code,
          'code',
          WorkspaceFailureCode.versionConflict,
        ),
      ),
    );
    final fresh = (await cmd.refresh('a'))!;
    expect(fresh.title, '已改名');
    final undoMove = await cmd.apply(fresh, moveTo: DateTime(2026, 12, 9));
    expect(await cmd.refresh('a'), isNull);
    Future<WorkspaceEntity> get(String id) async =>
        (await store.load()).find(WorkspaceEntityKind.todo, id)!;
    expect(
      DateTime.parse((await get('a')).data['due_at'] as String).toLocal(),
      DateTime(2026, 12, 9, 18),
    );
    expect((await get('b')).version, 1);
    await undoMove();
    expect((await get('a')).data['due_at'], due);
    final undoDrop = await cmd.apply((await cmd.refresh('a'))!);
    expect((await get('a')).data['status'], 'cancelled');
    expect(
      (await reports.reopen(report.id)).metrics.toJson(),
      report.metrics.toJson(),
    );
    await undoDrop();
    expect((await get('a')).data['status'], 'pending');
    expect((await get('a')).data['title'], '已改名');
    expect((await get('b')).version, 1);
    expect((await reports.reopen(report.id)).metricsHash, report.metricsHash);
  });
}
