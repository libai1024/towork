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
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/attachments/local_image.dart';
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
