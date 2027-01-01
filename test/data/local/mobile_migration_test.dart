import 'dart:convert';
import 'dart:io';

import 'package:towork/data/local/report_store.dart';
import 'package:towork/domain/reports/report_documents.dart';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

void main() {
  late Directory dir;
  late File file;
  final connections = <AppDatabase>[];
  AppDatabase open() {
    final db = AppDatabase.background(file);
    connections.add(db);
    return db;
  }

  Future<void> closeAll() async {
    for (final db in connections) {
      await db.close();
    }
    connections.clear();
  }

  final previous = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(
    () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = previous,
  );
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('mobile-migration-');
    file = File('${dir.path}/workspace.sqlite');
  });
  tearDown(() async {
    await closeAll();
    await dir.delete(recursive: true);
  });
  String fixture(String name) =>
      File('test/fixtures/local/$name.sql').readAsStringSync();

  test('retained latest fixture matches a freshly initialized database', () async {
    final db = open();
    const query =
        "SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%' ORDER BY type, name";
    final fresh = await db.customSelect(query).get();
    final archived = sqlite.sqlite3.openInMemory();
    addTearDown(archived.close);
    archived.execute(fixture('schema_v${db.schemaVersion}'));
    expect(
      archived.select(query).map((r) => Map.of(r)).toList(),
      fresh.map((r) => r.data).toList(),
    );
    expect(
      db.schemaVersion,
      20,
      reason: 'Keep this archive for the next real migration and add its successor.',
    );
  });

  for (final schema in [
    '13',
    '14',
    '14_memory',
    '15',
    '16',
    '17',
    '18',
    '19',
  ]) {
    test(
      'v$schema migrates concurrently to v20 without losing memory or reports',
      () async {
        final raw = sqlite.sqlite3.open(file.path);
        raw.execute(fixture('schema_v$schema'));
        raw.execute("PRAGMA user_version = ${schema.split('_').first}");
        final structured = schema == '14_memory';
        raw.execute(
          "INSERT INTO local_memories(id,epoch,kind_id,content,source,confidence,version,created_at,updated_at) "
          "VALUES('fixture',0,'preference','记得周报','manual',1,3,1,2)",
        );
        if (structured) {
          raw.execute(
            "UPDATE local_memories SET topic_key='report', pinned=1, use_count=4",
          );
        }
        if (['18', '19'].contains(schema)) {
          raw.execute(
            "INSERT INTO memory_reviews(memory_id,status,updated_at) VALUES('fixture','pending',2)",
          );
        }
        raw.close();
        final peers = [open(), open()];
        await Future.wait(
          peers.map((db) async {
            final item = await db.select(db.localMemories).getSingle();
            expect(item.content, '记得周报');
            expect(item.pinned, structured);
            expect(item.useCount, structured ? 4 : 0);
            expect(item.version, 3);
            expect(item.topicKey, structured ? 'report' : null);
            expect(item.replacesId, isNull);
            expect(
              (await db.customSelect('PRAGMA user_version').getSingle())
                  .data
                  .values
                  .single,
              20,
            );
            expect(
              (await db
                      .customSelect('SELECT status FROM memory_reviews')
                      .getSingle())
                  .data['status'],
              ['18', '19'].contains(schema) ? 'pending' : 'confirmed',
            );
            expect(await db.select(db.reportPeriods).get(), isEmpty);
            expect(await db.select(db.localReports).get(), isEmpty);
          }),
        );
        await closeAll();
        final reopened = open();
        expect(
          (await reopened.select(reopened.localMemories).getSingle()).id,
          'fixture',
        );
      },
    );
  }

  void seed13({bool interrupt = false}) {
    final raw = sqlite.sqlite3.open(file.path);
    raw.execute(fixture('schema_v13'));
    raw.execute('PRAGMA user_version = 13');
    final start = DateTime.utc(2026, 11, 30, 16).microsecondsSinceEpoch;
    for (final (i, id) in ['old-month', 'shared-month', 'week'].indexed) {
      final monthly = i != 2;
      final metrics = ReportMetrics(
        created: i + 2,
        completed: i + 1,
        cancelledInWindow: 0,
        openAtEnd: 1,
        overdueAtEnd: 1,
        completion: ReportRate(
          numerator: i + 1,
          denominator: i + 2,
          label: '旧口径',
        ),
        byCategory: const [],
        dataRowsTotal: 0,
        dataRowsCreated: 0,
        nickname: '保留原称呼',
      );
      final doc = ReportDocument(
        id: id,
        kind: monthly ? ReportPeriodKind.monthly : ReportPeriodKind.weekly,
        startAt: start,
        endAt: start + Duration(days: monthly ? 31 : 7).inMicroseconds,
        timezone: 'Asia/Shanghai',
        metrics: metrics,
        status: ReportDocumentStatus.summaryReady,
        snapshotId: '',
        createdAt: 1,
        updatedAt: i + 1,
      );
      raw.execute('INSERT INTO local_reports VALUES(?,?,?,?,?,?,?,?,?,?,?)', [
        id,
        doc.kind.name,
        start,
        doc.endAt,
        doc.timezone,
        jsonEncode(doc.snapshotJson()),
        doc.status.name,
        '旧总结 $id',
        null,
        1,
        i + 1,
      ]);
    }
    if (interrupt) {
      raw.execute(
        "CREATE TRIGGER interrupted BEFORE UPDATE ON local_reports BEGIN SELECT RAISE(ABORT, 'fixture'); END",
      );
    }
    raw.close();
  }

  test('two v13 readers preserve every link, summary and metric with a stable current period', () async {
    seed13();
    final dbs = [open(), open()];
    await Future.wait(
      dbs.map((db) async {
        final docs = await SqliteReportStore(db).list();
        expect(docs, hasLength(3));
        for (final (i, id) in ['old-month', 'shared-month', 'week'].indexed) {
          final report = (await SqliteReportStore(db).read(id))!;
          expect(report.metrics.completed, i + 1);
          expect(report.metrics.metricsVersion, 1);
          expect(report.summary, '旧总结 $id');
          expect(report.summaryHash, report.metricsHash);
          expect(report.summaryStale, isFalse);
          expect(report.isDraft, isFalse);
          expect(
            ReportDocument.fromJson(report.toJson()).toJson(),
            report.toJson(),
          );
        }
        final mapped = await db.select(db.reportPeriods).get();
        expect(
          mapped.map((r) => r.reportId),
          unorderedEquals(['shared-month', 'week']),
        );
        final cols = await db
            .customSelect('PRAGMA table_info(local_reports)')
            .get();
        final reference = sqlite.sqlite3.openInMemory();
        reference.execute(fixture('schema_v14'));
        expect(
          cols.map((r) => r.data).toList(),
          reference
              .select('PRAGMA table_info(local_reports)')
              .map((r) => Map.of(r))
              .toList(),
        );
        reference.close();
      }),
    );
  });

  test(
    'v13 interrupted backfill rolls back new tables, columns and version',
    () async {
      seed13(interrupt: true);
      await expectLater(
        open().select(connections.last.localReports).get(),
        throwsA(anything),
      );
      await closeAll();
      final raw = sqlite.sqlite3.open(file.path);
      expect(raw.select('PRAGMA user_version').single['user_version'], 13);
      expect(raw.select('SELECT * FROM local_reports'), hasLength(3));
      expect(raw.select('PRAGMA table_info(local_reports)'), hasLength(11));
      expect(raw.select('PRAGMA table_info(report_periods)'), isEmpty);
      raw.execute('DROP TRIGGER interrupted');
      raw.close();
      final retry = open();
      expect(await retry.select(retry.reportPeriods).get(), hasLength(2));
    },
  );

  test('two cold connections migrate version 12, retry once and reopen after a failed commit', () async {
    final raw = sqlite.sqlite3.open(file.path);
    raw.execute(fixture('schema_v12'));
    raw.execute(fixture('workspace_migration_seed'));
    raw.execute(
      "INSERT INTO provider_configurations VALUES(1,'code','china','kimi-for-coding',1,7,'fixture-key-ref')",
    );
    raw.execute('PRAGMA user_version = 12');
    final oldJournal = raw
        .select('SELECT * FROM workspace_operations ORDER BY operation_id')
        .map((r) => Map.of(r))
        .toList();
    raw.close();
    final first = open();
    final peer = open();
    final stores = [
      SqliteWorkspaceCommandStore(first),
      SqliteWorkspaceCommandStore(peer),
    ];
    final snapshots = await Future.wait(stores.map((store) => store.load()));
    final old = snapshots.first.todos.single;
    expect(old.data['status'], 'done');
    expect(old.version, 2);
    for (final db in [first, peer]) {
      expect(
        (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
          'user_version',
        ),
        db.schemaVersion,
      );
      expect(
        (await db.select(db.providerAccounts).getSingle()).credentialRef,
        'fixture-key-ref',
      );
      final journal = await db
          .customSelect(
            'SELECT * FROM workspace_operations ORDER BY operation_id',
          )
          .get();
      expect(journal.map((row) => row.data).toList(), oldJournal);
    }
    expect(snapshots.last.todos.single.toJson(), old.toJson());
    WorkspaceCommand edit(String op, int version, String note) =>
        WorkspaceCommand(
          operationId: op,
          actions: [
            WorkspaceMutation(
              actionId: 'edit',
              kind: WorkspaceEntityKind.todo,
              entityId: old.id,
              expectedVersion: version,
              mutation: WorkspaceMutationKind.update,
              patch: {'note': note},
            ),
          ],
        );
    final request = edit('both-engines', 2, 'committed');
    final receipts = await Future.wait(stores.map((s) => s.execute(request)));
    expect(receipts.first.toJson(), receipts.last.toJson());
    expect(receipts.first.affected.single.version, 3);
    final interrupted = SqliteWorkspaceCommandStore(
      peer,
      checkpoint: (stage) {
        if (stage == WorkspaceCommitCheckpoint.receiptWritten) {
          throw StateError('injected');
        }
      },
    );
    await expectLater(
      interrupted.execute(edit('interrupted', 3, 'discarded')),
      throwsA(
        isA<WorkspaceFailure>().having(
          (e) => e.code,
          'code',
          WorkspaceFailureCode.storageUnavailable,
        ),
      ),
    );
    await closeAll();
    final reopened = open();
    final store = SqliteWorkspaceCommandStore(reopened);
    final restored = (await store.load()).todos.single;
    expect(restored.version, 3);
    expect(restored.data['note'], 'committed');
    expect(
      await reopened.select(reopened.workspaceOperations).get(),
      hasLength(3),
    );
    expect((await store.execute(request)).toJson(), receipts.first.toJson());
  });
}
