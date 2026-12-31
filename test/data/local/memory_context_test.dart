import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/data/local/memory_persistence.dart';
import 'package:towork/domain/ai/model_gateway.dart';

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

  test('Tier-0 pinned & rhythm rules recall with zero keyword overlap, ASR aliases merge, and Todo rhythm digest activates at threshold', () async {
    final persistence = SqliteMemoryPersistence(db);
    // 1. Pinned standing rule + unpinned rhythm rule + unrelated ordinary preference.
    final pinnedWrite = await persistence.remember(
      content: '工作日上午 10:00 前专注写代码，不安排会议',
      kindId: 'rhythm',
      topicKey: 'rhythm.morning_floor',
      pinned: true,
    );
    await persistence.remember(
      content: '周报相关任务统一归入「工作/周报」分类',
      kindId: 'routing',
      topicKey: 'routing.weekly_report',
    );
    await persistence.remember(content: '用户偏好拿铁不加糖', kindId: 'preference');
    // 2. ASR proper-noun alias memory bridged to speech vocabulary.
    await persistence.remember(
      content: 'PCB 打样供应商是嘉立创',
      kindId: 'alias',
      aliases: const ['嘉立创', 'JLC'],
    );

    // Seed 6 completed todos in trailing 30 days so rhythm digest crosses gate.
    final nowMicros = DateTime.now().toUtc().microsecondsSinceEpoch;
    for (var i = 0; i < 6; i++) {
      await db
          .into(db.workTodos)
          .insert(
            WorkTodosCompanion.insert(
              id: 'done_$i',
              version: 1,
              status: 'done',
              sortOrder: i,
              payload: jsonEncode({'title': '历史完成任务 $i', 'status': 'done'}),
              createdAt: nowMicros - 3600 * 1000000,
              updatedAt: nowMicros - 1800 * 1000000,
            ),
          );
    }

    final chat = ChatPersistence(db);
    // Zero keyword overlap with "会议", "代码", or "周报", yet planning intent triggers Tier-0 + Tier-2!
    final planned = await chat.prepare(
      inputId: 'input_plan_tomorrow',
      content: '帮我安排明天的待办日程',
      profile: profile,
      agentEnabled: true,
      voice: true,
    );

    final systemContents = [
      for (final m in planned.run.history)
        if (m['role'] == 'system') m['content']! as String,
    ];
    final turnBlock = systemContents.singleWhere((s) => s.startsWith('【当前情况】'));
    expect(turnBlock, contains('常用词'));
    expect(turnBlock, contains('嘉立创'));
    expect(turnBlock, contains('JLC'));

    final memBlock = systemContents.singleWhere((s) => s.contains('已记忆的用户信息'));
    expect(memBlock, contains('[常驻规则] 工作日上午 10:00 前专注写代码，不安排会议'));
    expect(memBlock, contains('[常驻规则] 周报相关任务统一归入「工作/周报」分类'));
    expect(memBlock, contains('本地待办执行节律'));
    expect(memBlock, contains('近 30 天已完成 6 条'));
    // Unpinned coffee preference still stays out of unrelated planning context!
    expect(memBlock, isNot(contains('拿铁')));

    // Purposeful recall incremented ACT-R useCount!
    final refreshed = (await persistence.list()).firstWhere(
      (m) => m.id == pinnedWrite.memoryId,
    );
    expect(refreshed.useCount, 1);
    expect(refreshed.lastUsedAt, isNotNull);
  });
}
