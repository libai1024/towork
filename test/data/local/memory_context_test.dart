import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/data/local/memory_persistence.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/repositories/memory_persistence.dart';

void main() {
  late Directory dir;
  late AppDatabase db;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('towork-memory-ctx-');
    db = AppDatabase.background(File('${dir.path}/db.sqlite'));
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  final profile = ModelProfile(
    model: 'ctx-fixture',
    product: ProviderKind.kimiCode,
    revision: 1,
  );

  test(
    'agent turns inject keyword-matched memories; others stay clean',
    () async {
      final persistence = SqliteMemoryPersistence(db);
      await persistence.remember(content: '用户偏好拿铁不加糖', kindId: 'preference');
      await persistence.remember(content: '用户每周三健身', kindId: 'event');
      final chat = ChatPersistence(db);

      final matched = await chat.prepare(
        inputId: 'input_match',
        content: '按我的拿铁习惯建个提醒',
        profile: profile,
        agentEnabled: true,
      );
      final matchedHistory = matched.run.history;
      final memoryMessage = matchedHistory
          .where(
            (m) =>
                m['role'] == 'system' &&
                (m['content']! as String).contains('已记忆的用户信息'),
          )
          .toList();
      expect(memoryMessage, hasLength(1));
      final injected = memoryMessage.single['content']! as String;
      expect(injected, contains('用户偏好拿铁不加糖'));
      expect(injected, contains('不代表当前事实'));
      // 无关关键词不注入。
      final other = await chat.prepare(
        inputId: 'input_other',
        content: '帮我整理明天的高铁票信息',
        profile: profile,
        agentEnabled: true,
      );
      expect(
        other.run.history.where(
          (m) =>
              m['role'] == 'system' &&
              (m['content']! as String).contains('已记忆的用户信息'),
        ),
        isEmpty,
      );
      // 纯对话轮不注入。
      final chatOnly = await chat.prepare(
        inputId: 'input_chat',
        content: '聊聊拿铁',
        profile: profile,
        agentEnabled: false,
      );
      expect(
        chatOnly.run.history.where(
          (m) =>
              m['role'] == 'system' &&
              (m['content']! as String).contains('已记忆的用户信息'),
        ),
        isEmpty,
      );
    },
  );

  test('同一对话只带本轮命中的记忆，删除后不重发旧的检索片段', () async {
    final persistence = SqliteMemoryPersistence(db);
    final write = await persistence.remember(
      content: '拿铁要加两份燕麦奶',
      kindId: 'preference',
    );
    final chat = ChatPersistence(db);
    final turn = await chat.prepare(
      inputId: 'input_remember',
      content: '我的拿铁习惯',
      profile: profile,
      agentEnabled: true,
    );
    List<Object?> injected(List<JsonObject> messages) => [
      for (final m in messages)
        if (m['role'] == 'system' && m['content'].toString().contains('两份燕麦奶'))
          m['content'],
    ];
    expect(injected(turn.run.history), hasLength(1));
    final repeated = await chat.prepare(
      inputId: 'input_again',
      content: '我喝哪种拿铁',
      sessionId: turn.sessionId,
      profile: profile,
      agentEnabled: true,
    );
    expect(injected(repeated.run.history), hasLength(1));
    await persistence.delete(write.memoryId);
    final after = await chat.prepare(
      inputId: 'input_forget',
      content: '我的拿铁偏好',
      sessionId: turn.sessionId,
      profile: profile,
      agentEnabled: true,
    );
    expect(injected(after.run.history), isEmpty);
    expect(after.run.history.where((m) => m['role'] == 'user'), hasLength(3));
    expect(injected((await chat.load()).turns.first.run.history), hasLength(1));
  });

  test(
    'paused memory does not break conversation; deleted stays unsearched',
    () async {
      final persistence = SqliteMemoryPersistence(db);
      final write = await persistence.remember(content: '机密偏好', kindId: 'fact');
      await persistence.setPaused(true);
      final chat = ChatPersistence(db);
      final turn = await chat.prepare(
        inputId: 'input_paused',
        content: '还记得我的机密偏好吗',
        profile: profile,
        agentEnabled: true,
      );
      expect(turn.run.status.name, isNot('failed'));
      // 读取不受暂停影响，但删除后的内容不可检索。
      await persistence.setPaused(false);
      await persistence.delete(write.memoryId);
      final after = await chat.prepare(
        inputId: 'input_deleted',
        content: '机密偏好',
        profile: profile,
        agentEnabled: true,
      );
      expect(
        after.run.history.where(
          (m) =>
              m['role'] == 'system' &&
              (m['content']! as String).contains('已记忆的用户信息'),
        ),
        isEmpty,
      );
    },
  );

  test('prompt injection excludes pending, expired, discarded and deleted-source memories', () async {
    final now = DateTime.utc(2026, 12, 29, 10);
    final persistence = SqliteMemoryPersistence(db, clock: () => now);
    final chat = ChatPersistence(db, clock: () => now);

    await db
        .into(db.chatConversations)
        .insert(
          ChatConversationsCompanion.insert(
            id: 'conv_dead',
            title: '已删会话',
            revision: 1,
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    final deadSource = await persistence.remember(
      content: '季度预算评审依赖已删除会话',
      kindId: 'fact',
      sourceSessionId: 'conv_dead',
    );
    await (db.update(db.chatConversations)
          ..where((c) => c.id.equals('conv_dead')))
        .write(const ChatConversationsCompanion(deletedAt: Value(1000)));
    expect(
      (await persistence.resolveSource(deadSource.memoryId)).available,
      isFalse,
    );

    final pending = await persistence.remember(
      content: '季度预算评审改到周四下午',
      kindId: 'event',
      source: MemoryPersistSource.ai,
    );
    final toDiscard = await persistence.remember(
      content: '季度预算评审需要打印纸质版',
      kindId: 'preference',
      source: MemoryPersistSource.ai,
    );
    await persistence.reviewBatch([
      (id: toDiscard.memoryId, expectedVersion: 1),
    ], decision: MemoryReviewDecision.discard);
    await persistence.remember(
      content: '季度预算评审临时密码已过期',
      kindId: 'fact',
      expiresAt: now.subtract(const Duration(minutes: 1)),
    );
    await persistence.remember(
      content: '季度预算评审材料提前一天发王总',
      kindId: 'preference',
    );

    String? memorySystemPrompt(List<JsonObject> history) => history
        .where(
          (m) =>
              m['role'] == 'system' &&
              (m['content']! as String).contains('已记忆的用户信息'),
        )
        .map((m) => m['content']! as String)
        .firstOrNull;

    final beforeConfirm = await chat.prepare(
      inputId: 'turn_budget_1',
      content: '帮我准备季度预算评审',
      profile: profile,
      agentEnabled: true,
    );
    final injectedBefore = memorySystemPrompt(beforeConfirm.run.history);
    expect(injectedBefore, isNotNull);
    expect(injectedBefore, contains('季度预算评审材料提前一天发王总'));
    expect(injectedBefore, isNot(contains('改到周四下午')));
    expect(injectedBefore, isNot(contains('打印纸质版')));
    expect(injectedBefore, isNot(contains('临时密码已过期')));
    expect(injectedBefore, isNot(contains('依赖已删除会话')));

    await persistence.reviewBatch([
      (id: pending.memoryId, expectedVersion: 1),
    ], decision: MemoryReviewDecision.confirm);
    final afterConfirm = await chat.prepare(
      inputId: 'turn_budget_2',
      content: '帮我准备季度预算评审',
      profile: profile,
      agentEnabled: true,
    );
    final injectedAfter = memorySystemPrompt(afterConfirm.run.history);
    expect(injectedAfter, contains('季度预算评审材料提前一天发王总'));
    expect(injectedAfter, contains('季度预算评审改到周四下午'));
    expect(injectedAfter, isNot(contains('打印纸质版')));
  });
}
