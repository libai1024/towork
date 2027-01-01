import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/attachment_store.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/platform/local_image_adapter.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/context_window.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/attachments/local_image.dart';
import 'package:towork/domain/chat/chat_question.dart';
import 'package:towork/domain/models/chat.dart';
import 'package:towork/domain/settings/model_settings.dart';
import 'package:towork/domain/settings/model_settings_service.dart';

import '../support/free/business_agent_fixture.dart';
import '../support/free/fake_model_gateway.dart';
import '../support/free/image_fixture.dart';
import '../support/free/scripted_business_model.dart';

class _Model implements ModelGateway {
  final requests = <ModelRequest>[];
  final calls = <JsonObject>[];
  Set<Object?> get tools => requests.first.tools
      .map((tool) => (tool['function'] as Map)['name'])
      .toSet();

  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    requests.add(request);
    if (requests.length == 1) {
      yield businessCalls(calls);
    } else {
      yield ModelCompleted(
        assistantMessage: {'role': 'assistant', 'content': '完成核对'},
        finishReason: 'stop',
      );
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late AppDatabase db;
  late SqliteWorkspaceCommandStore workspace;
  late LocalChatRuntime runtime;
  late _Model model;
  late ModelRuntimeCredential credential;
  late ImageAttachment photo;
  late AttachmentStore images;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('towork-direct-picture');
    db = AppDatabase(NativeDatabase.memory());
    workspace = SqliteWorkspaceCommandStore(db);
    await workspace.execute(businessAgentFixture());
    images = AttachmentStore(db, dir, FlutterImagePreparer());
    photo = await images.importForChat(
      SelectedImage('票据.png', await syntheticImage()),
    );
    model = _Model();
    final settings = ModelSettingsService(db, FakeKeyVault(), model);
    await settings.save(
      profile: ModelProfile(
        model: 'vision-fixture',
        product: ProviderKind.kimiCode,
      ),
      expectedVersion: 0,
      newKey: 'synthetic-key',
    );
    credential = await settings.runtimeCredential();
    runtime = LocalChatRuntime(
      db,
      settings,
      await ChatPersistence(db).load(),
      credential.configuration,
      attachments: () async => images,
    );
  });
  tearDown(() async {
    await runtime.dispose();
    runtime.projection.dispose();
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<AgentRun> run(
    List<JsonObject> calls, {
    String policy = 'auto',
    bool agent = true,
  }) async {
    final prefs = SqliteAppPreferencesStore(db);
    await prefs.update({
      'permission': policy,
    }, expectedVersion: (await prefs.loadOrCreate()).version);
    model.calls.addAll(calls);
    final turn = await runtime.persistence.prepare(
      inputId: photo.inputId,
      attachmentId: photo.id,
      content: '把票据上的事项列为待办',
      profile: credential.configuration.profile,
      agentEnabled: agent,
    );
    return runtime.runner(agent).resume(turn.run.id, apiKey: credential.secret);
  }

  Future<AgentRun> decide(
    AgentRun pending, {
    bool reject = false,
    List<String>? selected,
  }) => runtime
      .runner(true)
      .resume(
        pending.id,
        apiKey: credential.secret,
        approval: AgentApproval(
          runRevision: pending.revision,
          proposalId: pending.proposal!['id']! as String,
          digest: pending.proposal!['digest']! as String,
          selectedToolCallIds: selected,
          reject: reject,
        ),
      );

  final first = businessCall('check', 'todo_create', {'title': '核对票据 88.50'});
  final second = businessCall('record', 'todo_create', {'title': '收起原件'});
  for (final policy in ['askAll', 'askOnChange', 'auto']) {
    test('聊天图片只生成待办预览，$policy 下可部分确认、拒绝和撤销', () async {
      final preview = await run([first, second], policy: policy);
      expect(preview.status, AgentRunStatus.awaitingConfirmation);
      expect(preview.receipts, isEmpty);
      expect((await workspace.load()).todos, hasLength(1));
      expect(model.tools, {
        'todo_create',
        'calculate',
        'calendar_lookup',
        'show_question',
      });
      final prior = model.requests.single;
      expect(prior.messages.last['content'], isA<List<Object?>>());
      expect(jsonEncode(prior.messages), isNot(contains('项目账本')));
      expect(jsonEncode(prior.messages), isNot(contains('核对账本')));
      expect(preview.memoryWriteEpoch, isNull);
      final restored = await runtime.runs.read(preview.id);
      final partial = await decide(restored, selected: ['check']);
      expect(partial.status, AgentRunStatus.awaitingConfirmation);
      expect(partial.receipts, hasLength(1));
      final done = await decide(partial, reject: true);
      expect(done.status, AgentRunStatus.succeeded);
      expect(done.receipts, partial.receipts);
      expect(model.requests, hasLength(2));
      final todos = (await workspace.load()).todos;
      expect(todos, hasLength(2));
      final created = todos.singleWhere(
        (it) => it.data['source_message_id'] == photo.inputId,
      );
      expect(created.data['title'], '核对票据 88.50');
      expect(jsonEncode(done.toJson()), isNot(contains('base64')));
      await workspace.undoMany(done.receipts, operationId: 'undo-chat-image');
      expect((await workspace.load()).todos, hasLength(1));
      expect(await images.bytes(photo.id, original: true), isNotEmpty);
    });
  }

  for (final agent in [true, false]) {
    test('普通照片能澄清不确定内容，纯聊天模式不开放写入 agent=$agent', () async {
      final answer = await run([
        businessCall('ask', 'show_question', {
          'question': '票据日期是几号？',
          'options': ['12 月 20 日', '12 月 21 日'],
        }),
      ], agent: agent);
      expect(answer.status, AgentRunStatus.succeeded);
      expect(model.requests, hasLength(1));
      if (!agent) expect(model.tools, {'show_question'});
      final turn = (await runtime.persistence.load()).turns.single;
      final card = turn.messages.singleWhere(
        (m) => m.type == ChatMessageType.question,
      );
      expect(card.question!.question, '票据日期是几号？');
      expect(card.question!.options, ['12 月 20 日', '12 月 21 日']);
      expect(answer.receipts, isEmpty);
    });
  }

  Future<AgentRun> answerCard(
    JsonObject response, {
    bool agent = true,
    int? budget,
  }) async {
    final turn = (await runtime.persistence.load()).turns.last;
    final card = turn.messages.singleWhere(
      (m) => m.type == ChatMessageType.question,
    );
    model.requests.clear();
    model.calls
      ..clear()
      ..add(response);
    final chat = budget == null
        ? runtime.persistence
        : ChatPersistence(
            db,
            contextWindow: ContextWindow(tokenBudget: budget),
          );
    final next = await chat.prepare(
      inputId: ChatQuestion.answerInputId(card.id),
      content: card.question!.answerText([card.question!.options.first]),
      sessionId: turn.sessionId,
      replyToInputId: turn.inputId,
      profile: turn.run.profile,
      agentEnabled: agent,
    );
    return runtime.runner(agent).resume(next.run.id, apiKey: credential.secret);
  }

  final askDay = businessCall('ask', 'show_question', {
    'question': '票据日期是几号？',
    'options': ['12 月 20 日', '12 月 21 日'],
  });
  final askAction = businessCall('again', 'show_question', {
    'question': '哪件事要提醒？',
    'options': ['核对账单', '收好原件'],
  });

  test('连续问答在原图被挤出上下文后仍须预览', () async {
    await run([askDay]);
    final followup = await answerCard(askAction);
    expect(followup.status, AgentRunStatus.succeeded);
    final preview = await answerCard(first, budget: 21000);
    expect(preview.status, AgentRunStatus.awaitingConfirmation);
    expect(preview.memoryWriteEpoch, isNull);
    expect((await workspace.load()).todos, hasLength(1));
    final request = model.requests.single;
    expect(request.messages.where((m) => m['content'] is List), isEmpty);
    expect(model.tools, isNot(contains('todo_list')));
    expect(jsonEncode(request.messages), isNot(contains('核对账本')));
    final done = await decide(preview);
    expect(done.status, AgentRunStatus.succeeded);
    expect((await workspace.load()).todos, hasLength(2));
  });

  test('聊天模式下回答图片问题仍然只有澄清工具', () async {
    await run([askDay], agent: false);
    final result = await answerCard(first, agent: false);
    expect(result.status, AgentRunStatus.failed);
    expect(model.tools, {'show_question'});
    expect((await workspace.load()).todos, hasLength(1));
  });

  test('回答图片问题时拒绝越界工具，丢弃图片后仍不重试', () async {
    await run([askDay]);
    final result = await answerCard(
      businessCall('bad', 'todo_list', {}),
      budget: 21000,
    );
    expect(result.status, AgentRunStatus.failed);
    expect(result.failureCode, 'agent_invalid');
    expect(model.requests, hasLength(1));
    expect(model.tools, isNot(contains('todo_list')));
  });

  test('选项回答仍需确认票据待办，下一条普通消息恢复正常工具', () async {
    final initial = await run([askDay]);
    expect(initial.status, AgentRunStatus.succeeded);
    final turn = (await runtime.persistence.load()).turns.single;
    final preview = await answerCard(first);
    expect(preview.status, AgentRunStatus.awaitingConfirmation);
    expect(preview.memoryWriteEpoch, isNull);
    expect((await workspace.load()).todos, hasLength(1));
    expect(model.tools, {
      'todo_create',
      'calculate',
      'calendar_lookup',
      'show_question',
    });
    final request = model.requests.single;
    expect(request.messages.where((m) => m['content'] is List), hasLength(1));
    expect(jsonEncode(request.messages), isNot(contains('核对账本')));
    final done = await decide(preview, reject: true);
    expect(done.receipts, isEmpty);
    final normal = await runtime.persistence.prepare(
      inputId: 'ordinary',
      content: '查看已有的任务',
      sessionId: turn.sessionId,
      profile: turn.run.profile,
      agentEnabled: true,
    );
    await runtime.runner(true).resume(normal.run.id, apiKey: credential.secret);
    expect(
      model.requests.last.tools.map(
        (tool) => (tool['function'] as Map)['name'],
      ),
      contains('todo_list'),
    );
    final priorNotes = model.requests.last.messages
        .where((m) => m['role'] == 'system')
        .map((m) => m['content'])
        .join('\n');
    expect(priorNotes, isNot(contains('用户正在回答聊天图片的澄清卡')));
    expect(priorNotes, isNot(contains('用户在聊天中附上图片')));
    expect(priorNotes, contains('核对账本'));
  });

  for (final (name, args) in <(String, JsonObject)>[
    ('todo_list', {}),
    ('todo_delete', {'id': 'todo', 'expected_version': 1}),
    (
      'todo_update',
      {
        'id': 'todo',
        'expected_version': 1,
        'patch': {'title': '修改了'},
      },
    ),
    ('data_row_list', {'table_id': 'ledger'}),
    ('memory_search', {'query': '账本'}),
    ('memory_create', {'content': '记住图片文字'}),
  ]) {
    test('普通图片拒绝 $name，连同混批待办一起拒绝', () async {
      final rejected = await run([first, businessCall('other', name, args)]);
      expect(rejected.status, AgentRunStatus.failed);
      expect(rejected.failureCode, 'agent_invalid');
      expect(rejected.receipts, isEmpty);
      expect(rejected.proposal, isNull);
      expect(model.tools, isNot(contains(name)));
      expect(model.requests, hasLength(1));
      expect((await workspace.load()).todos.single.data['title'], '核对账本');
      expect((await workspace.load()).dataRows, hasLength(2));
    });
  }
}
