import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/attachment_provider.dart';
import 'package:towork/app/chat/chat_view_model.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/core/widgets/app_button.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/attachment_store.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/platform/local_image_adapter.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/attachments/local_image.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/features/chat/view_models/chat_drafts.dart';
import 'package:towork/features/data_tables/widgets/local_image_import_page.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

import '../../support/free/business_agent_fixture.dart';
import '../../support/free/fake_model_gateway.dart';
import '../../support/free/image_fixture.dart';

class _Images extends AttachmentStore {
  _Images(AppDatabase db, Directory directory, this.png)
    : super(db, directory, FlutterImagePreparer());
  final Uint8List png;
  bool readFailure = false;
  @override
  Future<Uint8List> bytes(String id, {bool original = false}) async {
    if (readFailure) {
      throw const AttachmentFailure(AttachmentFailureCode.missing);
    }
    return png;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late AppDatabase db;
  late SqliteAppPreferencesStore prefs;
  late _Images store;
  late FakeKimiGateway gateway;
  late LocalChatRuntime runtime;
  late String vision, plain;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('towork-table-image');
    db = AppDatabase(NativeDatabase.memory());
    await SqliteWorkspaceCommandStore(db).execute(businessAgentFixture());
    prefs = SqliteAppPreferencesStore(db);
    await prefs.update({
      'auto_route': true,
    }, expectedVersion: (await prefs.loadOrCreate()).version);
    store = _Images(db, dir, await syntheticImage());
    await store.import(SelectedImage('票据.png', store.png), 'ledger');
    gateway = FakeKimiGateway();
    runtime = LocalChatRuntime(
      db,
      ModelSettingsService(db, FakeKeyVault(), gateway),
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

    plain = await add(ProviderKind.zhipuCoding, 'glm-5.3');
    vision = await add(ProviderKind.kimiCode, 'kimi-for-coding');
  });

  void testImport(String name, WidgetTesterCallback test) {
    testWidgets(name, (tester) async {
      try {
        await test(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        // Drift releases its cached queries on a zero-duration timer.
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 16));
      }
    });
  }

  tearDown(() async {
    await runtime.dispose();
    await db.close();
    await dir.delete(recursive: true);
  });

  final start = find.text(strings.analyzeAndImport);
  final preview = find.byKey(const ValueKey('selected-image-preview'));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
    await tester.pumpAndSettle(
      const Duration(milliseconds: 50),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 3),
    );
  }

  Future<ProviderContainer> open(WidgetTester tester) async {
    final snapshot = await prefs.loadOrCreate();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localChatRuntimeProvider.overrideWith((_) => runtime),
          attachmentStoreProvider.overrideWith((_) async => store),
          activePreferencesStoreProvider.overrideWith((_) => prefs),
          appPreferencesSnapshotProvider.overrideWith((_) => snapshot),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const LocalImageImportPage(tableId: 'ledger'),
        ),
      ),
    );
    await settle(tester);
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(LocalImageImportPage)),
    );
    await tester.tap(find.widgetWithText(ListTile, '票据.png'));
    await settle(tester);
    expect(preview, findsOneWidget);
    return scope;
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await settle(tester);
  }

  testImport('后台图片导入跨会话继续，不接管主窗口的停止按钮或草稿', (tester) async {
    final scope = await open(tester);
    final gate = gateway.waitForResponse = Completer<void>();
    final draft = scope.read(chatDraftsProvider).forSession(null);
    draft.text = '我的原稿';
    await tester.ensureVisible(start);
    await tester.pumpAndSettle();
    await tester.tap(start);
    for (var i = 0; i < 80 && gateway.calls == 0; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
    expect(gateway.calls, 1);
    final activity = scope.read(chatActivityProvider);
    expect(activity.separateSession, isTrue);
    expect(activity.isGenerating, isTrue);
    expect(activity.sessionId, isNotNull);
    final selection = scope.read(currentSessionIdProvider.notifier);
    expect(scope.read(chatComposerActivityProvider).inBackground, isTrue);
    expect(scope.read(chatComposerActivityProvider).isGenerating, isFalse);
    selection.state = activity.sessionId;
    expect(scope.read(chatComposerActivityProvider).isGenerating, isTrue);
    selection.state = null;
    expect(scope.read(chatComposerActivityProvider).inBackground, isTrue);
    expect(scope.read(chatActivityProvider).isStopping, isFalse);
    gate.complete();
    await settle(tester);
    expect(scope.read(chatComposerActivityProvider).inBackground, isFalse);
    expect(
      runtime.projection.data.turns.single.run.status,
      AgentRunStatus.succeeded,
    );
    expect(draft.text, '我的原稿');
    expect(gateway.calls, 1);
  });

  testImport('导入自动选用看图账户，仅附加指定表，保留新聊天草稿', (tester) async {
    final scope = await open(tester);
    expect(find.text(strings.automaticImageRoutingNotice), findsOneWidget);
    final drafts = scope.read(chatDraftsProvider);
    drafts.forSession(null).text = '还没写完的原稿';
    await tap(tester, start);

    expect(scope.read(chatViewModelProvider).error, isNull);
    expect(gateway.calls, 1);
    final request = gateway.request!;
    expect(request.profile.model, 'kimi-for-coding');
    expect(request.messages.where((m) => m['content'] is List), hasLength(1));
    expect(request.tools, isNotEmpty);
    for (final tool in request.tools) {
      final function = tool['function'] as Map;
      final properties = (function['parameters'] as Map)['properties'] as Map;
      expect((properties['table_id'] as Map)['enum'], ['ledger']);
    }
    final turn = runtime.projection.data.turns.single;
    expect(turn.run.status, AgentRunStatus.succeeded);
    expect(scope.read(chatSessionCreatedProvider), isNull);
    expect(scope.read(currentSessionIdProvider), isNull);
    expect(drafts.existing(null)?.text, '还没写完的原稿');
    expect(drafts.existing(turn.sessionId), isNull);
    expect((await runtime.accounts.load()).activeId, vision);
    expect(start, findsNothing);
  });

  for (final failed in [true, false]) {
    testImport('删除识别会话时同步收起预览、指令、回复和重试入口 failed=$failed', (tester) async {
      if (failed) {
        gateway.failure = const ModelFailure(ModelFailureCode.network);
      }
      final scope = await open(tester);
      const note = '只导入门店二的账单';
      await tester.enterText(find.byType(TextField), note);
      await tap(tester, start);
      final turn = runtime.projection.data.turns.single;
      expect(find.textContaining(note), findsOneWidget);
      expect(preview, findsOneWidget);
      expect(find.text(strings.retry), failed ? findsOneWidget : findsNothing);
      final vm = scope.read(chatViewModelProvider.notifier);
      final deleted = vm.deleteSessionPersisted(turn.sessionId);
      await settle(tester);
      await deleted;
      await settle(tester);
      expect(find.textContaining(note), findsNothing);
      expect(find.text(strings.retry), findsNothing);
      expect(preview, findsNothing);
      expect(find.textContaining('票据.png'), findsNothing);
      expect(find.text(strings.savedImages), findsNothing);
      expect(start, findsNothing);
      expect(find.text(strings.chooseImage), findsOneWidget);
      expect(gateway.calls, 1);
      await vm.resumeRun(turn.run.id, retry: true);
      expect(gateway.calls, 1);
      expect(runtime.projection.data.turns, isEmpty);
    });
  }

  testImport('已有聊天与它的历史不随账本图片发送，连续点击只创建一次识别', (tester) async {
    final scope = await open(tester);
    const text = '原聊天的独立内容';
    final vm = scope.read(chatViewModelProvider.notifier);
    final first = vm.sendPersisted(text, model: 'auto', agentEnabled: false);
    await settle(tester);
    expect(await first, isTrue);
    final original = scope.read(currentSessionIdProvider);
    expect(original, isNotNull);
    final draft = scope.read(chatDraftsProvider).forSession(original);
    draft.text = '稍后追问';
    await tester.ensureVisible(start);
    await tester.pumpAndSettle();
    await tester.tap(start);
    await tester.tap(start);
    await settle(tester);
    expect(gateway.calls, 2);
    expect(gateway.request!.messages.toString(), isNot(contains(text)));
    expect(gateway.request!.messages.toString(), isNot(contains(draft.text)));
    expect(runtime.projection.data.turns, hasLength(2));
    expect(runtime.projection.data.conversations, hasLength(2));
    expect(scope.read(currentSessionIdProvider), original);
    expect(draft.text, '稍后追问');
  });

  testImport('不同图片各自保留未发送的导入要求，互相切换不串用', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 900);
    addTearDown(tester.view.reset);
    await tester.runAsync(
      () => store.import(SelectedImage('另一张.png', store.png), 'ledger'),
    );
    await open(tester);
    const first = '只导入门店一的发票';
    const second = '只保留门店二的总额';
    await tester.enterText(find.byType(TextField), first);
    await tap(tester, find.widgetWithText(ListTile, '另一张.png'));
    expect(find.text(first), findsNothing);
    expect(
      find.text(strings.addTheClearlyIdentifiableRecordsToThis),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), second);
    await tap(tester, find.widgetWithText(ListTile, '票据.png'));
    expect(find.text(first), findsOneWidget);
    expect(find.text(second), findsNothing);
    await tap(tester, start);
    expect(gateway.calls, 1);
    expect(gateway.request!.messages.toString(), contains(first));
    expect(gateway.request!.messages.toString(), isNot(contains(second)));
    final turn = runtime.projection.data.turns.single;
    final removed = runtime.persistence.delete(
      turn.sessionId,
      expectedRevision: runtime.projection
          .conversation(turn.sessionId)!
          .revision,
    );
    await settle(tester);
    await removed;
    await runtime.refresh();
    await settle(tester);
    expect(find.textContaining(first), findsNothing);
    await tap(tester, find.widgetWithText(ListTile, '另一张.png'));
    expect(find.text(second), findsOneWidget);
    expect(gateway.calls, 1);
  });

  testImport('没有可用看图账户时保留预览和说明，不创建会话，恢复后可原样重试', (tester) async {
    await tester.runAsync(() => runtime.accounts.setAutoRoute(vision, false));
    final scope = await open(tester);
    const note = '只导入总金额';
    await tester.enterText(find.byType(TextField), note);
    await tap(tester, start);
    expect(find.text(strings.noAutomaticVisionModel), findsOneWidget);
    expect(find.text(strings.retryReading), findsNothing);
    expect(preview, findsOneWidget);
    expect(find.text(note), findsOneWidget);
    expect(scope.read(currentSessionIdProvider), isNull);
    expect((await runtime.persistence.load()).turns, isEmpty);
    expect((await runtime.accounts.load()).activeId, plain);
    expect(gateway.calls, 0);
    await tester.runAsync(() => runtime.accounts.setAutoRoute(vision, true));
    await tap(tester, start);
    expect(gateway.calls, 1);
    expect(runtime.projection.data.turns.single.content, contains(note));
  });

  testImport('重试前账户退出自动换用，保留失败卡片并告知需要看图模型', (tester) async {
    gateway.failure = const ModelFailure(ModelFailureCode.network);
    await open(tester);
    await tap(tester, start);
    final turn = runtime.projection.data.turns.single;
    expect(turn.run.status, AgentRunStatus.failed);
    await tester.runAsync(() => runtime.accounts.setAutoRoute(vision, false));
    gateway.failure = null;
    await tap(tester, find.text(strings.retry));
    expect(find.text(strings.noAutomaticVisionModel), findsOneWidget);
    expect(gateway.calls, 1);
    expect(runtime.projection.data.turns.single.run.id, turn.run.id);
    await tester.pump(const Duration(seconds: 3));
    await tester.runAsync(() => runtime.accounts.setAutoRoute(vision, true));
    await tap(tester, find.text(strings.retry));
    expect(gateway.calls, 2);
    expect(
      runtime.projection.data.turns.single.run.status,
      AgentRunStatus.succeeded,
    );
    expect(runtime.projection.data.turns.single.run.id, turn.run.id);
  });

  testImport('手动选用纯文字模型时先提示，空白说明不可提交，文件缺失不发请求', (tester) async {
    await tester.runAsync(() async {
      await runtime.accounts.selectManual(
        plain,
        preferenceVersion: (await prefs.loadOrCreate()).version,
      );
    });
    await open(tester);
    expect(find.text(strings.theImageWillBeSentToThe), findsOneWidget);
    await tester.enterText(find.byType(TextField), '  ');
    await tester.pump();
    expect(
      tester
          .widget<AppButton>(
            find.ancestor(of: start, matching: find.byType(AppButton)),
          )
          .enabled,
      isFalse,
    );
    await tester.enterText(find.byType(TextField), '识别');
    await tap(tester, start);
    expect(find.text(strings.selectedModelCannotSeeImages), findsOneWidget);
    store.readFailure = true;
    await tap(tester, start);
    expect(
      find.text(strings.theOriginalAndItsCopyAreUnavailable),
      findsOneWidget,
    );
    expect(gateway.calls, 0);
    expect((await runtime.persistence.load()).turns, isEmpty);
  });
}
