import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/agent/agent_runner.dart';
import 'package:towork/data/local/agent_run_store.dart';
import 'package:towork/data/local/agent_tool_executor.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/data/local/local_text_search.dart';
import 'package:towork/data/local/memory_persistence.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/repositories/memory_persistence.dart';

import '../support/free/scripted_business_model.dart';

void main() {
  late Directory dir;
  late AppDatabase db, peer;
  late SqliteMemoryPersistence memory;
  var nextInput = 0;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('towork-memory-epoch-');
    final file = File('${dir.path}/work.sqlite');
    db = AppDatabase.background(file);
    peer = AppDatabase.background(file);
    memory = SqliteMemoryPersistence(peer);
  });
  tearDown(() async {
    await peer.close();
    await db.close();
    await dir.delete(recursive: true);
  });

  const create = {'content': 'old synthetic completion', 'kind': 'preference'};
  Future<_DelayedGateway> completeAfter(
    Future<void> Function() change, {
    String tool = 'memory_create',
    JsonObject args = create,
    bool legacy = false,
  }) async {
    final gateway = _DelayedGateway(businessCall('write', tool, args));
    final turn = await ChatPersistence(db).prepare(
      inputId: 'memory_${++nextInput}',
      content: '请记录测试偏好',
      profile: ModelProfile(model: 'memory-fixture'),
      agentEnabled: true,
    );
    if (legacy) {
      final oldPayload = turn.run.toJson()..remove('memory_write_epoch');
      await db.customStatement(
        'UPDATE agent_run_rows SET payload = ? WHERE id = ?',
        [jsonEncode(oldPayload), turn.run.id],
      );
    }
    final pending = AgentRunner(
      gateway: gateway,
      store: SqliteAgentRunStore(db),
      tools: SqliteAgentToolExecutor(db),
    ).resume(turn.run.id, apiKey: 'offline-test');
    await gateway.started.future.timeout(const Duration(seconds: 5));
    try {
      await change();
    } finally {
      gateway.release.complete();
      expect((await pending).status, AgentRunStatus.succeeded);
    }
    return gateway;
  }

  test(
    'pause and resume on a peer connection does not accept an older create',
    () async {
      final gateway = await completeAfter(() async {
        await memory.setPaused(true);
        await memory.setPaused(false);
      });
      expect(gateway.result, {'error': 'memory_epoch_changed'});
      expect(await memory.list(), isEmpty);

      final fresh = await completeAfter(() async {});
      expect(fresh.result['memory_id'], isNotEmpty);
      expect((await memory.list()).single.content, create['content']);
    },
  );

  test(
    'clear on a peer connection cannot be undone by a delayed create',
    () async {
      await memory.remember(
        content: 'original synthetic record',
        kindId: 'fact',
      );
      final gateway = await completeAfter(memory.clearAll);
      expect(gateway.result, {'error': 'memory_epoch_changed'});
      expect(await memory.list(), isEmpty);
      expect(
        (await memory.list(includeDeleted: true)).single.isDeleted,
        isTrue,
      );
    },
  );

  test(
    'a turn started while paused stays unable to write after resume',
    () async {
      await memory.setPaused(true);
      final gateway = await completeAfter(() => memory.setPaused(false));
      expect(gateway.result, {'error': 'memory_epoch_changed'});
      expect(await memory.list(), isEmpty);
    },
  );

  test('legacy queued runs load but have no write authority', () async {
    final gateway = await completeAfter(() async {}, legacy: true);
    expect(gateway.result, {'error': 'memory_epoch_changed'});
    expect(await memory.list(), isEmpty);
  });

  test(
    'one deletion revokes an in-flight create without affecting other entries',
    () async {
      final removed = await memory.remember(content: 'removed', kindId: 'fact');
      await memory.remember(content: 'unrelated', kindId: 'fact');
      final gateway = await completeAfter(
        () => memory.delete(removed.memoryId),
      );
      expect(gateway.result, {'error': 'memory_epoch_changed'});
      expect((await memory.list()).single.content, 'unrelated');
    },
  );

  test(
    'pause and resume vetoes a delayed update even if item version matches',
    () async {
      final record = await memory.remember(
        content: 'original content',
        kindId: 'fact',
      );
      final gateway = await completeAfter(
        () async {
          await memory.setPaused(true);
          await memory.setPaused(false);
        },
        tool: 'memory_update',
        args: {
          'id': record.memoryId,
          'expected_version': 1,
          'content': 'late edit',
        },
      );
      expect(gateway.result, {'error': 'memory_epoch_changed'});
      final stored = (await memory.list()).single;
      expect(stored.content, 'original content');
      expect(stored.version, 1);
    },
  );

  test('discarding a candidate or deleting source conversation + index rebuild blocks late extraction with entities', () async {
    final candidate = await memory.remember(
      content: '待审候选：华北项目归档走双签',
      kindId: 'fact',
      source: MemoryPersistSource.ai,
      entities: const [
        MemoryEntityRef(type: 'project', id: 'north_team', label: '华北项目'),
      ],
    );
    final afterDiscard = await completeAfter(
      () async {
        await memory.reviewBatch([
          (id: candidate.memoryId, expectedVersion: 1),
        ], decision: MemoryReviewDecision.discard);
        await LocalTextSearch(peer).rebuild();
      },
      args: {
        'content': '迟到提取：华北项目周四汇报',
        'kind': 'event',
        'occurred_at': '2026-12-20',
        'entities': [
          {'type': 'project', 'label': '华北项目'},
        ],
      },
    );
    expect(afterDiscard.result, {'error': 'memory_epoch_changed'});
    expect(await memory.list(), isEmpty);
    expect(await memory.memoriesForEntity(labelQuery: '华北项目'), isEmpty);
    expect(await memory.search('华北项目'), isEmpty);

    // Deleting the authoring conversation while extraction is in flight rejects the write.
    String? activeSessionId;
    final gateway = _DelayedGateway(
      businessCall('write', 'memory_create', {
        'content': '会话已删除的提取内容',
        'kind': 'fact',
        'entities': [
          {'type': 'person', 'label': '王总'},
        ],
      }),
    );
    final turn = await ChatPersistence(db).prepare(
      inputId: 'memory_deleted_conv',
      content: '记录王总负责合同审批',
      profile: ModelProfile(model: 'memory-fixture'),
      agentEnabled: true,
    );
    activeSessionId = turn.sessionId;
    final pending = AgentRunner(
      gateway: gateway,
      store: SqliteAgentRunStore(db),
      tools: SqliteAgentToolExecutor(db),
    ).resume(turn.run.id, apiKey: 'offline-test');
    await gateway.started.future.timeout(const Duration(seconds: 5));
    await (peer.update(peer.chatConversations)
          ..where((c) => c.id.equals(activeSessionId!)))
        .write(const ChatConversationsCompanion(deletedAt: Value(999999)));
    gateway.release.complete();
    expect((await pending).status, AgentRunStatus.succeeded);
    expect(gateway.result, {'error': 'invalid_content'});
    await LocalTextSearch(peer).rebuild();
    expect(await memory.list(), isEmpty);
    expect(await memory.memoriesForEntity(labelQuery: '王总'), isEmpty);
  });
}

class _DelayedGateway implements ModelGateway {
  _DelayedGateway(this.call);
  final JsonObject call;
  final started = Completer<void>();
  final release = Completer<void>();
  late JsonObject result;

  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    expect(jsonEncode(request.messages), isNot(contains('memory_write_epoch')));
    if (!started.isCompleted) {
      started.complete();
      await release.future;
      yield businessCalls([call]);
    } else {
      final wire = request.messages.lastWhere((m) => m['role'] == 'tool');
      result = (jsonDecode(wire['content']! as String) as Map)
          .cast<String, Object?>();
      yield ModelCompleted(
        assistantMessage: {'role': 'assistant', 'content': '本地测试完成。'},
        finishReason: 'stop',
      );
    }
  }
}
