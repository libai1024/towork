import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/chat/live_chat_view_model.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/data/local/model_account_store.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings.dart';
import 'package:towork/domain/settings/model_settings_service.dart';

import '../../support/free/fake_model_gateway.dart';

class _DelayedVault extends FakeKeyVault {
  Future<void> Function()? onRead;
  @override
  Future<String?> read(String reference) async {
    final value = await super.read(reference);
    final callback = onRead;
    onRead = null;
    await callback?.call();
    return value;
  }
}

class _Gateway implements ModelGateway {
  final calls = <String>[];
  ModelFailureCode? failure;
  Future<void> Function()? onSend;
  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    calls.add(request.profile.model);
    await onSend?.call();
    if (failure case final code?) throw ModelFailure(code);
    yield ModelCompleted(
      assistantMessage: {'role': 'assistant', 'content': 'ok'},
      finishReason: 'stop',
    );
  }
}

void main() {
  late AppDatabase db;
  late SqliteAppPreferencesStore prefs;
  late _DelayedVault vault;
  late _Gateway gateway;
  late ModelAccountService peer;
  late LocalChatRuntime runtime;
  late LiveChatViewModel vm;
  late TodoRepository todos;
  late String first, second;
  String? selected;
  Future<void> Function()? afterRead;
  Future<void> Function(String, String)? authorize;
  Future<bool> automatic() async {
    final enabled = (await prefs.loadOrCreate()).autoRoute;
    final callback = afterRead;
    afterRead = null;
    await callback?.call();
    return enabled;
  }

  Future<void> choose(String id) async {
    await peer.selectManual(
      id,
      preferenceVersion: (await prefs.loadOrCreate()).version,
    );
  }

  Future<void> enable() async {
    await prefs.update({
      'auto_route': true,
    }, expectedVersion: (await prefs.loadOrCreate()).version);
  }

  Future<void> idle() async {
    if (vm.snapshot.isGenerating) {
      await vm.stream
          .firstWhere((state) => !state.isGenerating)
          .timeout(const Duration(seconds: 3));
    }
  }

  Future<bool> send() =>
      vm.sendPersisted('保留输入', model: '', agentEnabled: false);
  final conflict = isA<SettingsFailure>().having(
    (f) => f.code,
    'code',
    SettingsFailureCode.conflict,
  );
  setUp(() async {
    afterRead = null;
    authorize = null;
    db = AppDatabase(NativeDatabase.memory());
    prefs = SqliteAppPreferencesStore(db);
    await enable();
    vault = _DelayedVault();
    gateway = _Gateway();
    ModelSettingsService settings() => ModelSettingsService(db, vault, gateway);
    peer = ModelAccountService(settings(), SqliteModelAccountStore(db));
    Future<String> account(String model) async {
      final saved = await peer.save(
        profile: ModelProfile(product: ProviderKind.deepseek, model: model),
        newKey: 'local-fixture',
      );
      return saved.accounts.last.id;
    }

    first = await account('deepseek-flash');
    second = await account('deepseek-v4-pro');
    runtime = LocalChatRuntime(
      db,
      settings(),
      await ChatPersistence(db).load(),
      await db.readConfiguration(),
      authorizeInput: (origin, provider) async {
        await authorize?.call(origin, provider);
      },
    );
    todos = TodoRepository(initial: []);
    selected = null;
    vm = LiveChatViewModel(
      runtime: runtime,
      autoRoute: automatic,
      todos: todos,
      currentSession: () => selected,
      selectSession: (id) => selected = id,
    );
  });
  tearDown(() async {
    vm.dispose();
    todos.dispose();
    await runtime.dispose();
    runtime.projection.dispose();
    await db.close();
  });

  Future<void> expectDraftRetained(String account) async {
    expect(await send(), isFalse);
    expect(vm.snapshot.error, conflict);
    expect(gateway.calls, isEmpty);
    expect((await runtime.persistence.load()).turns, isEmpty);
    expect((await peer.load()).activeId, account);
  }

  test('自定义服务使用真实地址和显示名称申请授权，拒绝后草稿可原样重发', () async {
    final saved = await peer.save(
      profile: ModelProfile(
        product: ProviderKind.custom,
        model: 'fixture',
        baseUrl: 'https://fixture.example:8443/api/v1',
      ),
      newKey: 'local-fixture',
      display: ModelDisplay(name: '自选模型'),
    );
    await choose(saved.accounts.last.id);
    final prompts = <(String, String)>[];
    authorize = (origin, provider) async {
      prompts.add((origin, provider));
      if (prompts.length == 1) {
        throw const ModelFailure(ModelFailureCode.cancelled);
      }
    };
    expect(await send(), isFalse);
    expect(prompts.single, ('https://fixture.example:8443', '自选模型'));
    expect(selected, isNull);
    expect(gateway.calls, isEmpty);
    expect((await runtime.persistence.load()).turns, isEmpty);
    expect(await send(), isTrue);
    await idle();
    expect(prompts.last, prompts.first);
    expect(gateway.calls, ['fixture']);
    expect(
      (await runtime.persistence.load()).turns.single.run.status,
      AgentRunStatus.succeeded,
    );
  });

  test('系统授权期间切换账户会保留草稿，旧授权不会送到新账户', () async {
    await choose(first);
    authorize = (_, _) => choose(second);
    await expectDraftRetained(second);
  });

  test('停止等待系统授权后，迟到的允许结果不能再提交输入', () async {
    final started = Completer<void>();
    final permission = Completer<void>();
    authorize = (_, _) {
      started.complete();
      return permission.future;
    };
    final sending = send();
    await started.future.timeout(const Duration(seconds: 3));
    vm.cancel();
    expect(await sending.timeout(const Duration(seconds: 3)), isFalse);
    permission.complete();
    expect((await runtime.persistence.load()).turns, isEmpty);
    expect(gateway.calls, isEmpty);
  });

  for (final duringKeyRead in [false, true]) {
    test('快问仍在生成时主窗口不会切走它的账户，读取凭据时开始生成 $duringKeyRead', () async {
      await peer.activate(second);
      final original = await db.readConfiguration();
      final turn = await runtime.persistence.prepare(
        inputId: 'active-test',
        content: '之前的消息',
        profile: original.profile,
        agentEnabled: false,
        automaticRouting: true,
      );
      selected = turn.sessionId;
      Future<void> start() async {
        await runtime.runs.save(
          turn.run.next(AgentRunStatus.generating, round: 1),
          expectedRevision: turn.run.revision,
        );
      }

      if (duringKeyRead) {
        vault.onRead = start;
      } else {
        await start();
        vault.onRead = () async => fail('会话已在生成，不能再次读取密钥');
      }
      expect(await send(), isFalse);
      expect(
        vm.snapshot.error,
        isA<AgentFailure>().having(
          (e) => e.code,
          'code',
          AgentFailureCode.conflict,
        ),
      );
      expect(gateway.calls, isEmpty);
      expect((await db.readConfiguration()).version, original.version);
      expect((await peer.load()).activeId, second);
      final saved = (await runtime.persistence.load()).turns.single;
      expect(saved.run.status, AgentRunStatus.generating);
      expect(saved.inputId, turn.inputId);
    });
  }

  test('读取凭据时对端已取消待续请求，旧按钮不能再改动账户', () async {
    await peer.activate(second);
    final original = await db.readConfiguration();
    final turn = await runtime.persistence.prepare(
      inputId: 'cancelled-by-peer',
      content: '搁置的消息',
      profile: original.profile,
      agentEnabled: false,
      automaticRouting: true,
    );
    selected = turn.sessionId;
    vault.onRead = () async {
      await runtime.runs.save(
        turn.run.next(AgentRunStatus.cancelled),
        expectedRevision: turn.run.revision,
      );
    };
    await vm.resumeRun(
      turn.run.id,
      selection: (
        runRevision: turn.run.revision,
        modelVersion: original.version,
        automatic: true,
      ),
    );
    expect(
      vm.snapshot.error,
      isA<AgentFailure>().having(
        (e) => e.code,
        'code',
        AgentFailureCode.conflict,
      ),
    );
    expect(gateway.calls, isEmpty);
    expect((await db.readConfiguration()).version, original.version);
    expect((await peer.load()).activeId, second);
    expect(
      (await runtime.runs.read(turn.run.id)).status,
      AgentRunStatus.cancelled,
    );
  });

  test('自动选择排队时手动换账户，停止旧操作，原稿可按用户新选择重发一次', () async {
    afterRead = () => choose(second);
    await expectDraftRetained(second);
    expect(await send(), isTrue);
    await idle();
    expect(gateway.calls, ['deepseek-v4-pro']);
    expect((await runtime.persistence.load()).turns, hasLength(1));
  });

  test('手动模式等待期间改选另一账户，旧输入不会自动发给新账户', () async {
    await choose(first);
    afterRead = () => choose(second);
    await expectDraftRetained(second);
  });

  test('正在读取自动候选的凭据时，手选当前低优先级账户，即使版本未变也要保留输入', () async {
    await peer.activate(second);
    vault.onRead = () => choose(second);
    await expectDraftRetained(second);
  });

  test('手动发送正在等待时打开自动选择，不能继续使用原先的手动账户', () async {
    await choose(second);
    vault.onRead = enable;
    await expectDraftRetained(second);
  });

  test('手动指定的请求开始后才开启自动选择，不会将本次内容转发给其他账户', () async {
    await choose(second);
    gateway.onSend = enable;
    gateway.failure = ModelFailureCode.quota;
    expect(await send(), isTrue);
    await idle();
    expect(gateway.calls, ['deepseek-v4-pro']);
    expect((await peer.load()).activeId, second);
    expect((await prefs.loadOrCreate()).autoRoute, isTrue);
  });

  test('读取过程中用户取消，不改变当前账户或产生新消息', () async {
    await peer.activate(second);
    vault.onRead = () async {
      vm.cancel();
    };
    expect(await send(), isFalse);
    expect(gateway.calls, isEmpty);
    expect((await runtime.persistence.load()).turns, isEmpty);
    expect((await peer.load()).activeId, second);
  });

  test('失败后换用备用账户时用户手选原账户，保留原失败和重试入口', () async {
    gateway.failure = ModelFailureCode.quota;
    vault.onRead = () async {
      vault.onRead = () => choose(first);
    };
    expect(await send(), isTrue);
    await idle();
    expect(gateway.calls, ['deepseek-flash']);
    expect(vm.snapshot.error, isNull);
    expect(vm.snapshot.notice, isNull);
    final run = (await runtime.persistence.load()).turns.single.run;
    expect(run.status, AgentRunStatus.failed);
    expect(run.failureCode, 'model_quota');
    expect(run.profile.model, 'deepseek-flash');
    expect((await peer.load()).activeId, first);
  });
}
