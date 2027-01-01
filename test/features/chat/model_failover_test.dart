import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/chat/chat_view_model.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/ai/quota.dart';
import 'package:towork/domain/ai/model_router.dart';
import 'package:towork/core/agent/agent_run_card.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/app/chat/live_chat_view_model.dart';

import '../../support/free/fake_model_gateway.dart';

/// 按 Key 决定成败的假模型：模拟「这个账户额度用尽、那个账户正常」。
class _KeyedModel implements ModelGateway {
  final failures = <String, ModelFailureCode>{};
  final calls = <String>[];
  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    calls.add('$apiKey:${request.profile.model}');
    final failure = failures[apiKey];
    if (failure != null) throw ModelFailure(failure);
    yield ModelCompleted(
      assistantMessage: {
        'role': 'assistant',
        'content': '由 ${request.profile.model} 回答',
      },
      finishReason: 'stop',
    );
  }
}

Future<void> _idle(LiveChatViewModel vm) async {
  for (var i = 0; i < 400 && vm.snapshot.isGenerating; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(vm.snapshot.isGenerating, isFalse);
}

void main() {
  late Directory directory;
  late AppDatabase db;
  late FakeKeyVault vault;
  late _KeyedModel model;
  late LocalChatRuntime runtime;
  late LiveChatViewModel vm;
  late TodoRepository todos;
  late SqliteAppPreferencesStore preferences;
  Future<void> setAutomatic(bool enabled) async {
    final current = await preferences.loadOrCreate();
    await preferences.update({
      'auto_route': enabled,
    }, expectedVersion: current.version);
  }

  String? selected;
  late String kimiId, glmId, dsId;

  setUp(() async {
    selected = null;
    directory = await Directory.systemTemp.createTemp('failover-test');
    db = AppDatabase.background(File('${directory.path}/chat.sqlite'));
    vault = FakeKeyVault();
    model = _KeyedModel();
    final settings = ModelSettingsService(db, vault, model);
    preferences = SqliteAppPreferencesStore(db);
    await setAutomatic(true);
    runtime = LocalChatRuntime(
      db,
      settings,
      await ChatPersistence(db).load(),
      await db.readConfiguration(),
    );
    final accounts = runtime.accounts;
    kimiId = (await accounts.save(
      profile: ModelProfile(
        model: 'kimi-for-coding',
        product: ProviderKind.kimiCode,
        disableThinking: true,
      ),
      newKey: 'kimi-key',
    )).activeId!;
    glmId = (await accounts.save(
      profile: ModelProfile(
        model: 'glm-5.3',
        product: ProviderKind.zhipuCoding,
        disableThinking: true,
      ),
      newKey: 'glm-key',
    )).accounts.last.id;
    dsId = (await accounts.save(
      profile: ModelProfile(
        model: 'deepseek-flash',
        product: ProviderKind.deepseek,
        disableThinking: true,
      ),
      newKey: 'ds-key',
    )).accounts.last.id;
    todos = TodoRepository(initial: []);
    vm = LiveChatViewModel(
      runtime: runtime,
      autoRoute: () async => (await preferences.loadOrCreate()).autoRoute,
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
    await directory.delete(recursive: true);
  });

  AgentRun lastRun() => runtime.projection.data.turns.last.run;

  test('同模型换网关时提示来源和目标名称，不显示连接地址', () async {
    final ids = <String>[];
    for (final name in ['家用', '工作']) {
      final saved = await runtime.accounts.save(
        profile: ModelProfile(
          product: ProviderKind.custom,
          model: 'same-id',
          baseUrl: 'https://relay${ids.length}.example.com/v1',
          disableThinking: true,
        ),
        display: ModelDisplay(name: name),
        newKey: 'relay-${ids.length}-key',
      );
      ids.add(saved.accounts.last.id);
    }
    await runtime.accounts.reorder(ids);
    model.failures['relay-0-key'] = ModelFailureCode.quota;
    expect(
      await vm.sendPersisted('测试', model: 'auto', agentEnabled: false),
      isTrue,
    );
    await _idle(vm);
    expect(model.calls, ['relay-0-key:same-id', 'relay-1-key:same-id']);
    expect(vm.snapshot.notice, contains('家用 / same-id'));
    expect(vm.snapshot.notice, contains('工作 / same-id'));
    expect(vm.snapshot.notice, isNot(contains('example.com')));
  });

  test('主窗口还没轮询时，消息也只能发给快问已手选的账户', () async {
    final stale = await preferences.loadOrCreate();
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    scope.read(localChatRuntimeProvider.notifier).state = runtime;
    scope.read(activePreferencesStoreProvider.notifier).state = preferences;
    scope.read(appPreferencesSnapshotProvider.notifier).state = stale;
    final main =
        scope.read(chatViewModelProvider.notifier) as LiveChatViewModel;
    await preferences.update({
      'auto_route': false,
    }, expectedVersion: stale.version);
    await runtime.accounts.activate(dsId);
    expect(scope.read(appPreferencesSnapshotProvider).autoRoute, isTrue);
    expect(
      await main.sendPersisted(
        '只发给选中的账户',
        model: 'manual',
        agentEnabled: false,
      ),
      isTrue,
    );
    await _idle(main);
    expect(model.calls, ['ds-key:deepseek-flash']);
    expect(scope.read(appPreferencesSnapshotProvider).autoRoute, isFalse);
    expect((await runtime.accounts.load()).activeId, dsId);
  });

  for (final (language, expected) in [
    ('en', 'Switched from Kimi K2.8 to GLM-5.3 (Quota exhausted).'),
    ('ja', 'Kimi K2.8（利用枠を使い切りました）。GLM-5.3に切り替えました。'),
  ]) {
    test('自动换用通知使用 $language，持久化原因仍兼容旧账户', () async {
      final delegate = appLocalizationDelegates.first;
      await delegate.load(Locale(language));
      try {
        model.failures['kimi-key'] = ModelFailureCode.quota;
        expect(
          await vm.sendPersisted('1', model: 'auto', agentEnabled: false),
          isTrue,
        );
        await _idle(vm);
        expect(vm.snapshot.notice, expected);
        expect(
          (await runtime.accounts.load()).byId(kimiId)!.cooldownReason,
          '额度已用尽',
        );
      } finally {
        await delegate.load(const Locale('zh'));
      }
    });
  }

  test('exhausted account fails over to the next and tells the user', () async {
    model.failures['kimi-key'] = ModelFailureCode.quota;
    expect(
      await vm.sendPersisted('你好', model: 'auto', agentEnabled: false),
      isTrue,
    );
    await _idle(vm);

    expect(model.calls, ['kimi-key:kimi-for-coding', 'glm-key:glm-5.3']);
    final run = lastRun();
    expect(run.status, AgentRunStatus.succeeded);
    // 运行被改绑到真正回答的模型，记录如实反映是谁答的。
    expect(run.profile.model, 'glm-5.3');
    expect(run.profile.product, ProviderKind.zhipuCoding);
    expect(vm.snapshot.error, isNull);
    expect(vm.snapshot.notice, 'Kimi K2.8额度已用尽，已改用 GLM-5.3');

    final accounts = await runtime.accounts.load();
    expect(accounts.activeId, glmId);
    expect(accounts.byId(kimiId)!.cooldownReason, '额度已用尽');
    expect(accounts.byId(kimiId)!.coolingAt(DateTime.now().toUtc()), isTrue);

    // 冷却期内的下一条消息直接走备用账户，不再去撞用尽的那个。
    model.calls.clear();
    expect(
      await vm.sendPersisted('再问一句', model: 'auto', agentEnabled: false),
      isTrue,
    );
    await _idle(vm);
    expect(model.calls, ['glm-key:glm-5.3']);
    expect(vm.snapshot.notice, isNull);
  });

  test(
    'every account is tried at most once; the real failure is kept',
    () async {
      model.failures['kimi-key'] = ModelFailureCode.quota;
      model.failures['glm-key'] = ModelFailureCode.authentication;
      model.failures['ds-key'] = ModelFailureCode.rateLimited;
      expect(
        await vm.sendPersisted('你好', model: 'auto', agentEnabled: false),
        isTrue,
      );
      await _idle(vm);

      expect(model.calls, [
        'kimi-key:kimi-for-coding',
        'glm-key:glm-5.3',
        'ds-key:deepseek-flash',
      ]);
      final run = lastRun();
      expect(run.status, AgentRunStatus.failed);
      expect(run.failureCode, 'model_rateLimited');
      final accounts = await runtime.accounts.load();
      expect(accounts.byId(glmId)!.cooldownReason, 'Key 无效');
      expect(accounts.byId(dsId)!.cooldownReason, '请求过于频繁');
    },
  );

  Future<void> excludeAll() async {
    for (final id in [kimiId, glmId, dsId]) {
      await runtime.accounts.setAutoRoute(id, false);
    }
  }

  test('自动模式不会发送到仅手动账户，保留同一草稿供用户手动发送', () async {
    await excludeAll();
    const draft = '排在第一的私有线路也只能手选';
    Future<bool> send() => vm.sendPersisted(
      draft,
      model: '测试',
      inputId: 'message_keep',
      agentEnabled: false,
    );
    expect(await send(), isFalse);
    expect(vm.snapshot.error, isA<AutomaticModelUnavailable>());
    expect(chatFailureMessage(vm.snapshot.error), strings.noAutomaticModel);
    expect(model.calls, isEmpty);
    expect(runtime.projection.data.turns, isEmpty);
    await setAutomatic(false);
    expect(await send(), isTrue);
    await _idle(vm);
    expect(model.calls, ['kimi-key:kimi-for-coding']);
    expect(runtime.projection.data.turns, hasLength(1));
  });

  test('自动模式的重试同样尊重排除项，不重绑旧消息', () async {
    model.failures['kimi-key'] = ModelFailureCode.network;
    expect(
      await vm.sendPersisted('失败后重试', model: 'auto', agentEnabled: false),
      isTrue,
    );
    await _idle(vm);
    final original = lastRun();
    await excludeAll();
    model.failures.clear();
    await vm.resumeRun(original.id, retry: true);
    await _idle(vm);
    expect(model.calls, hasLength(1));
    expect(lastRun().revision, original.revision);
    expect(lastRun().status, AgentRunStatus.failed);
    expect(vm.snapshot.error, isA<AutomaticModelUnavailable>());
    await runtime.accounts.setAutoRoute(dsId, true);
    await vm.resumeRun(original.id, retry: true);
    await _idle(vm);
    expect(model.calls.last, 'ds-key:deepseek-flash');
    expect(runtime.projection.data.turns, hasLength(1));
    expect(lastRun().id, original.id);
  });

  test('全部额度用尽不会把新消息转给处于冷却的当前账户', () async {
    for (final id in [kimiId, glmId, dsId]) {
      await runtime.accounts.store.recordQuota(
        id,
        QuotaSnapshot(fetchedAt: DateTime.now().toUtc(), balance: 0),
      );
    }
    expect(
      await vm.sendPersisted('保留草稿', model: 'auto', agentEnabled: false),
      isFalse,
    );
    expect(model.calls, isEmpty);
    expect(runtime.projection.data.turns, isEmpty);
  });

  test('仅有不支持图片的候选时不落库或回退到手动账户', () async {
    await runtime.accounts.setAutoRoute(kimiId, false);
    await runtime.accounts.setAutoRoute(dsId, false);
    await runtime.accounts.activate(glmId);
    expect(
      await vm.sendPersisted(
        '图片',
        model: 'auto',
        attachmentId: 'photo_pending',
        agentEnabled: false,
      ),
      isFalse,
    );
    expect(model.calls, isEmpty);
    expect(vm.snapshot.error, isA<AutomaticModelUnavailable>());
    expect(
      chatFailureMessage(vm.snapshot.error),
      strings.noAutomaticVisionModel,
    );
    expect(runtime.projection.data.turns, isEmpty);
  });

  test('network failures never switch accounts', () async {
    model.failures['kimi-key'] = ModelFailureCode.network;
    expect(
      await vm.sendPersisted('你好', model: 'auto', agentEnabled: false),
      isTrue,
    );
    await _idle(vm);
    expect(model.calls, ['kimi-key:kimi-for-coding']);
    expect(lastRun().failureCode, 'model_network');
    final accounts = await runtime.accounts.load();
    expect(accounts.activeId, kimiId);
    expect(accounts.byId(kimiId)!.cooldownUntil, isNull);
    expect(vm.snapshot.notice, isNull);
  });

  test(
    'manual mode never switches; retry follows the newly picked model',
    () async {
      await setAutomatic(false);
      model.failures['kimi-key'] = ModelFailureCode.quota;
      expect(
        await vm.sendPersisted('你好', model: 'manual', agentEnabled: false),
        isTrue,
      );
      await _idle(vm);
      expect(model.calls, ['kimi-key:kimi-for-coding']);
      expect(lastRun().failureCode, 'model_quota');
      expect((await runtime.accounts.load()).activeId, kimiId);

      // 用户自己换到另一个账户后点「重试」：同一条输入由新模型回答。
      await runtime.accounts.activate(dsId);
      final failedRun = lastRun().id;
      await vm.resumeRun(failedRun, retry: true);
      await _idle(vm);
      expect(model.calls.last, 'ds-key:deepseek-flash');
      final run = lastRun();
      expect(run.id, failedRun);
      expect(run.status, AgentRunStatus.succeeded);
      expect(run.profile.model, 'deepseek-flash');
      expect(runtime.projection.data.turns, hasLength(1));
    },
  );

  Future<AgentRun> paused({bool queued = false}) async {
    await setAutomatic(false);
    final turn = await runtime.persistence.prepare(
      inputId: 'input-reconnect',
      content: '需要接着说',
      profile: (await db.readConfiguration()).profile,
      agentEnabled: false,
    );
    selected = turn.sessionId;
    if (!queued) {
      await runtime.runs.save(
        turn.run.next(AgentRunStatus.generating, round: 1),
        expectedRevision: turn.run.revision,
      );
      expect(await runtime.runs.interruptAbandonedGenerations(), 1);
    }
    await runtime.refresh();
    return lastRun();
  }

  for (final queued in [false, true]) {
    test(
      'explicit continuation after provider removal keeps one input, queued=$queued',
      () async {
        final before = await paused(queued: queued);
        await runtime.accounts.remove(kimiId);
        final current = await runtime.accounts.activate(dsId);
        await vm.resumeRun(before.id);
        expect(vm.snapshot.error, isNotNull);
        expect(model.calls, isEmpty);
        await vm.resumeRun(
          before.id,
          selection: (
            runRevision: before.revision,
            modelVersion: current.configuration.version,
            automatic: false,
          ),
        );
        await _idle(vm);
        expect(model.calls, ['ds-key:deepseek-flash']);
        expect(lastRun().id, before.id);
        expect(lastRun().inputId, before.inputId);
        expect(lastRun().status, AgentRunStatus.succeeded);
        expect(runtime.projection.data.turns, hasLength(1));
      },
    );
  }

  test(
    'an outdated model decision cannot forward a paused conversation',
    () async {
      final before = await paused();
      final next = await runtime.accounts.activate(dsId);
      final back = await runtime.accounts.activate(kimiId);
      for (final selection in [
        (
          runRevision: before.revision,
          modelVersion: next.configuration.version,
          automatic: false,
        ),
        (
          runRevision: before.revision - 1,
          modelVersion: back.configuration.version,
          automatic: false,
        ),
        (
          runRevision: before.revision,
          modelVersion: back.configuration.version,
          automatic: true,
        ),
      ]) {
        await vm.resumeRun(before.id, selection: selection);
        expect(vm.snapshot.error, isNotNull);
        expect(model.calls, isEmpty);
        expect(lastRun().status, AgentRunStatus.interrupted);
        expect(lastRun().revision, before.revision);
      }
      await vm.resumeRun(
        before.id,
        selection: (
          runRevision: before.revision,
          modelVersion: back.configuration.version,
          automatic: false,
        ),
      );
      await _idle(vm);
      expect(model.calls, ['kimi-key:kimi-for-coding']);
      expect(lastRun().status, AgentRunStatus.succeeded);
    },
  );

  test(
    'neither pending approval nor an interrupted proposal can switch accounts',
    () async {
      final before = await paused();
      final next = (await runtime.accounts.activate(dsId))
          .configuration
          .profile;
      for (final status in [
        AgentRunStatus.awaitingConfirmation,
        AgentRunStatus.ready,
        AgentRunStatus.interrupted,
        AgentRunStatus.generating,
      ]) {
        final pending = before.next(status, proposal: {'id': 'pending'});
        expect(pending.canSelectOnResume, isFalse);
        expect(() => pending.rebound(next), throwsA(isA<AgentFailure>()));
      }
      expect(model.calls, isEmpty);
    },
  );

  test('a successful reply cannot be rebound to another model', () async {
    expect(
      await vm.sendPersisted('你好', model: 'auto', agentEnabled: false),
      isTrue,
    );
    await _idle(vm);
    final run = lastRun();
    expect(run.status, AgentRunStatus.succeeded);
    await expectLater(
      runtime.rebind(
        run,
        ModelProfile(model: 'deepseek-flash', product: ProviderKind.deepseek),
      ),
      throwsA(
        isA<AgentFailure>().having(
          (f) => f.code,
          'code',
          AgentFailureCode.conflict,
        ),
      ),
    );
    expect((await runtime.runs.read(run.id)).profile.model, 'kimi-for-coding');
  });
}
