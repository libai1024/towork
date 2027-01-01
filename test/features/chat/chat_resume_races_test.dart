import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/chat/live_chat_view_model.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/settings/model_settings_service.dart';

import '../../support/free/fake_model_gateway.dart';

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

class _Runtime extends LocalChatRuntime {
  _Runtime(super.db, super.settings, super.initial, super.initialConfiguration);
  Future<void> Function()? beforeRefresh;
  @override
  Future<void> refresh() async {
    final callback = beforeRefresh;
    beforeRefresh = null;
    await callback?.call();
    await super.refresh();
  }
}

class _Gateway implements ModelGateway {
  final models = <String>[];
  ModelFailureCode? failure;
  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    models.add(request.profile.model);
    if (failure case final error?) {
      failure = null;
      throw ModelFailure(error);
    }
    if (request.messages.last['role'] == 'tool') {
      yield ModelCompleted(
        assistantMessage: {'role': 'assistant', 'content': '完成'},
        finishReason: 'stop',
      );
      return;
    }
    yield ModelCompleted(
      assistantMessage: {
        'role': 'assistant',
        'content': null,
        'tool_calls': [
          {
            'id': 'one',
            'type': 'function',
            'function': {
              'name': 'todo_create',
              'arguments': '{"title":"测试待办"}',
            },
          },
        ],
      },
      finishReason: 'tool_calls',
    );
  }
}

void main() {
  late AppDatabase db;
  late _Runtime runtime;
  late _Gateway model;
  late _Vault vault;
  late LiveChatViewModel vm;
  late TodoRepository todos;
  late SqliteAppPreferencesStore preferences;
  String? selected;
  const first = 'kimi-for-coding', second = 'deepseek-flash';

  Future<void> setAutomatic(bool value) async {
    final before = await preferences.loadOrCreate();
    await preferences.update({
      'auto_route': value,
      'permission': 'askAll',
    }, expectedVersion: before.version);
  }

  Future<void> open() async {
    runtime = _Runtime(
      db,
      ModelSettingsService(db, vault, model),
      await ChatPersistence(db).load(),
      await db.readConfiguration(),
    );
    vm = LiveChatViewModel(
      runtime: runtime,
      todos: todos,
      currentSession: () => selected,
      selectSession: (value) => selected = value,
      autoRoute: () async => (await preferences.loadOrCreate()).autoRoute,
    );
  }

  Future<void> close() async {
    vm.dispose();
    await runtime.dispose();
    runtime.projection.dispose();
  }

  setUp(() async {
    selected = null;
    db = AppDatabase(NativeDatabase.memory());
    model = _Gateway();
    vault = _Vault();
    preferences = SqliteAppPreferencesStore(db);
    await setAutomatic(false);
    todos = TodoRepository(initial: []);
    await open();
    await runtime.accounts.save(
      profile: ModelProfile(model: first, product: ProviderKind.kimiCode),
      newKey: 'first-test-key',
    );
    await runtime.accounts.save(
      profile: ModelProfile(model: second, product: ProviderKind.deepseek),
      newKey: 'second-test-key',
    );
  });
  tearDown(() async {
    await close();
    todos.dispose();
    await db.close();
  });

  Future<AgentRun> last() async =>
      (await runtime.persistence.load()).turns.single.run;
  Future<void> checkTodos(int count) async {
    expect(
      (await SqliteWorkspaceCommandStore(db).load()).todos,
      hasLength(count),
    );
  }

  Future<AgentRun> send() async {
    expect(await vm.sendPersisted('记一件事', model: ''), isTrue);
    if (vm.snapshot.isGenerating) {
      await vm.stream
          .firstWhere((s) => !s.isGenerating)
          .timeout(const Duration(seconds: 4));
    }
    return last();
  }

  Future<void> approve(AgentRun run) => vm.resumeRun(
    run.id,
    approval: AgentApproval(
      runRevision: run.revision,
      proposalId: run.proposal!['id']! as String,
      digest: run.proposal!['digest']! as String,
    ),
  );
  for (final automatic in [false, true]) {
    test('确认前重新打开窗口，当前为自动换用，原始自动授权为 $automatic', () async {
      await setAutomatic(automatic);
      final run = await send();
      expect(run.status, AgentRunStatus.awaitingConfirmation);
      await close();
      await setAutomatic(true);
      await open();
      model.failure = ModelFailureCode.quota;
      await approve(await last());
      final result = await last();
      await checkTodos(1);
      expect(result.receipts, hasLength(1));
      expect(model.models, automatic ? [first, first, second] : [first, first]);
      expect(
        result.status,
        automatic ? AgentRunStatus.succeeded : AgentRunStatus.failed,
      );
      if (!automatic) {
        expect(result.failureCode, 'model_quota');
        expect(result.profile.model, first);
        expect((await runtime.accounts.load()).active!.cooldownUntil, isNull);
      }
    });
  }

  for (final automatic in [true, false]) {
    test('同一配置显式重试记录本次路由选择，重开后自动换用为 $automatic', () async {
      await setAutomatic(!automatic);
      model.failure = ModelFailureCode.network;
      final failed = await send();
      expect(failed.status, AgentRunStatus.failed);
      final version = (await db.readConfiguration()).version;
      await setAutomatic(automatic);
      await vm.resumeRun(failed.id, retry: true);
      final waiting = await last();
      expect(waiting.status, AgentRunStatus.awaitingConfirmation);
      expect(waiting.automaticRouting, automatic);
      expect(waiting.toJson().containsKey('automatic_routing'), automatic);
      expect((await db.readConfiguration()).version, version);
      await close();
      await setAutomatic(true);
      await open();
      model.failure = ModelFailureCode.quota;
      await approve(await last());
      await checkTodos(1);
      expect(
        model.models,
        automatic ? [first, first, first, second] : [first, first, first],
      );
      expect((await last()).id, failed.id);
    });
  }

  test('确认期间只改变自动换用设置，不提交待办或覆盖原提案', () async {
    final waiting = await send();
    vault.afterRead = () => setAutomatic(true);
    await approve(waiting);
    expect(
      vm.snapshot.error,
      isA<ModelFailure>().having(
        (e) => e.code,
        'code',
        ModelFailureCode.configuration,
      ),
    );
    expect((await last()).toJson(), waiting.toJson());
    await checkTodos(0);
    expect(model.models, [first]);
    await approve(waiting);
    await checkTodos(1);
    expect(model.models, [first, first]);
  });

  test('确认时切换会话，保留原提案。再次确认只创建一次', () async {
    final waiting = await send();
    vault.afterRead = () async {
      selected = null;
      vm.cancel();
    };
    await approve(waiting);
    await checkTodos(0);
    final retained = await last();
    expect(retained.toJson(), waiting.toJson());
    expect(model.models, [first]);
    selected = waiting.sessionId;
    await approve(retained);
    await checkTodos(1);
    expect((await last()).status, AgentRunStatus.succeeded);
  });

  test('第一轮已保存后用户停止，打开已保存的会话', () async {
    runtime.beforeRefresh = () async => vm.cancel();
    final stopped = await send();
    expect(selected, stopped.sessionId);
    expect(stopped.status, AgentRunStatus.cancelled);
    expect(model.models, isEmpty);
    await checkTodos(0);
  });

  test('用户已进入另一会话时，保存完成不会跳回原会话', () async {
    runtime.beforeRefresh = () async {
      selected = 'other-session';
      vm.cancel();
    };
    final stopped = await send();
    expect(selected, 'other-session');
    expect(stopped.status, AgentRunStatus.cancelled);
    expect(model.models, isEmpty);
  });

  test('保存后首次刷新短暂失败，不遗留排队中的孤立输入', () async {
    runtime.beforeRefresh = () async =>
        throw const AgentFailure(AgentFailureCode.storage);
    final saved = await send();
    expect(selected, saved.sessionId);
    expect(saved.status, AgentRunStatus.awaitingConfirmation);
    expect(model.models, [first]);
    expect(vm.snapshot.error, isNull);
  });

  Future<AgentRun> switchAfterFailure() async {
    model.failure = ModelFailureCode.network;
    final failed = await send();
    final other = (await runtime.accounts.load()).accounts.last;
    await runtime.accounts.activate(other.id);
    expect(failed.status, AgentRunStatus.failed);
    return failed;
  }

  test('改绑后另一窗口软删除，重试提示会话冲突', () async {
    final failed = await switchAfterFailure();
    runtime.beforeRefresh = () async {
      runtime.beforeRefresh = () async {
        final conversation =
            (await runtime.persistence.load()).conversations.single;
        await runtime.persistence.delete(
          conversation.id,
          expectedRevision: conversation.revision,
        );
      };
    };
    await vm.resumeRun(failed.id, retry: true);
    expect(
      vm.snapshot.error,
      isA<AgentFailure>().having(
        (e) => e.code,
        'code',
        AgentFailureCode.conflict,
      ),
    );
    expect(model.models, [first]);
    expect((await runtime.persistence.load()).turns, isEmpty);
    await checkTodos(0);
  });

  test('切换模型后的重试准备被取消，原消息仍可重试', () async {
    final failed = await switchAfterFailure();
    runtime.beforeRefresh = () async {
      runtime.beforeRefresh = () async => vm.cancel();
    };
    await vm.resumeRun(failed.id, retry: true);
    expect((await last()).status, AgentRunStatus.failed);
    expect(model.models, [first]);
    await vm.resumeRun(failed.id, retry: true);
    expect((await last()).status, AgentRunStatus.awaitingConfirmation);
    expect(model.models, [first, second]);
    await checkTodos(0);
  });
}
