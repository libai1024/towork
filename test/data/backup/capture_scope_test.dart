import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:towork/data/backup/portable_backup.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/capture_store.dart';
import 'package:towork/data/local/local_text_search.dart';
import 'package:towork/data/local/todo_history.dart';
import 'package:towork/domain/capture/capture_command_planner.dart';
import 'package:towork/domain/capture/capture_models.dart';
import 'package:towork/domain/capture/capture_utterance_parser.dart';

void main() {
  late Directory dir;
  late File file;
  final connections = <AppDatabase>[];
  AppDatabase open(File file) {
    final db = AppDatabase.background(file);
    connections.add(db);
    return db;
  }

  final old = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('capture-fc6-');
    file = File('${dir.path}/workspace.sqlite');
  });
  tearDown(() async {
    for (final db in connections) {
      await db.close();
    }
    connections.clear();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = old;
    dir.deleteSync(recursive: true);
  });

  for (final version in [15, 16, 17, 18]) {
    test('v$version 两个连接同时升级后均可读写原话及历史索引', () async {
      final raw = sqlite.sqlite3.open(file.path);
      raw.execute(
        File('test/fixtures/local/schema_v$version.sql').readAsStringSync(),
      );
      // DDL fixtures do not include the singleton seeded by the v15 migration.
      raw.execute('INSERT INTO todo_history_meta VALUES(1,0)');
      raw.execute('PRAGMA user_version=$version');
      raw.close();
      final dbs = [open(file), open(file)];
      await Future.wait(
        dbs.map((db) async {
          final result = await db
              .customSelect('SELECT * FROM capture_log')
              .get();
          expect(result, isEmpty);
          expect(
            (await db.customSelect('PRAGMA user_version').getSingle())
                .data
                .values
                .single,
            db.schemaVersion,
          );
          expect((await TodoHistory(db).page()).items, isEmpty);
          expect(
            (await db.customSelect('PRAGMA table_info(capture_log)').get()).map(
              (r) => r.data['name'],
            ),
            isNot(contains('audio')),
          );
        }),
      );
    });
  }

  test('FC6 单独选择快记原话，恢复不含命令、音频或本机指标，清除后不得复原', () async {
    final db = open(file);
    final backup = PortableBackup(
      db,
      Directory('${dir.path}/files'),
      appVersion: '1.3.2',
    );
    final local = SqliteCaptureStore(db);
    final now = DateTime(2026, 12, 28, 9);
    const raw = '周三交稿，不对，改到周四，再买牛奶';
    final parsed = const CaptureUtteranceParser().parse(raw, now: now);
    final batch = planCaptureBatch(
      captureId: 'note_17',
      parsed: parsed,
      now: now,
    );
    final result = await local.commitCapture(
      source: CaptureSource.todoVoice,
      parsed: parsed,
      batch: batch,
    );
    expect(result.primaryTodos, hasLength(2));
    final task = result.primaryTodos.first.id;
    for (final scope in ['none', 'saved', 'cleared']) {
      if (scope == 'cleared') await local.clearRawText(batch.captureId);
      final include = scope != 'none';
      final archive = await backup.write(
        dir,
        conversations: false,
        memories: false,
        captures: include,
      );
      final destination = Directory('${dir.path}/restore_$scope')..createSync();
      final manifest = await PortableBackup.stage(archive, destination);
      expect(manifest.captures, include);
      expect(manifest.counts['capture_log'], include ? 1 : 0);
      expect(
        manifest.files.keys,
        isNot(contains('tables/capture_metric_events.json')),
      );
      final restored = open(File('${destination.path}/towork-free.sqlite'));
      final trace = await SqliteCaptureStore(restored).traceForTodo(task);
      expect(trace?.rawText, scope == 'saved' ? raw : null);
      expect(
        await restored
            .customSelect(
              'SELECT 1 FROM capture_log WHERE staged_command_json IS NOT NULL',
            )
            .get(),
        isEmpty,
      );
      expect((await LocalTextSearch(restored).search('牛奶')).hits, hasLength(1));
      expect((await LocalTextSearch(restored).search('不对')).hits, isEmpty);
    }
  });
}
