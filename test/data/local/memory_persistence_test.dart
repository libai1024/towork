import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/capture_schema.dart';
import 'package:towork/data/local/local_text_search.dart';
import 'package:towork/data/local/memory_persistence.dart';
import 'package:towork/data/local/memory_review_schema.dart';
import 'package:towork/domain/repositories/memory_persistence.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/data/local/workspace_command_store.dart';

void main() {
  late Directory dir;
  late AppDatabase db;
  late SqliteMemoryPersistence store;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('towork-memory-');
    db = AppDatabase.background(File('${dir.path}/db.sqlite'));
    store = SqliteMemoryPersistence(db);
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  group('search', () {
    Future<List<String>> found(String query, {int limit = 5}) async =>
        (await store.search(
          query,
          limit: limit,
        )).map((m) => m.content).toList();

    test('命中的词越多越靠前，同分按最近更新', () async {
      await store.remember(content: '用户喜欢拿铁', kindId: 'preference');
      await store.remember(content: '用户的咖啡要拿铁，不加糖', kindId: 'preference');
      await store.remember(content: '周三下午健身', kindId: 'event');
      expect(await found('咖啡要拿铁不加糖'), ['用户的咖啡要拿铁，不加糖', '用户喜欢拿铁']);
      expect(await found('拿铁', limit: 1), hasLength(1));
    });

    test('口语里的高频词不参与匹配：无关记忆不会被带出来', () async {
      await store.remember(content: '明天提醒我的待办要早点做', kindId: 'fact');
      await store.remember(content: '帮我记住这个什么时候可以', kindId: 'fact');
      expect(await found('帮我看一下明天还有什么待办'), isEmpty);
      expect(await found('提醒我一下'), isEmpty);
    });

    test('已过期和已删除的记忆不返回', () async {
      await store.remember(
        content: '临时车牌到期日',
        kindId: 'fact',
        expiresAt: DateTime.now().toUtc().subtract(const Duration(minutes: 1)),
      );
      final kept = await store.remember(
        content: '车牌号是沪A12345',
        kindId: 'fact',
        expiresAt: DateTime.now().toUtc().add(const Duration(days: 30)),
      );
      final removed = await store.remember(content: '旧车牌记录', kindId: 'fact');
      await store.delete(removed.memoryId);
      expect(await found('车牌'), ['车牌号是沪A12345']);
      expect((await store.search('车牌')).single.id, kept.memoryId);
    });

    test('中英混说：夹在中文里的英文词和型号单独成词', () async {
      await store.remember(content: 'ToWork 的发布日是每周五', kindId: 'fact');
      await store.remember(content: '手机是 Mate80 Pro', kindId: 'fact');
      expect(await found('我们towork什么时候发版来着'), ['ToWork 的发布日是每周五']);
      expect(await found('我那台mate80还能用吗'), ['手机是 Mate80 Pro']);
    });

    test('通配符按字面匹配，空查询与无词查询返回空', () async {
      await store.remember(content: '折扣是 50%_off', kindId: 'fact');
      await store.remember(content: '完全无关的内容', kindId: 'fact');
      expect(await found('50%_off'), ['折扣是 50%_off']);
      // 单独的 % 只匹配字面百分号，不会当成「任意内容」。
      expect(await found('%'), ['折扣是 50%_off']);
      expect(await found(''), isEmpty);
      expect(await found('   '), isEmpty);
      expect(await found('我的'), isEmpty);
    });
  });

  test('update 的 expiresAt 哨兵语义：缺省保留、显式替换、显式清除', () async {
    final expiry = DateTime.utc(2027, 1, 1);
    final write = await store.remember(
      content: '偏好安静的环境',
      kindId: 'fact',
      expiresAt: expiry,
    );
    // 只改内容：过期时间保留。
    var record = await store.update(write.memoryId, content: '偏好安静的书房');
    expect(record.expiresAt, expiry);
    // 只传新过期时间：替换生效。
    final later = DateTime.utc(2028, 6, 1);
    record = await store.update(write.memoryId, expiresAt: later);
    expect(record.expiresAt, later);
    // 显式 null：清除。
    record = await store.update(write.memoryId, expiresAt: null);
    expect(record.expiresAt, isNull);
    // 重开数据库后落库值一致。
    await db.close();
    db = AppDatabase.background(File('${dir.path}/db.sqlite'));
    store = SqliteMemoryPersistence(db);
    final reopened = await store.list();
    expect(reopened.single.expiresAt, isNull);
  });

  test(
    'manual remember, edit, delete survive restart with version checks',
    () async {
      final write = await store.remember(
        content: ' 用户偏好安静的环境 ',
        kindId: 'fact',
      );
      expect(write.epoch, 0);
      expect(write.version, 1);
      final listed = await store.list();
      expect(listed, hasLength(1));
      expect(listed.single.content, '用户偏好安静的环境');
      expect(listed.single.source, MemoryPersistSource.manual);

      // Stale version cannot edit.
      await expectLater(
        store.update(write.memoryId, content: '新内容', expectedVersion: 5),
        throwsA(isA<MemoryPersistenceFailure>()),
      );
      final edited = await store.update(
        write.memoryId,
        content: '用户偏好安静、昏暗的环境',
        expectedVersion: 1,
      );
      expect(edited.version, 2);

      await db.close();
      db = AppDatabase.background(File('${dir.path}/db.sqlite'));
      store = SqliteMemoryPersistence(db);
      final reopened = await store.list();
      expect(reopened.single.content, '用户偏好安静、昏暗的环境');
      expect(reopened.single.epoch, 0);

      await store.delete(write.memoryId, expectedVersion: 2);
      expect(await store.list(), isEmpty);
      expect((await store.list(includeDeleted: true)), hasLength(1));
      expect(await store.epoch(), 1);
    },
  );

  test('pause rejects every write including explicit remember; epoch only moves on pause', () async {
    await store.remember(content: '一条记忆', kindId: 'fact');
    await store.setPaused(true);
    expect(await store.paused(), isTrue);
    expect(await store.epoch(), 1);
    await expectLater(
      store.remember(content: '显式记住', kindId: 'fact'),
      throwsA(
        isA<MemoryPersistenceFailure>().having(
          (f) => f.code,
          'code',
          MemoryPersistenceFailureCode.paused,
        ),
      ),
    );
    // While paused, the pause reason wins over the stale epoch.
    await expectLater(
      store.remember(content: '迟到提取', kindId: 'fact', expectedEpoch: 0),
      throwsA(
        isA<MemoryPersistenceFailure>().having(
          (f) => f.code,
          'code',
          MemoryPersistenceFailureCode.paused,
        ),
      ),
    );
    await store.setPaused(false);
    expect(await store.epoch(), 1);
    final write = await store.remember(content: '恢复后写入', kindId: 'fact');
    expect(write.epoch, 1);
  });

  test(
    'clearAll bumps epoch; stale clears and late writes are rejected',
    () async {
      await store.remember(content: 'A', kindId: 'event');
      await store.remember(content: 'B', kindId: 'event');
      await store.clearAll();
      expect(await store.list(), isEmpty);
      expect((await store.list(includeDeleted: true)).length, 2);
      expect(await store.epoch(), 1);
      await expectLater(
        store.remember(content: '迟到', kindId: 'event', expectedEpoch: 0),
        throwsA(isA<MemoryPersistenceFailure>()),
      );
      await expectLater(
        store.clearAll(expectedEpoch: 0),
        throwsA(isA<MemoryPersistenceFailure>()),
      );
      // A current-epoch write still succeeds.
      expect((await store.remember(content: '新纪元', kindId: 'event')).epoch, 1);
    },
  );

  test('referenced sources must still exist when the write lands', () async {
    await expectLater(
      store.remember(
        content: '来自不存在的消息',
        kindId: 'fact',
        sourceMessageId: 'missing_input',
      ),
      throwsA(isA<MemoryPersistenceFailure>()),
    );

    // A live chat turn authors memory; a wrong session pairing is rejected.
    await (db.into(db.chatConversations)).insert(
      ChatConversationsCompanion.insert(
        id: 'conv1',
        title: '会话',
        revision: 1,
        createdAt: 0,
        updatedAt: 0,
      ),
    );
    await (db.into(db.chatTurns)).insert(
      ChatTurnsCompanion.insert(
        inputId: 'input1',
        sessionId: 'conv1',
        runId: 'run1',
        content: '用户说他每周三健身',
        position: 0,
        historyStart: 0,
        createdAt: 0,
        agentEnabled: true,
      ),
    );
    final fromChat = await store.remember(
      content: '用户每周三健身',
      kindId: 'fact',
      sourceMessageId: 'input1',
      sourceSessionId: 'conv1',
    );
    expect(fromChat.epoch, 0);
    await expectLater(
      store.remember(
        content: '会话不匹配',
        kindId: 'fact',
        sourceMessageId: 'input1',
        sourceSessionId: 'other',
      ),
      throwsA(isA<MemoryPersistenceFailure>()),
    );

    // Business-record sources: live row passes, deleted row fails.
    final commands = SqliteWorkspaceCommandStore(db);
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_row',
        actions: [
          WorkspaceMutation(
            actionId: 'dataTable_t1',
            kind: WorkspaceEntityKind.dataTable,
            entityId: 't1',
            mutation: WorkspaceMutationKind.create,
            patch: {
              'name': '表',
              'fields': [
                {
                  'id': 'f1',
                  'name': '名称',
                  'type': 'text',
                  'required': true,
                  'options': <Object?>[],
                },
              ],
            },
          ),
          WorkspaceMutation(
            actionId: 'row_r1',
            kind: WorkspaceEntityKind.dataRow,
            entityId: 'r1',
            mutation: WorkspaceMutationKind.create,
            patch: {
              'table_id': 't1',
              'values': {'f1': '记录'},
            },
          ),
        ],
      ),
    );
    expect(
      (await store.remember(
        content: '来源是业务行',
        kindId: 'event',
        sourceRecordId: 'r1',
      )).epoch,
      0,
    );
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_del',
        actions: [
          WorkspaceMutation(
            actionId: 'row_r1',
            kind: WorkspaceEntityKind.dataRow,
            entityId: 'r1',
            mutation: WorkspaceMutationKind.delete,
            expectedVersion: 1,
            patch: {},
          ),
        ],
      ),
    );
    await expectLater(
      store.remember(content: '行已删除', kindId: 'event', sourceRecordId: 'r1'),
      throwsA(isA<MemoryPersistenceFailure>()),
    );
  });

  test('content, kind and confidence validation guards', () async {
    Future<void> reject(Future<Object?> Function() call) => expectLater(
      call(),
      throwsA(
        isA<MemoryPersistenceFailure>().having(
          (f) => f.code,
          'code',
          MemoryPersistenceFailureCode.validation,
        ),
      ),
    );
    await reject(() => store.remember(content: '  ', kindId: 'fact'));
    await reject(() => store.remember(content: 'a' * 10001, kindId: 'fact'));
    await reject(() => store.remember(content: 'ok', kindId: '不存在 的类型'));
    await reject(
      () => store.remember(content: 'ok', kindId: 'fact', confidence: 1.5),
    );
  });

  test('v10 upgrade keeps data and creates memory tables; foreign tables roll back', () async {
    await db.close();
    final migrationFile = File('${dir.path}/migration.sqlite');
    var raw = sqlite3.sqlite3.open(migrationFile.path);
    raw.execute(File('test/fixtures/local/schema_v10.sql').readAsStringSync());
    raw.execute("PRAGMA user_version = 10");
    raw.execute(
      "INSERT INTO local_profiles VALUES(1,'old-user','保留姓名',1,1700000000)",
    );
    raw.close();
    db = AppDatabase.background(migrationFile);
    final upgraded = SqliteMemoryPersistence(db);
    expect(await upgraded.list(), isEmpty);
    expect(await upgraded.epoch(), 0);
    expect(await upgraded.paused(), isFalse);
    expect((await db.loadOrCreateProfile()).nickname, '保留姓名');
    expect(
      (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
        'user_version',
      ),
      db.schemaVersion,
    );
    await db.close();

    // A pre-existing foreign memory table aborts the migration atomically.
    final foreign = File('${dir.path}/foreign.sqlite');
    raw = sqlite3.sqlite3.open(foreign.path);
    raw.execute(File('test/fixtures/local/schema_v10.sql').readAsStringSync());
    raw.execute("PRAGMA user_version = 10");
    raw.execute(
      "INSERT INTO local_profiles VALUES(1,'old-user','保留姓名',1,1700000000)",
    );
    raw.execute('CREATE TABLE local_memories(alien TEXT)');
    raw.close();
    db = AppDatabase.background(foreign);
    await expectLater(db.select(db.localMemories).get(), throwsA(anything));
    await db.close();
    raw = sqlite3.sqlite3.open(foreign.path);
    expect(raw.select('PRAGMA user_version').single['user_version'], 10);
    expect(
      raw.select('SELECT nickname FROM local_profiles').single['nickname'],
      '保留姓名',
    );
    raw.close();
  });

  test(
    'keyword search: OR terms, recency rank, deleted excluded, bounded',
    () async {
      await store.remember(content: '用户偏好拿铁不加糖', kindId: 'preference');
      await store.remember(content: '用户每周三健身', kindId: 'event');
      final late = await store.remember(content: '拿铁相关的另类记录', kindId: 'fact');
      await store.delete(late.memoryId);

      final both = await store.search('拿铁 健身');
      expect(
        both.map((m) => m.content),
        unorderedEquals(['用户偏好拿铁不加糖', '用户每周三健身']),
      );

      final single = await store.search('拿铁');
      expect(single, hasLength(1));
      expect(single.single.content, '用户偏好拿铁不加糖');

      // bigram 命中活记忆是合法的；只断言已删除内容本身不出现。
      expect(
        (await store.search('拿铁相关的另类记录')).map((m) => m.content),
        isNot(contains('拿铁相关的另类记录')),
        reason: '已删除记忆不可被检索',
      );
      expect(await store.search('   '), isEmpty);
      final capped = await store.search('用户', limit: 1);
      // 超过 24 个 CJK bigram 的长句不得因占位符/参数数量不匹配而抛错。
      final long = await store.search('明天下午三点去公司开会然后整理季度报表顺便联系供应商确认发货时间安排');
      expect(long, isA<List<Object?>>());
      expect(capped, hasLength(1));
    },
  );

  group('D4 review inbox, entities, occurredAt and source integrity', () {
    test('legacy database backfill marks live memories confirmed, keeps missing occurredAt unknown, preserves expiry, and aborts on foreign review tables', () async {
      await db.close();
      final legacyFile = File('${dir.path}/legacy_v16.sqlite');
      final fixedNow = DateTime.utc(2026, 12, 29, 12);
      final pastExpiry = fixedNow
          .subtract(const Duration(minutes: 5))
          .microsecondsSinceEpoch;
      final createdUs = fixedNow
          .subtract(const Duration(days: 30))
          .microsecondsSinceEpoch;

      var raw = sqlite3.sqlite3.open(legacyFile.path);
      raw.execute(
        File('test/fixtures/local/schema_v16.sql').readAsStringSync(),
      );
      raw.execute('PRAGMA user_version = 16');
      raw.execute(
        "INSERT INTO local_memories VALUES ("
        "'mem_live', 0, 'fact', '老库有效记忆：每周四发周报', 'ai', NULL, NULL, NULL, "
        "0.92, NULL, 1, $createdUs, $createdUs, NULL)",
      );
      raw.execute(
        "INSERT INTO local_memories VALUES ("
        "'mem_expired', 0, 'event', '老库刚到期记忆：临时通行证', 'manual', NULL, NULL, NULL, "
        "1.0, $pastExpiry, 1, $createdUs, $createdUs, NULL)",
      );
      raw.execute(
        "INSERT INTO local_memories VALUES ("
        "'mem_deleted', 0, 'fact', '老库已删记忆：旧工位号', 'manual', NULL, NULL, NULL, "
        "1.0, NULL, 2, $createdUs, $createdUs, $createdUs)",
      );
      raw.close();

      db = AppDatabase.background(legacyFile);
      await installMemoryReviewSchema(db);
      store = SqliteMemoryPersistence(db, clock: () => fixedNow);

      final listed = await store.list();
      expect(
        listed.map((m) => m.id),
        unorderedEquals(['mem_live', 'mem_expired']),
      );
      final live = listed.singleWhere((m) => m.id == 'mem_live');
      final expired = listed.singleWhere((m) => m.id == 'mem_expired');
      expect(live.reviewStatus, MemoryReviewStatus.confirmed);
      expect(live.occurredAt, isNull);
      expect(live.confidence, closeTo(0.92, 1e-6));
      expect(expired.reviewStatus, MemoryReviewStatus.confirmed);
      expect(expired.occurredAt, isNull);
      expect(
        expired.expiresAt,
        DateTime.fromMicrosecondsSinceEpoch(pastExpiry, isUtc: true),
      );
      expect(expired.isRecallableAt(fixedNow), isFalse);

      expect((await store.search('周报')).map((m) => m.id), ['mem_live']);
      expect(await store.search('临时通行证'), isEmpty);
      expect(await store.search('旧工位号'), isEmpty);
      await db.close();

      final foreignFile = File('${dir.path}/foreign_reviews.sqlite');
      raw = sqlite3.sqlite3.open(foreignFile.path);
      raw.execute(
        File('test/fixtures/local/schema_v16.sql').readAsStringSync(),
      );
      raw.execute('PRAGMA user_version = 16');
      raw.execute('CREATE TABLE memory_reviews(alien TEXT)');
      raw.close();
      db = AppDatabase.background(foreignFile);
      await expectLater(installMemoryReviewSchema(db), throwsA(anything));
    });

    test('four-state visibility across search and entity recall, plus zero FTS/entity residue on discard and rebuild', () async {
      final fixedNow = DateTime.utc(2026, 12, 29, 9);
      store = SqliteMemoryPersistence(db, clock: () => fixedNow);
      const entity = MemoryEntityRef(
        type: 'project',
        id: 'north_grid',
        label: '华北电网项目',
      );

      final pending = await store.remember(
        content: '华北电网项目验收改用双签版',
        kindId: 'fact',
        source: MemoryPersistSource.ai,
        occurredAt: DateTime.utc(2026, 12, 20),
        entities: const [entity],
      );
      expect(pending.reviewStatus, MemoryReviewStatus.pending);

      final toDiscard = await store.remember(
        content: '华北电网项目临时会议室在三楼',
        kindId: 'event',
        source: MemoryPersistSource.ai,
        entities: const [entity],
      );
      await store.remember(
        content: '华北电网项目上月的值班表',
        kindId: 'event',
        source: MemoryPersistSource.manual,
        entities: const [entity],
        expiresAt: fixedNow.subtract(const Duration(seconds: 1)),
      );
      final confirmedManual = await store.remember(
        content: '华北电网项目周例会固定在周二上午',
        kindId: 'preference',
        source: MemoryPersistSource.manual,
        entities: const [entity],
      );

      // Before confirming AI candidates, only the unexpired confirmed item recalls.
      expect((await store.search('华北电网项目')).map((m) => m.id), [
        confirmedManual.memoryId,
      ]);
      expect(
        (await store.memoriesForEntity(
          entityType: 'project',
          entityId: 'north_grid',
        )).map((m) => m.id),
        [confirmedManual.memoryId],
      );

      // Confirm one candidate and discard the other.
      await store.reviewBatch([
        (id: pending.memoryId, expectedVersion: 1),
      ], decision: MemoryReviewDecision.confirm);
      await store.reviewBatch([
        (id: toDiscard.memoryId, expectedVersion: 1),
      ], decision: MemoryReviewDecision.discard);

      expect(
        (await store.search('华北电网项目')).map((m) => m.id),
        unorderedEquals([confirmedManual.memoryId, pending.memoryId]),
      );
      expect(
        (await store.memoriesForEntity(labelQuery: '华北电网')).map((m) => m.id),
        unorderedEquals([confirmedManual.memoryId, pending.memoryId]),
      );
      expect(await store.search('三楼'), isEmpty);

      // Verify zero entity rows and zero FTS5 index tokens remain for discarded item.
      final entityRows = await db
          .customSelect(
            'SELECT * FROM memory_entities WHERE memory_id = ?',
            variables: [Variable.withString(toDiscard.memoryId)],
          )
          .get();
      expect(entityRows, isEmpty);

      await LocalTextSearch(db, now: () => fixedNow).rebuild();
      final discardedIndexRows = await db
          .customSelect(
            'SELECT 1 FROM search_index JOIN search_refs r '
            'ON search_index.rowid = r.seq '
            "WHERE r.kind = 'memory' AND r.ref = ?",
            variables: [Variable.withString(toDiscard.memoryId)],
          )
          .get();
      expect(discardedIndexRows, isEmpty);
      expect(await store.search('三楼'), isEmpty);
    });

    test('todo and V1 capture sources resolve live and become non-recallable when deleted or cleared', () async {
      final fixedNow = DateTime.utc(2026, 12, 29, 10);
      await installCaptureSchema(db);
      store = SqliteMemoryPersistence(db, clock: () => fixedNow);
      final commands = SqliteWorkspaceCommandStore(db, clock: () => fixedNow);

      await commands.execute(
        WorkspaceCommand(
          operationId: 'op_seed_todo',
          actions: [
            WorkspaceMutation(
              actionId: 'todo_create_1',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_src_1',
              mutation: WorkspaceMutationKind.create,
              patch: {'title': '周五提交差旅报销单'},
            ),
          ],
        ),
      );
      await db.customStatement(
        "INSERT INTO capture_log ("
        "capture_id, operation_id, entry_source, raw_text, parse_state, "
        "commit_state, item_count, created_at, committed_at"
        ") VALUES ("
        "'cap_1', 'op_seed_todo', 'voice', '提醒我周五提交差旅报销单，发票统一走电子票', "
        "'parsed', 'committed', 1, 1000, 1000)",
      );

      final fromTodo = await store.remember(
        content: '差旅报销单固定在周五提交',
        kindId: 'preference',
        sourceTodoId: 'todo_src_1',
      );
      final fromCapture = await store.remember(
        content: '差旅发票统一使用电子票',
        kindId: 'fact',
        sourceCaptureId: 'cap_1',
      );

      final todoTarget = await store.resolveSource(fromTodo.memoryId);
      expect(todoTarget.kind, MemorySourceKind.todo);
      expect(todoTarget.available, isTrue);
      expect(todoTarget.todoTitle, '周五提交差旅报销单');

      final capTarget = await store.resolveSource(fromCapture.memoryId);
      expect(capTarget.kind, MemorySourceKind.utterance);
      expect(capTarget.available, isTrue);
      expect(capTarget.utterance, '提醒我周五提交差旅报销单，发票统一走电子票');

      // Soft-delete the source todo -> capture trigger also clears raw_text!
      await commands.execute(
        WorkspaceCommand(
          operationId: 'op_del_todo',
          actions: [
            WorkspaceMutation(
              actionId: 'todo_del_1',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_src_1',
              mutation: WorkspaceMutationKind.delete,
              expectedVersion: 1,
              patch: const {},
            ),
          ],
        ),
      );
      await db.customStatement(
        "UPDATE capture_log SET raw_text = NULL, raw_cleared_at = 2000 "
        "WHERE capture_id = 'cap_1'",
      );

      final afterTodo = await store.resolveSource(fromTodo.memoryId);
      expect(afterTodo.available, isFalse);
      final afterCap = await store.resolveSource(fromCapture.memoryId);
      expect(afterCap.available, isFalse);
      expect(afterCap.utterance, isNull);

      expect(await store.search('差旅报销单'), isEmpty);
      expect(await store.search('电子票'), isEmpty);
    });

    test('batch confirm and discard enforce per-item versions, pause and live sources atomically', () async {
      final a = await store.remember(
        content: '候选A：周一上午写周报',
        kindId: 'preference',
        source: MemoryPersistSource.ai,
      );
      final b = await store.remember(
        content: '候选B：周三下午健身',
        kindId: 'event',
        source: MemoryPersistSource.ai,
      );

      // Concurrently modify B -> version becomes 2 while UI holds version 1.
      await store.update(b.memoryId, content: '候选B：周四下午健身', expectedVersion: 1);

      late MemoryPersistenceFailure caught;
      try {
        await store.reviewBatch([
          (id: a.memoryId, expectedVersion: 1),
          (id: b.memoryId, expectedVersion: 1),
        ], decision: MemoryReviewDecision.confirm);
        fail('Expected versionConflict');
      } on MemoryPersistenceFailure catch (failure) {
        caught = failure;
      }
      expect(caught.code, MemoryPersistenceFailureCode.versionConflict);
      expect(caught.conflicts, hasLength(1));
      expect(caught.conflicts.single.id, b.memoryId);
      expect(caught.conflicts.single.reason, MemoryConflictReason.modified);
      expect(caught.conflicts.single.currentVersion, 2);
      expect(caught.conflicts.single.currentContent, '候选B：周四下午健身');
      // Sanitizes toString: user text never leaks into exception string.
      expect(caught.toString(), isNot(contains('周四下午健身')));

      // Entire batch rolled back: A is STILL pending at version 1!
      final stillPending = await store.list(
        reviewStatus: MemoryReviewStatus.pending,
      );
      expect(
        stillPending.map((m) => (m.id, m.version)),
        unorderedEquals([(a.memoryId, 1), (b.memoryId, 2)]),
      );

      // Re-selecting only A confirms only A; B stays pending.
      await store.reviewBatch([
        (id: a.memoryId, expectedVersion: 1),
      ], decision: MemoryReviewDecision.confirm);
      expect(
        (await store.list(reviewStatus: MemoryReviewStatus.confirmed))
            .map((m) => m.id),
        [a.memoryId],
      );
      expect(
        (await store.list(reviewStatus: MemoryReviewStatus.pending))
            .map((m) => m.id),
        [b.memoryId],
      );

      // While paused, confirm is rejected, whereas discard is allowed and bumps epoch.
      await store.setPaused(true);
      final epochWhenPaused = await store.epoch();
      await expectLater(
        store.reviewBatch([
          (id: b.memoryId, expectedVersion: 2),
        ], decision: MemoryReviewDecision.confirm),
        throwsA(
          isA<MemoryPersistenceFailure>().having(
            (f) => f.code,
            'code',
            MemoryPersistenceFailureCode.paused,
          ),
        ),
      );
      await store.reviewBatch(
        [(id: b.memoryId, expectedVersion: 2)],
        decision: MemoryReviewDecision.discard,
        expectedEpoch: epochWhenPaused,
      );
      expect(
        await store.list(reviewStatus: MemoryReviewStatus.pending),
        isEmpty,
      );
      expect(await store.epoch(), epochWhenPaused + 1);
    });
  });
}
