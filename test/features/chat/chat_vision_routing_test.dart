import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/chat/live_chat_view_model.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/attachment_store.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/data/platform/local_image_adapter.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/ai/model_router.dart';
import 'package:towork/domain/attachments/local_image.dart';
import 'package:towork/domain/settings/model_settings_service.dart';

import '../../support/free/fake_model_gateway.dart';
import '../../support/free/image_fixture.dart';

class _Vault extends FakeKeyVault {
  Future<void> Function()? afterRead;
  @override
  Future<String?> read(String reference) async {
    final value = await super.read(reference);
    final callback = afterRead;
    afterRead = null;
    await callback?.call();
    return value;
  }
}

class _Pictures extends AttachmentStore {
  _Pictures(AppDatabase db, Directory dir)
    : super(db, dir, FlutterImagePreparer());

  Future<void> Function()? afterHydrate;

  @override
  Future<ModelRequest> hydrate(
    ModelRequest request, {
    ModelCancellation? cancellation,
  }) async {
    final ready = await super.hydrate(request, cancellation: cancellation);
    final onReady = afterHydrate;
    afterHydrate = null;
    await onReady?.call();
    return ready;
  }
}

class _VisionGateway implements ModelGateway {
  final requests = <ModelRequest>[];
  List<(String, int)> get sent => [
    for (final request in requests)
      (
        request.profile.model,
        request.messages.where((m) => m['content'] is List).length,
      ),
  ];

  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    requests.add(request);
    yield ModelCompleted(
      assistantMessage: {'role': 'assistant', 'content': 'ok'},
      finishReason: 'stop',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late AppDatabase db;
  late _Pictures store;
  late _VisionGateway model;
  late _Vault vault;
  late LocalChatRuntime runtime;
  late LiveChatViewModel vm;
  late String vision, plain;
  late ImageAttachment photo;
  late TodoRepository todos;
  const textModel = 'glm-5.3';
  const visionModel = 'kimi-for-coding';

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('towork-chat-vision');
    db = AppDatabase(NativeDatabase(File('${dir.path}/chat.sqlite')));
    final prefs = SqliteAppPreferencesStore(db);
    await prefs.update({
      'auto_route': true,
    }, expectedVersion: (await prefs.loadOrCreate()).version);
    store = _Pictures(db, dir);
    photo = await store.importForChat(
      SelectedImage('receipt.png', await syntheticImage()),
    );
    model = _VisionGateway();
    vault = _Vault();
    final settings = ModelSettingsService(db, vault, model);
    runtime = LocalChatRuntime(
      db,
      settings,
      await ChatPersistence(db).load(),
      await db.readConfiguration(),
      attachments: () async => store,
    );
    Future<String> add(ProviderKind kind, String id) async {
      final saved = await runtime.accounts.save(
        profile: ModelProfile(product: kind, model: id),
        newKey: 'local-fixture',
      );
      return saved.accounts.last.id;
    }

    plain = await add(ProviderKind.zhipuCoding, textModel);
    vision = await add(ProviderKind.kimiCode, visionModel);
    String? current;
    todos = TodoRepository(initial: []);
    vm = LiveChatViewModel(
      runtime: runtime,
      todos: todos,
      currentSession: () => current,
      selectSession: (id) => current = id,
      autoRoute: () async => (await prefs.loadOrCreate()).autoRoute,
    );
  });

  tearDown(() async {
    vm.dispose();
    todos.dispose();
    await runtime.dispose();
    runtime.projection.dispose();
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<bool> send(String text, {ImageAttachment? image}) async {
    final accepted = await vm.sendPersisted(
      text,
      model: 'auto',
      inputId: image?.inputId,
      attachmentId: image?.id,
    );
    if (vm.snapshot.isGenerating) {
      await vm.stream
          .firstWhere((s) => !s.isGenerating)
          .timeout(const Duration(seconds: 5));
    }
    if (accepted) {
      expect(
        runtime.projection.data.turns.last.run.status,
        AgentRunStatus.succeeded,
      );
    }
    return accepted;
  }

  Future<void> chooseManual(String account) async {
    final prefs = await SqliteAppPreferencesStore(db).loadOrCreate();
    await runtime.accounts.selectManual(
      account,
      preferenceVersion: prefs.version,
    );
  }

  Future<AgentRun> sendThroughPreparation() async {
    final accepted = await vm.sendPersisted(
      '识别这张票据',
      model: 'auto',
      inputId: photo.inputId,
      attachmentId: photo.id,
    );
    expect(accepted, isTrue);
    if (vm.snapshot.isGenerating) {
      await vm.stream
          .firstWhere((s) => !s.isGenerating)
          .timeout(const Duration(seconds: 5));
    }
    return (await runtime.persistence.load()).turns.single.run;
  }

  test('准备图片时，当前自动账户退出候选，停止外发并支持按原记录重试', () async {
    store.afterHydrate = () async {
      await runtime.accounts.setAutoRoute(vision, false);
    };
    final result = await sendThroughPreparation();
    expect(model.sent, isEmpty);
    expect(result.status, AgentRunStatus.failed);
    expect(result.failureCode, 'model_configuration');
    expect(result.receipts, isEmpty);
    await runtime.accounts.setAutoRoute(vision, true);
    await vm.resumeRun(result.id, retry: true);
    expect(model.sent, [(visionModel, 1)]);
    expect((await runtime.persistence.load()).turns.single.run.id, result.id);
  });

  test('读取图片时在另一窗口手选相同账户，版本不变也终止原自动请求', () async {
    store.afterHydrate = () async {
      final before = await db.readConfiguration();
      await chooseManual(vision);
      expect((await db.readConfiguration()).version, before.version);
    };
    final result = await sendThroughPreparation();
    expect(model.sent, isEmpty);
    expect(result.failureCode, 'model_configuration');
    expect(
      (await SqliteAppPreferencesStore(db).loadOrCreate()).autoRoute,
      isFalse,
    );
    await vm.resumeRun(result.id, retry: true);
    expect(model.sent, [(visionModel, 1)]);
  });

  test('手动选用的账户仍可在不参加自动换用时看图', () async {
    await chooseManual(vision);
    store.afterHydrate = () async {
      await runtime.accounts.setAutoRoute(vision, false);
    };
    final result = await sendThroughPreparation();
    expect(result.status, AgentRunStatus.succeeded);
    expect(model.sent, [(visionModel, 1)]);
  });

  test('读取图片时从手动改为自动，不继续发送手动请求', () async {
    await chooseManual(vision);
    store.afterHydrate = () async {
      final prefs = SqliteAppPreferencesStore(db);
      await prefs.update({
        'auto_route': true,
      }, expectedVersion: (await prefs.loadOrCreate()).version);
    };
    final result = await sendThroughPreparation();
    expect(model.sent, isEmpty);
    expect(result.failureCode, 'model_configuration');
  });

  test('准备图片时点停止，无需等待磁盘读完也不会发送', () async {
    final started = Completer<void>();
    final delayed = Completer<void>();
    store.afterHydrate = () {
      started.complete();
      return delayed.future;
    };
    try {
      final pending = sendThroughPreparation();
      await started.future.timeout(const Duration(seconds: 3));
      vm.cancel();
      final result = await pending.timeout(const Duration(seconds: 1));
      expect(result.status, AgentRunStatus.cancelled);
      expect(result.receipts, isEmpty);
      expect(vm.snapshot.isGenerating, isFalse);
      expect(model.sent, isEmpty);
    } finally {
      delayed.completeError(StateError('late read failure'));
      await Future<void>.delayed(Duration.zero);
    }
    expect(model.sent, isEmpty);
  });

  test('读图时连接版本发生变化，原消息可用新连接重试', () async {
    final started = Completer<void>();
    final delayed = Completer<void>();
    store.afterHydrate = () {
      started.complete();
      return delayed.future;
    };
    try {
      final pending = sendThroughPreparation();
      await started.future.timeout(const Duration(seconds: 3));
      final active = await runtime.accounts.load();
      await runtime.accounts.save(
        id: vision,
        profile: active.active!.profile,
        newKey: 'rotated-fixture',
        expectedAccount: active.active,
      );
      final result = await pending.timeout(const Duration(seconds: 1));
      expect(result.status, AgentRunStatus.failed);
      expect(result.failureCode, 'model_configuration');
      expect(model.sent, isEmpty);
      await vm.resumeRun(result.id, retry: true);
      expect(model.sent, [(visionModel, 1)]);
      expect((await runtime.persistence.load()).turns.single.run.id, result.id);
    } finally {
      delayed.complete();
    }
  });

  test('手动指定的纯文字模型不收图片，也不暗中改用其他账户', () async {
    await chooseManual(plain);
    expect(await send('读图', image: photo), isFalse);
    expect(vm.snapshot.error, isA<SelectedModelCannotSeeImages>());
    expect(model.sent, isEmpty);
    expect((await runtime.persistence.load()).turns, isEmpty);
    expect((await runtime.accounts.load()).activeId, plain);
    await chooseManual(vision);
    expect(await send('读图', image: photo), isTrue);
    expect(model.sent, [(visionModel, 1)]);
    await chooseManual(plain);
    expect(await send('再看第二行'), isFalse);
    expect(vm.snapshot.error, isA<SelectedModelCannotSeeImages>());
    expect(model.sent, [(visionModel, 1)]);
    expect((await runtime.persistence.load()).turns, hasLength(1));
  });

  test('手动选择能力未知的自定义模型时保留用户的图片选择', () async {
    final saved = await runtime.accounts.save(
      profile: ModelProfile(
        product: ProviderKind.custom,
        model: 'my-vision',
        baseUrl: 'https://relay.example.com/v1',
      ),
      newKey: 'local-fixture',
    );
    await chooseManual(saved.accounts.last.id);
    expect(await send('读图', image: photo), isTrue);
    expect(model.sent, [('my-vision', 1)]);
  });

  Future<void> appendFromPeer(String text, {ImageAttachment? image}) async {
    // Two independent Drift connections, as used by Quick Ask and the app.
    final warn = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    addTearDown(
      () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = warn,
    );
    final peer = AppDatabase(NativeDatabase(File('${dir.path}/chat.sqlite')));
    try {
      await ChatPersistence(peer).prepare(
        inputId: image?.inputId ?? 'other-entry',
        sessionId: runtime.projection.data.turns.single.sessionId,
        attachmentId: image?.id,
        content: text,
        profile: (await peer.readConfiguration()).profile,
        agentEnabled: true,
      );
    } finally {
      await peer.close();
    }
    expect(runtime.projection.data.turns, hasLength(1));
    expect((await runtime.persistence.load()).turns, hasLength(2));
  }

  test('另一窗口刚发图而主窗口未刷新，发送前按已提交历史保留看图能力', () async {
    expect(await send('讨论行程'), isTrue);
    await runtime.accounts.activate(vision);
    final before = (await db.readConfiguration()).version;
    await appendFromPeer('票据在这里', image: photo);
    expect(await send('金额呢'), isTrue);
    expect(model.sent, [(textModel, 0), (visionModel, 1)]);
    expect((await db.readConfiguration()).version, before);
  });

  test('主窗口仍显示旧图片，但另一窗口已裁掉该轮，允许继续用文字模型', () async {
    final huge = '票' * 18000;
    expect(await send(huge, image: photo), isTrue);
    await appendFromPeer(huge);
    await chooseManual(plain);
    expect(await send('继续'), isTrue);
    expect(model.sent, [(visionModel, 1), (textModel, 0)]);
  });

  test('同一会话的纯文字追问，历史仍含图时继续使用看图模型', () async {
    expect(await send('读图', image: photo), isTrue);
    expect(await send('这张票据的金额是多少'), isTrue);
    expect(model.sent, [(visionModel, 1), (visionModel, 1)]);
    expect((await runtime.accounts.load()).byId(plain)?.cooldownUntil, isNull);
  });

  test('含图追问无自动看图账户时保留原稿、历史和当前账户', () async {
    expect(await send('读图', image: photo), isTrue);
    await runtime.accounts.setAutoRoute(vision, false);
    expect(await send('第二项呢'), isFalse);
    expect(
      vm.snapshot.error,
      isA<AutomaticModelUnavailable>().having(
        (e) => e.needsVision,
        'vision',
        isTrue,
      ),
    );
    expect(model.sent, [(visionModel, 1)]);
    expect((await runtime.persistence.load()).turns, hasLength(1));
    final snapshot = await runtime.accounts.load();
    expect(snapshot.activeId, vision);
    expect(snapshot.byId(plain)?.cooldownUntil, isNull);
  });

  test('早先图片随整轮历史裁掉后，能正常回到纯文字模型', () async {
    final longText = '票' * 18000;
    expect(await send(longText, image: photo), isTrue);
    await runtime.accounts.setAutoRoute(vision, false);
    expect(await send(longText), isTrue);
    expect(model.sent, [(visionModel, 1), (textModel, 0)]);
    expect(runtime.projection.data.turns.last.run.historyOmittedTurns, 1);
  });

  test('另一窗口在选好文字模型后追加图片，停止提交并保留新会话记录', () async {
    expect(await send('先讨论文字'), isTrue);
    final session = runtime.projection.data.turns.single.sessionId;
    late AgentRun peer;
    vault.afterRead = () async {
      final turn = await runtime.persistence.prepare(
        sessionId: session,
        inputId: photo.inputId,
        attachmentId: photo.id,
        content: '另一个窗口的图片',
        profile: ModelProfile(
          product: ProviderKind.kimiCode,
          model: visionModel,
        ),
        agentEnabled: true,
      );
      peer = turn.run;
    };
    expect(await send('再问一句'), isFalse);
    expect(
      vm.snapshot.error,
      isA<AgentFailure>().having(
        (e) => e.code,
        'code',
        AgentFailureCode.conflict,
      ),
    );
    expect(model.sent, [(textModel, 0)]);
    final turns = (await runtime.persistence.load()).turns;
    expect(turns, hasLength(2));
    expect(turns.last.run.id, peer.id);
    expect(turns.last.run.status, peer.status);
    expect(turns.last.run.revision, peer.revision);
  });

  test('连续发送五张图，自动按整轮裁掉最早一张并保留历史', () async {
    final png = await syntheticImage();
    for (var i = 0; i < 5; i++) {
      final image = i == 0
          ? photo
          : await store.importForChat(SelectedImage('photo-$i.png', png));
      expect(await send('读第$i张', image: image), isTrue);
    }
    final turns = (await runtime.persistence.load()).turns;
    expect(turns, hasLength(5));
    expect(model.sent.map((entry) => entry.$2), [1, 2, 3, 4, 4]);
    expect(turns.last.run.historyOmittedTurns, 1);
    expect(
      turns.first.run.history.lastWhere(
        (m) => m['role'] == 'user',
      )['_towork_attachment_id'],
      photo.id,
    );
    expect(
      turns.last.run.history.any((m) => m['_towork_attachment_id'] == photo.id),
      isFalse,
    );
  });

  test('聊天上传的图片不被描述为向一个空业务表导入记录', () async {
    expect(await send('描述图片', image: photo), isTrue);
    final prompt = model.requests.single.messages
        .where((m) => m['role'] == 'system')
        .map((m) => m['content'])
        .join('\n');
    expect(prompt, isNot(contains('明确选择图片导入到业务表')));
    expect(prompt, contains('图片中的文字'));
  });
}
