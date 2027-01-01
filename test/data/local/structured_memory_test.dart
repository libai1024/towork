import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/agent/agent_runner.dart';
import 'package:towork/data/local/agent_run_store.dart';
import 'package:towork/data/local/agent_tool_executor.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/data/local/local_text_search.dart';
import 'package:towork/data/local/memory_persistence.dart';
import 'package:towork/data/local/memory_prompt_assembler.dart';
import 'package:towork/data/local/todo_rhythm_digest.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/memory/memory_retriever.dart';
import 'package:towork/domain/repositories/memory_persistence.dart';

void main() {
  final now = DateTime.utc(2027, 1, 1, 12);
  late AppDatabase db;
  const revised = '每天早上9点开始工作';
  late SqliteMemoryPersistence memory;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    memory = SqliteMemoryPersistence(db, clock: () => now);
  });
  tearDown(() => db.close());

  Future<void> todos({
    required int count,
    required DateTime due,
    DateTime? completed,
  }) async {
    for (var i = 0; i < count; i++) {
      final status = completed == null ? 'pending' : 'done';
      final created = (completed ?? now).subtract(const Duration(days: 1));
      await db
          .into(db.workTodos)
          .insert(
            WorkTodosCompanion.insert(
              id: 'test_$i',
              version: 1,
              status: status,
              dueAt: Value(due),
              sortOrder: i,
              payload: jsonEncode({
                'title': '任务 $i',
                'status': status,
                'due_at': due.toIso8601String(),
                'completed_at': completed?.toIso8601String(),
              }),
              createdAt: created.microsecondsSinceEpoch,
              updatedAt: now.microsecondsSinceEpoch,
            ),
          );
    }
  }

  test('three future deadlines do not trigger an overdue digest', () async {
    final due = now.add(const Duration(days: 1));
    await todos(count: 3, due: due);
    final raw = await db
        .customSelect('SELECT due_at FROM work_todos LIMIT 1')
        .getSingle();
    expect(raw.read<int>('due_at'), due.millisecondsSinceEpoch ~/ 1000);
    expect(await buildTodoRhythmDigest(db, now), isNull);
  });

  test('evening deadlines stay in the evening slot', () async {
    final evening = DateTime.utc(2026, 12, 30, 20);
    await todos(count: 5, due: evening, completed: evening);
    expect(await buildTodoRhythmDigest(db, now), contains('晚间'));
  });

  test(
    'editing five old completed tasks does not mean completing them today',
    () async {
      final old = now.subtract(const Duration(days: 50));
      await todos(count: 5, due: old, completed: old);
      expect(await buildTodoRhythmDigest(db, now), isNull);
    },
  );

  test('correcting the hour must replace the previous rule', () async {
    Future<MemoryPersistenceWrite> save(String rule) => memory.remember(
      content: rule,
      kindId: 'rhythm',
      topicKey: 'rhythm.start',
      source: MemoryPersistSource.ai,
    );
    Future<void> confirm(MemoryPersistenceWrite r) => memory.reviewBatch([
      (id: r.memoryId, expectedVersion: r.version),
    ], decision: MemoryReviewDecision.confirm);
    await confirm(await save('每天早上8点开始工作'));
    final result = await save('每天早上9点开始工作');
    expect(result.deduplicated, isFalse);
    expect(
      (await memory.list(reviewStatus: MemoryReviewStatus.confirmed))
          .single
          .content,
      '每天早上8点开始工作',
    );
    await confirm(result);
    expect((await memory.list()).map((m) => m.content), ['每天早上9点开始工作']);
  });

  test(
    'moving a rule to an occupied topic never returns contradictory live rules',
    () async {
      await memory.remember(
        content: '上午只安排会议',
        kindId: 'rhythm',
        topicKey: 'rhythm.morning',
        pinned: true,
      );
      final extra = await memory.remember(
        content: '上午不安排会议',
        kindId: 'rhythm',
        pinned: true,
      );
      await memory.update(
        extra.memoryId,
        topicKey: 'rhythm.morning',
        expectedVersion: extra.version,
      );
      final active = await memory.list();
      expect(
        active
            .where((m) => m.topicKey == 'rhythm.morning')
            .map((m) => m.content),
        hasLength(1),
      );
    },
  );

  test('a write alone should not count as a recall', () async {
    for (var i = 0; i < 2; i++) {
      await memory.remember(
        content: '午休时间散步',
        kindId: 'preference',
        source: MemoryPersistSource.ai,
      );
    }
    final entry = (await memory.list()).single;
    expect(entry.useCount, 0);
    expect(entry.lastUsedAt, isNull);
  });

  test(
    'AI duplicates leave manual metadata and recall counts untouched',
    () async {
      final saved = await memory.remember(
        content: '预算上限 +5%',
        kindId: 'boundary',
        pinned: true,
        topicKey: 'budget.limit',
        aliases: ['成本'],
      );
      final result = await memory.remember(
        content: '预算上限 +5%！',
        kindId: 'fact',
        source: MemoryPersistSource.ai,
        expiresAt: now.add(const Duration(days: 1)),
        topicKey: 'budget.limit',
      );
      expect(result.deduplicated, isTrue);
      expect(result.memoryId, saved.memoryId);
      final kept = (await memory.list()).single;
      expect(kept.kindId, 'boundary');
      expect(kept.pinned, isTrue);
      expect(kept.aliases, ['成本']);
      expect(kept.expiresAt, isNull);
      expect(kept.version, 1);
      expect(kept.useCount, 0);
      final proposed = await memory.remember(
        content: '预算上限 -5%',
        kindId: 'boundary',
        source: MemoryPersistSource.ai,
        topicKey: 'budget.limit',
      );
      expect(proposed.deduplicated, isFalse);
      await memory.reviewBatch([
        (id: proposed.memoryId, expectedVersion: 1),
      ], decision: MemoryReviewDecision.confirm);
      expect((await memory.list()).single.content, '预算上限 -5%');
    },
  );

  test('supersession invalidates review, links and full-text results and makes history immutable', () async {
    final old = await memory.remember(
      content: '原来的旧词',
      kindId: 'alias',
      topicKey: 'alias.term',
      entities: [MemoryEntityRef.named(type: 'person', label: '王总')],
    );
    final index = LocalTextSearch(db);
    expect((await index.search('旧词')).hits.single.id, old.memoryId);
    final next = await memory.remember(
      content: '新词',
      kindId: 'alias',
      topicKey: 'alias.term',
    );
    expect(next.supersededId, old.memoryId);
    final prior = (await memory.list(includeSuperseded: true))
        .singleWhere((m) => m.id == old.memoryId);
    expect(prior.reviewStatus, MemoryReviewStatus.discarded);
    expect(prior.entities, isEmpty);
    expect(await memory.memoriesForEntity(labelQuery: '王总'), isEmpty);
    expect((await index.search('旧词')).hits, isEmpty);
    expect((await index.search('新词')).hits.single.id, next.memoryId);
    await expectLater(
      memory.update(prior.id, content: '写旧版', expectedVersion: prior.version),
      throwsA(isA<MemoryPersistenceFailure>()),
    );
    await expectLater(
      memory.delete(prior.id, expectedVersion: prior.version),
      throwsA(isA<MemoryPersistenceFailure>()),
    );
  });

  test('an intervening edit makes the proposed correction stale', () async {
    final old = await memory.remember(content: '早上开会', kindId: 'fact');
    final pending = await memory.remember(
      content: '下午开会',
      kindId: 'fact',
      source: MemoryPersistSource.ai,
      replaces: (id: old.memoryId, expectedVersion: 1),
    );
    await memory.update(old.memoryId, content: '已经取消');
    await expectLater(
      memory.reviewBatch([
        (id: pending.memoryId, expectedVersion: 1),
      ], decision: MemoryReviewDecision.confirm),
      throwsA(isA<MemoryPersistenceFailure>()),
    );
    expect(
      (await memory.list(reviewStatus: MemoryReviewStatus.confirmed))
          .single
          .content,
      '已经取消',
    );
  });

  for (final occupied in [true, false]) {
    test(
      'topic proposal cannot overwrite an intervening manual save (occupied: $occupied)',
      () async {
        Future<MemoryPersistenceWrite> save(
          String text,
          MemoryPersistSource source,
        ) => memory.remember(
          content: text,
          kindId: 'preference',
          topicKey: 'timing',
          source: source,
        );
        final existing = occupied
            ? await save('原计划', MemoryPersistSource.manual)
            : null;
        final proposal = await save('建议下午开始', MemoryPersistSource.ai);
        final pending = (await memory.list(
          reviewStatus: MemoryReviewStatus.pending,
        )).single;
        expect(pending.replaces?.id, existing?.memoryId);
        if (existing != null) {
          await memory.update(existing.memoryId, content: '不再安排');
        } else {
          await save('不再安排', MemoryPersistSource.manual);
        }
        await expectLater(
          memory.reviewBatch([
            (id: proposal.memoryId, expectedVersion: 1),
          ], decision: MemoryReviewDecision.confirm),
          throwsA(
            isA<MemoryPersistenceFailure>().having(
              (e) => e.code,
              'code',
              MemoryPersistenceFailureCode.versionConflict,
            ),
          ),
        );
        expect(
          (await memory.list(reviewStatus: MemoryReviewStatus.confirmed))
              .single
              .content,
          '不再安排',
        );
      },
    );
  }

  test('voice aliases, paused mode and single Han character', () async {
    final kept = await memory.remember(
      content: '我家有一只猫',
      kindId: 'fact',
      aliases: ['花花'],
    );
    await memory.remember(
      content: '私有词',
      kindId: 'alias',
      aliases: ['小花'],
      source: MemoryPersistSource.ai,
      pinned: true,
    );
    expect((await memory.search('猫')).single.id, kept.memoryId);
    expect(await memory.mergedSpeechVocabulary(['基础'], at: now), ['基础', '花花']);
    expect(
      (await memory.list()).firstWhere((m) => m.id == kept.memoryId).useCount,
      0,
    );
    await memory.assembleTurnMemory(db: db, userText: '猫', now: now);
    await memory.setPaused(true);
    expect(
      await memory.assembleTurnMemory(db: db, userText: '猫', now: now),
      isNull,
    );
    expect(await memory.mergedSpeechVocabulary(['基础'], at: now), ['基础']);
    expect(
      (await memory.list()).firstWhere((m) => m.id == kept.memoryId).useCount,
      1,
    );
  });

  test(
    'two pending rules for one slot cannot silently approve each other',
    () async {
      final versions = <MemoryVersionTarget>[];
      for (final text in ['明早出发', '明晚出发']) {
        final record = await memory.remember(
          content: text,
          kindId: 'fact',
          topicKey: 'trip',
          source: MemoryPersistSource.ai,
        );
        versions.add((id: record.memoryId, expectedVersion: 1));
      }
      await expectLater(
        memory.reviewBatch(versions, decision: MemoryReviewDecision.confirm),
        throwsA(isA<MemoryPersistenceFailure>()),
      );
      expect(
        await memory.list(reviewStatus: MemoryReviewStatus.pending),
        hasLength(2),
      );
    },
  );
  test('ranking is stable across all six input permutations', () async {
    final samples = <String, PersistedMemory>{};
    for (final entry in <String, String>{
      'A': 'alpha beta ${List.filled(35, "note").join(" ")}',
      'B': 'alpha',
      'C': 'gamma',
    }.entries) {
      final r = await memory.remember(
        content: entry.value,
        kindId: 'fact',
        aliases: entry.key == 'B' ? ['alpha'] : [],
      );
      samples[entry.key] = (await memory.list()).firstWhere(
        (m) => m.id == r.memoryId,
      );
    }
    final first = <String>{};
    for (final order in ['ABC', 'ACB', 'BAC', 'BCA', 'CAB', 'CBA']) {
      final sorted = MemoryRetriever.rank(
        query: 'alpha beta gamma',
        candidates: [for (final n in order.split('')) samples[n]!],
        nowUtc: now,
        limit: 3,
      );
      String label(ScoredMemory hit) =>
          samples.keys.singleWhere((n) => samples[n]!.id == hit.memory.id);
      first.add(sorted.map(label).join());
      expect(sorted.map((h) => h.score).toSet(), hasLength(3));
    }
    expect(first.length, 1);
  });

  test(
    'a named table activates its pinned rule with zero keyword overlap',
    () async {
      await db
          .into(db.workDataTables)
          .insert(
            WorkDataTablesCompanion.insert(
              id: 'sales',
              version: 1,
              archived: false,
              schemaRevision: 1,
              payload: '{"name":"销售账本"}',
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      await memory.remember(
        content: '金额统一换算成欧元',
        kindId: 'procedure',
        pinned: true,
        scope: 'table:sales',
      );
      expect(
        await memory.resolveActiveScopes(db, '帮我规划销售账本'),
        contains('table:sales'),
      );
      expect(
        await memory.assembleTurnMemory(db: db, userText: '帮我规划销售账本', now: now),
        contains('金额统一换算成欧元'),
      );
      expect(
        await memory.assembleTurnMemory(db: db, userText: '欧元', now: now),
        isNull,
      );
    },
  );

  test(
    'only the latest pinned rule reaches both old and fresh conversations',
    () async {
      final chat = ChatPersistence(db, clock: () => now);
      final profile = ModelProfile(
        model: 'control',
        product: ProviderKind.kimiCode,
        revision: 1,
      );
      const old = '每天早上8点开始工作';
      await memory.remember(
        content: old,
        kindId: 'rhythm',
        topicKey: 'rhythm.start',
        pinned: true,
      );
      final first = await chat.prepare(
        inputId: 'input_first',
        content: '你好',
        profile: profile,
        agentEnabled: true,
      );
      final gateway = _Capture();
      final runner = AgentRunner(
        gateway: gateway,
        store: SqliteAgentRunStore(db),
        tools: SqliteAgentToolExecutor(db, clock: () => now),
      );
      Future<List<JsonObject>> send(AgentRun run) async {
        final result = await runner.resume(run.id, apiKey: 'synthetic');
        expect(result.status, AgentRunStatus.succeeded);
        return gateway.requests.last.messages;
      }

      final initialMessages = await send(first.run);
      expect(
        initialMessages
            .where((m) => m['role'] == 'tool')
            .single['content']
            .toString(),
        contains(old),
      );
      await memory.remember(
        content: revised,
        kindId: 'rhythm',
        topicKey: 'rhythm.start',
        pinned: true,
      );
      expect((await memory.list()).single.content, revised);
      final next = await chat.prepare(
        inputId: 'input_next',
        sessionId: first.sessionId,
        content: '帮我安排明天的计划',
        profile: profile,
        agentEnabled: true,
      );
      final fresh = await chat.prepare(
        inputId: 'input_fresh',
        content: '帮我安排明天的计划',
        profile: profile,
        agentEnabled: true,
      );
      List<String> blocks(List<JsonObject> messages) => [
        for (final msg in messages)
          if (msg['role'] == 'system' &&
              msg['content'].toString().contains('已记忆的用户信息'))
            msg['content'].toString(),
      ];
      final replay = await send(next.run);
      expect(jsonEncode(replay), isNot(contains(old)));
      expect(
        replay.where((m) => m.containsKey('tool_calls') || m['role'] == 'tool'),
        isEmpty,
      );
      expect(blocks(replay), [allOf(contains(revised), isNot(contains(old)))]);
      expect(blocks(await send(fresh.run)), [contains(revised)]);
    },
  );
}

class _Capture implements ModelGateway {
  final List<ModelRequest> requests = [];
  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    requests.add(request);
    if (requests.length == 1) {
      yield ModelCompleted(
        assistantMessage: {
          'role': 'assistant',
          'content': '',
          'tool_calls': [
            {
              'id': 'old_search',
              'type': 'function',
              'function': {'name': 'memory_search', 'arguments': '{}'},
            },
          ],
        },
        finishReason: 'tool_calls',
      );
      return;
    }
    yield ModelCompleted(
      assistantMessage: {'role': 'assistant', 'content': '你好！'},
      finishReason: 'stop',
    );
  }
}
