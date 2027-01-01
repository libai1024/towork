import 'dart:convert';

import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/chat/live_chat_view_model.dart';
import 'package:towork/app/chat/recall_results.dart';
import 'package:towork/domain/settings/model_settings_service.dart';

import '../support/free/fake_model_gateway.dart';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/agent/tools/local_recall_tool.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/data/local/memory_persistence.dart';
import 'package:towork/data/local/recall_reader.dart';
import 'package:towork/data/local/recall_turn.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/chat/recall.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

import '../support/free/history_seed.dart';
import '../support/free/recall_questions.dart';

void main() {
  late AppDatabase db;
  late LocalRecallTool tool;
  late ChatPersistence chat;
  late SqliteWorkspaceCommandStore store;
  late SqliteMemoryPersistence memory;
  final now = DateTime(2026, 12, 29, 10);
  final sources = <String, String>{};
  Future<void> completed(String id, String title, DateTime date) async {
    final commands = SqliteWorkspaceCommandStore(db, clock: () => date);
    await commands.execute(
      WorkspaceCommand(
        operationId: 'add_$id',
        actions: [
          seedMutation(WorkspaceEntityKind.todo, id, {'title': title}),
        ],
      ),
    );
    await commands.execute(
      WorkspaceCommand(
        operationId: 'finish_$id',
        actions: [
          seedMutation(WorkspaceEntityKind.todo, id, {
            'status': 'done',
          }, version: 1),
        ],
      ),
    );
  }

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    chat = ChatPersistence(db, clock: () => now);
    store = SqliteWorkspaceCommandStore(db, clock: () => now);
    memory = SqliteMemoryPersistence(db, clock: () => now);
    tool = LocalRecallTool(SqliteRecallReader(db));
    await completed('rent_oct', '交房租', DateTime(2026, 10, 1, 12));
    await completed('rent_nov', '交房租', DateTime(2026, 11, 1, 12));
    await completed('exam_oct', '体检', DateTime(2026, 10, 8, 16));
    await completed('exam_nov', '体检', DateTime(2026, 11, 5, 17));
    await store.undo('finish_exam_nov', operationId: 'undo_exam');
    sources['coffee'] = (await memory.remember(
      content: '咖啡喝美式，不加糖',
      kindId: 'preference',
    )).memoryId;
    sources['allergy'] = (await memory.remember(
      content: '对花生过敏',
      kindId: 'fact',
    )).memoryId;
    await SqliteReportStore(db).create(
      ReportDocument(
        id: 'month_nov',
        kind: ReportPeriodKind.monthly,
        startAt: DateTime.utc(2026, 11).microsecondsSinceEpoch,
        endAt: DateTime.utc(2026, 12).microsecondsSinceEpoch,
        timezone: 'UTC',
        metrics: const ReportMetrics(
          created: 4,
          completed: 2,
          cancelledInWindow: 0,
          openAtEnd: 2,
          overdueAtEnd: 1,
          completion: ReportRate(numerator: 2, denominator: 3, label: 'test'),
          byCategory: [],
          dataRowsCreated: 0,
          dataRowsTotal: 0,
          nickname: 'test',
        ),
        status: ReportDocumentStatus.snapshotReady,
        snapshotId: '',
        createdAt: 0,
        updatedAt: 0,
      ),
    );
  });
  tearDown(() async => db.close());

  test('固定题集分流，查询范围和来源必须合法', () async {
    for (final q in recallQuestions) {
      final intent = LocalRecallTool.route(q.text, now);
      expect(intent.intent.name, q.intent, reason: q.text);
      final rows = await tool(intent);
      expect(rows.map((e) => e.id), [
        if (q.source != null) sources[q.source] ?? q.source,
      ], reason: '${q.text} · ${intent.query}');
      if (q.source == 'exam_oct') {
        expect(rows.single.date, DateTime(2026, 10, 8, 16));
      }
      if (q.source == 'month_nov') expect(rows.single.completed, 2);
      expect(await tool.verify(intent, ['completion/fake/1']), isEmpty);
    }
    for (final limit in [-1, 0, 6]) {
      expect(
        () => RecallQuery(RecallIntent.memory, query: '咖啡', limit: limit),
        throwsFormatException,
      );
    }
    expect(
      () => RecallQuery(RecallIntent.period, from: now, before: now),
      throwsFormatException,
    );
    expect(
      () => RecallQuery(RecallIntent.completion, query: '词' * 81),
      throwsFormatException,
    );
  });

  test('同一问题文字、语音都在本机完成，未写入待办或记忆，重放只保存来源键', () async {
    final writes = (await db.select(db.workspaceOperations).get()).length;
    for (final voice in [true, false]) {
      for (final q in recallQuestions) {
        final request = LocalRecallTool.route(q.text, now);
        final session = await tryLocalRecall(
          chat,
          q.text,
          voice: voice,
          signal: ModelCancellation(),
        );
        if (!request.local) {
          expect(session, isNull);
          continue;
        }
        final turn = (await chat.load()).turns.singleWhere(
          (t) => t.sessionId == session,
        );
        expect(turn.run.status, AgentRunStatus.succeeded);
        expect(turn.run.usage, isEmpty);
        expect(turn.run.receipts, isEmpty);
        final restored = AgentRun.fromJson(turn.run.toJson());
        expect(restored.recallKeys, turn.run.recallKeys);
        final rows = await tool.verify(request, restored.recallKeys!);
        expect(rows.map((e) => e.id), [
          if (q.source != null) sources[q.source] ?? q.source,
        ], reason: q.text);
        expect(jsonEncode(restored.toJson()), isNot(contains('美式')));
      }
    }
    expect((await db.select(db.workspaceOperations).get()).length, writes);
    expect(await memory.list(), hasLength(2));
  });

  test('没有模型凭据且外发被拒，语音与文字对话在本机返回来源。重开后删除使卡片失效', () async {
    final gateway = FakeKimiGateway();
    final settings = ModelSettingsService(db, FakeKeyVault(), gateway);
    var authorizations = 0;
    final runtime = LocalChatRuntime(
      db,
      settings,
      await chat.load(),
      await db.readConfiguration(),
      authorizeInput: (origin, provider) async {
        authorizations++;
        throw StateError('拒绝外发');
      },
    );
    String? current;
    final todos = LocalTodoProjection();
    final vm = LiveChatViewModel(
      runtime: runtime,
      todos: todos,
      currentSession: () => current,
      selectSession: (value) => current = value,
    );
    try {
      final count = (await db.select(db.workspaceOperations).get()).length;
      for (final voice in [false, true]) {
        expect(
          await vm.sendPersisted(
            '我上次什么时候体检的',
            model: 'offline',
            fromVoice: voice,
          ),
          isTrue,
        );
        expect(current, isNotNull);
        final run = runtime.projection.data.turns.last.run;
        expect(
          (await resolveRecall(runtime, run.id)).evidence.single.id,
          'exam_oct',
        );
      }
      expect(authorizations, 0);
      expect(gateway.calls, 0);
      expect((await db.select(db.workspaceOperations).get()).length, count);
      final first = (await ChatPersistence(db).load()).turns.first;
      await store.execute(
        WorkspaceCommand(
          operationId: 'delete_exam',
          actions: [
            WorkspaceMutation(
              actionId: 'remove',
              kind: WorkspaceEntityKind.todo,
              entityId: 'exam_oct',
              mutation: WorkspaceMutationKind.delete,
              expectedVersion: 2,
            ),
          ],
        ),
      );
      final changed = await resolveRecall(runtime, first.run.id);
      expect(changed.missing, isTrue);
      expect(changed.evidence, isEmpty);
      final next = await chat.prepare(
        inputId: 'other_dialog',
        content: '早上好',
        sessionId: current,
        profile: ModelProfile(model: 'test'),
        agentEnabled: false,
      );
      expect(jsonEncode(next.run.history), isNot(contains('我上次什么时候体检的')));
    } finally {
      vm.dispose();
      todos.dispose();
      await runtime.dispose();
      runtime.projection.dispose();
    }
  });

  test('撤销后不替换为更早的完成，暂停和清除后旧卡不再显示摘录', () async {
    final request = LocalRecallTool.route('上次交房租是哪天', now);
    final keys = (await tool(request)).map((e) => e.key).toList();
    expect(keys, hasLength(1));
    await store.undo('finish_rent_nov', operationId: 'undo_rent');
    expect(await tool.verify(request, keys), isEmpty);
    expect((await tool(request)).single.id, 'rent_oct');
    final pref = LocalRecallTool.route('我喜欢什么咖啡？', now);
    final prior = (await tool(pref)).single.key;
    await memory.setPaused(true);
    expect(await tool.verify(pref, [prior]), isEmpty);
    await memory.setPaused(false);
    await memory.clearAll();
    expect(await tool.verify(pref, [prior]), isEmpty);
  });
}
