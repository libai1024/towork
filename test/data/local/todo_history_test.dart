import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/report_snapshot_builder.dart';
import 'package:towork/data/local/todo_history.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/domain/workspace/workspace_validation.dart';

import '../../support/free/history_seed.dart';

void main() {
  late Directory dir;
  late File file;
  late AppDatabase db, peer;
  late SqliteWorkspaceCommandStore store, other;
  final prior = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('history-');
    file = File('${dir.path}/test.db');
    db = AppDatabase.background(file);
    peer = AppDatabase.background(file);
    store = SqliteWorkspaceCommandStore(db, clock: () => historyNow);
    other = SqliteWorkspaceCommandStore(peer, clock: () => historyNow);
  });
  tearDown(() async {
    await db.close();
    await peer.close();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = prior;
    dir.deleteSync(recursive: true);
  });
  test('历史详情只临时持有目标，外部回填过往完成时间后从活跃集合移除', () async {
    await seedHistory(db, 10);
    final session = LocalWorkspaceSession(
      store,
      await store.loadActive(),
      activeOnly: true,
    );
    addTearDown(session.dispose);
    expect(session.todos.byId('prior_00000'), isNull);
    final close1 = await session.pinTodo('prior_00000');
    final close2 = await session.pinTodo('prior_00000');
    expect(session.todos.byId('prior_00000')?.title, '房租 0');
    close1();
    close1();
    expect(session.todos.byId('prior_00000'), isNotNull);
    close2();
    expect(session.todos.byId('prior_00000'), isNull);
    final previous = DateTime.utc(2025, 3, 9);
    await peer.customStatement(
      "UPDATE work_todos SET version=version+1, status='done',payload=json_set(payload,'\$.status','done','\$.completed_at',?) WHERE id='live_0'",
      [previous.toIso8601String()],
    );
    await session.refresh();
    expect(session.todos.byId('live_0'), isNull);
    expect(
      (await store.load()).todos
          .firstWhere((e) => e.id == 'live_0')
          .data['status'],
      'done',
    );
  });

  test('两份万条样本的活跃集及报告一致，跨月同刻分页不重漏', () async {
    final results = <String>[];
    for (final count in [0, 10000, 10000]) {
      final db2 = AppDatabase.background(
        File('${dir.path}/seed_${results.length}.db'),
      );
      try {
        await seedHistory(db2, count);
        final s = SqliteWorkspaceCommandStore(db2, clock: () => historyNow);
        final all = await s.load(), hot = await s.loadActive();
        expect(
          hot.todos.map((e) => e.id),
          unorderedEquals([for (int i = 0; i < 32; i++) 'live_$i']),
        );
        expect(all.todos.length, 32 + count - count ~/ 100);
        final figures = ReportSnapshotBuilder.build(
          snapshot: all,
          nickname: 'test',
          startAt: DateTime.utc(2025, 1).microsecondsSinceEpoch,
          endAt: DateTime.utc(2025, 2).microsecondsSinceEpoch,
          previousStartAt: DateTime.utc(2024, 12).microsecondsSinceEpoch,
          categoryIds: [],
        );
        results.add(jsonEncode(figures.toJson()));
        final seen = <String>{};
        TodoHistoryCursor? cursor;
        do {
          final page = await TodoHistory(db2).page(
            start: DateTime.utc(2025),
            end: DateTime.utc(2025, 2),
            after: cursor,
            limit: 17,
          );
          for (final t in page.items) {
            expect(seen.add(t.id), isTrue);
          }
          cursor = page.next;
        } while (cursor != null);
        final january = all.todos.where(
          (t) => t.id.startsWith('prior_') && t.updatedAt.month == 1,
        );
        expect(seen, unorderedEquals(january.map((e) => e.id)));
        expect(
          figures.completed,
          january.where((t) => t.data['status'] == 'done').length,
        );
        final plan = await db2
            .customSelect(
              "EXPLAIN QUERY PLAN ${TodoHistory.selection.replaceFirst('>=?', '>=0').replaceFirst('<?', '<9999999999999999')} ORDER BY h.closed_at DESC,h.id DESC LIMIT 50",
            )
            .get();
        expect(
          plan.map((r) => r.data.toString()).join(),
          contains('todo_history_time'),
        );
      } finally {
        await db2.close();
      }
    }
    expect(results[0], isNot(results[1]));
    expect(results[1], results[2]);
  });
  test('撤销和外部提交使旧游标失效，重建失败不丢数据，回滚不推进版本', () async {
    await seedHistory(db, 60);
    final history = TodoHistory(db);
    final initial = (await history.page(limit: 1)).next!;
    final session = LocalWorkspaceSession(
      store,
      await store.loadActive(),
      activeOnly: true,
    );
    addTearDown(session.dispose);
    final command = editHistoryFixture('done', 0);
    await other.execute(
      WorkspaceCommand(
        operationId: command.operationId,
        actions: command.actions,
        source: 'agent',
      ),
    );
    await expectLater(
      history.page(after: initial),
      throwsA(isA<HistoryChanged>()),
    );
    await session.refresh();
    expect(
      session.snapshot.find(WorkspaceEntityKind.todo, 'live_0')?.data['status'],
      'done',
    );
    await other.undo(command.operationId, operationId: 'restore');
    await session.refresh();
    expect(
      session.snapshot.find(WorkspaceEntityKind.todo, 'live_0')?.data['status'],
      'pending',
    );
    await expectLater(
      history.rebuild(afterClear: () => throw StateError('interrupt')),
      throwsStateError,
    );
    expect((await history.page(limit: 100)).items.length, 60);
    final faulty = SqliteWorkspaceCommandStore(
      db,
      checkpoint: (_) => throw StateError('interrupt'),
    );
    await expectLater(
      faulty.execute(editHistoryFixture('done', 1)),
      throwsA(isA<WorkspaceFailure>()),
    );
    expect((await history.page(limit: 100)).items.length, 60);
    await history.rebuild();
    await history.rebuild();
    final mismatches = await db
        .customSelect(
          'SELECT t.id FROM work_todos t LEFT JOIN todo_history h ON h.id=t.id WHERE h.version IS NOT t.version OR h.status IS NOT t.status OR h.deleted_at IS NOT t.deleted_at',
        )
        .get();
    expect(mismatches, isEmpty);
  });
  test('14 升级回填损坏时回滚，两连接修复重开后保留微秒', () async {
    final raw = sqlite.sqlite3.open(file.path);
    raw.execute(File('test/fixtures/local/schema_v14.sql').readAsStringSync());
    raw.execute('PRAGMA user_version=14');
    raw.execute(
      "INSERT INTO work_todos(id,status,version,sort_order,created_at,updated_at,payload) VALUES('legacy','done',2,0,3,4,'{')",
    );
    raw.close();
    final broken = AppDatabase.background(file);
    await expectLater(broken.customSelect('SELECT 1').get(), throwsA(anything));
    await broken.close();
    final r = sqlite.sqlite3.open(file.path);
    expect(r.userVersion, 14);
    expect(
      r.select("SELECT 1 FROM sqlite_master WHERE name='todo_history'"),
      isEmpty,
    );
    final time = historyNow.add(const Duration(microseconds: 123456));
    r.execute('UPDATE work_todos SET payload=?', [
      jsonEncode({
        ...todoDefaults,
        'status': 'done',
        'title': '旧事项',
        'completed_at': time.toIso8601String(),
      }),
    ]);
    r.close();
    await Future.wait([
      for (final c in [db, peer])
        () async {
          final row = await c
              .customSelect('SELECT * FROM todo_history')
              .getSingle();
          expect(row.read<int>('completed_at'), time.microsecondsSinceEpoch);
          expect(row.read<int>('version'), 2);
        }(),
    ]);
  });
}
