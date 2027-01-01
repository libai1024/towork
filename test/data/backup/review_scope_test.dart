import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:towork/data/backup/portable_backup.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/local_text_search.dart';
import 'package:towork/data/local/memory_persistence.dart';
import 'package:towork/domain/repositories/memory_persistence.dart';

void main() {
  late Directory dir;
  late File file;
  final dbs = <AppDatabase>[];
  AppDatabase open(File f) {
    final db = AppDatabase.background(f);
    dbs.add(db);
    return db;
  }

  final old = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('review-fc6-');
    file = File('${dir.path}/legacy.sqlite');
  });
  tearDown(() async {
    for (final db in dbs) {
      await db.close();
    }
    dbs.clear();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = old;
    dir.deleteSync(recursive: true);
  });

  test('17 到当前版本，旧记忆保持未知时间和过期状态，两个连接同时升级', () async {
    final raw = sqlite.sqlite3.open(file.path);
    raw.execute(File('test/fixtures/local/schema_v17.sql').readAsStringSync());
    raw.execute('INSERT INTO todo_history_meta VALUES(1,0)');
    raw.execute('PRAGMA user_version=17');
    raw.execute(
      """INSERT INTO local_memories(id,epoch,kind_id,content,source,confidence,version,created_at,updated_at,expires_at)
    VALUES ('prior',0,'fact','咖啡加奶','ai',1,1,10,12,NULL),('past',0,'fact','咖啡过期','ai',1,1,10,12,20)""",
    );
    raw.close();
    await Future.wait(
      [open(file), open(file)].map((db) async {
        final store = SqliteMemoryPersistence(db);
        final list = await store.list();
        expect(list, hasLength(2));
        expect(
          list.every(
            (m) =>
                m.reviewStatus == MemoryReviewStatus.confirmed &&
                m.occurredAt == null,
          ),
          isTrue,
        );
        expect(
          (await LocalTextSearch(db).search('咖啡')).hits.single.id,
          'prior',
        );
      }),
    );
  });

  test('记忆选区完整保留审核、发生时间及实体，待审不进查找也不进提示词', () async {
    final db = open(file);
    final store = SqliteMemoryPersistence(db);
    final backup = PortableBackup(
      db,
      Directory('${dir.path}/files'),
      appVersion: '1.3.2',
    );
    final day = DateTime.utc(2026, 8, 1);
    final pending = await store.remember(
      content: '咖啡加糖',
      kindId: 'preference',
      source: MemoryPersistSource.ai,
      occurredAt: day,
      entities: [MemoryEntityRef.named(type: 'topic', label: '饮品')],
    );
    expect(pending.reviewStatus, MemoryReviewStatus.pending);
    await store.remember(
      content: '咖啡加冰',
      kindId: 'fact',
      topicKey: 'drink.ice',
      scope: 'table:drinks',
    );
    final saved = await store.remember(
      content: '咖啡不加冰',
      kindId: 'fact',
      topicKey: 'drink.ice',
      scope: 'table:drinks',
      aliases: ['冰咖啡'],
      pinned: true,
    );
    await store.recordRecall([saved.memoryId]);
    for (final enabled in [false, true]) {
      final archive = await backup.write(
        dir,
        conversations: false,
        memories: enabled,
      );
      final folder = Directory('${dir.path}/stage_$enabled')..createSync();
      final manifest = await PortableBackup.stage(archive, folder);
      expect(manifest.counts['memory_reviews'], enabled ? 2 : 0);
      expect(manifest.counts['memory_entities'], enabled ? 1 : 0);
      final restored = open(File('${folder.path}/towork-free.sqlite'));
      final memory = SqliteMemoryPersistence(restored);
      final local = LocalTextSearch(restored);
      if (!enabled) {
        expect(await memory.list(), isEmpty);
        continue;
      }
      final rule = (await memory.list(
        reviewStatus: MemoryReviewStatus.confirmed,
      )).single;
      expect(rule.scope, 'table:drinks');
      expect(rule.pinned, isTrue);
      expect(rule.topicKey, 'drink.ice');
      expect(rule.aliases, ['冰咖啡']);
      expect(rule.useCount, 1);
      expect(rule.lastUsedAt, isNotNull);
      for (final prompt in [false, true]) {
        expect(
          (await local.search('咖啡', forPrompt: prompt)).hits.single.id,
          saved.memoryId,
        );
      }
      final candidate = (await memory.list(
        reviewStatus: MemoryReviewStatus.pending,
      )).single;
      expect(candidate.id, pending.memoryId);
      expect(candidate.entities.single.label, '饮品');
      expect(candidate.occurredAt, day);
      expect(
        await memory.memoriesForEntity(entityType: 'topic', entityId: '饮品'),
        isEmpty,
      );
      await memory.reviewBatch([
        (id: candidate.id, expectedVersion: candidate.version),
      ], decision: MemoryReviewDecision.confirm);
      expect((await local.search('咖啡', forPrompt: true)).hits, hasLength(2));
      expect(
        (await memory.memoriesForEntity(
          entityType: 'topic',
          entityId: '饮品',
        )).single.id,
        candidate.id,
      );
    }
  });
}
