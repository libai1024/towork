import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/chat/chat_view_model.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/core/ai/brand_logos.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/features/chat/widgets/chat_model_button.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/main.dart';

import '../../support/free/fake_model_gateway.dart';
import '../../support/free/fake_speech.dart';

void main() {
  late FakeKimiGateway gateway;
  late LocalChatRuntime runtime;
  late FakeSpeechInput input;
  late ProviderContainer scope;

  Finder byKey(String key) => find.byKey(ValueKey(key));
  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      if (!scope.read(chatViewModelProvider).isGenerating && i >= 2) break;
    }
    await tester.pumpAndSettle();
  }

  Future<void> withApp(
    WidgetTester tester,
    Future<void> Function() exercise,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    final preferences = SqliteAppPreferencesStore(db);
    final initial = await preferences.loadOrCreate();
    gateway = FakeKimiGateway();
    input = FakeSpeechInput();
    runtime = LocalChatRuntime(
      db,
      ModelSettingsService(db, FakeKeyVault(), gateway),
      await ChatPersistence(db).load(),
      await db.readConfiguration(),
    );
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localChatRuntimeProvider.overrideWith((_) => runtime),
            modelAccountServiceProvider.overrideWith(
              (_) async => runtime.accounts,
            ),
            activePreferencesStoreProvider.overrideWith((_) => preferences),
            appPreferencesSnapshotProvider.overrideWith((_) => initial),
            speechInputProvider.overrideWithValue(input),
          ],
          child: const ToWorkApp(),
        ),
      );
      scope = ProviderScope.containerOf(tester.element(find.byType(ToWorkApp)));
      await settle(tester);
      await exercise();
    } finally {
      AppToast.dismiss();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 16));
      final cleanup = runtime.dispose().then((_) => db.close());
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 16));
      await cleanup;
      await input.bus.close();
    }
  }

  Future<void> typeDraft(WidgetTester tester, String text) async {
    if (byKey('switch-to-keyboard').evaluate().isNotEmpty) {
      await tap(tester, byKey('switch-to-keyboard'));
    }
    await tester.enterText(byKey('chat-text-input'), text);
    await tester.pumpAndSettle();
  }

  String draft(WidgetTester tester) =>
      tester.widget<TextField>(byKey('chat-text-input')).controller!.text;
  testWidgets(
    '空账户点击添加直接选模型，保存名称与手选图标后原草稿仍在',
    (tester) => withApp(tester, () async {
      await typeDraft(tester, '保留草稿');
      await tap(tester, byKey('add-attachment'));
      expect(find.text(strings.connectModel), findsOneWidget);
      await tap(tester, find.byTooltip('选择模型'));
      expect(byKey('model-picker'), findsOneWidget);
      final add = find.descendant(
        of: byKey('model-picker'),
        matching: find.text('添加模型账户'),
      );
      expect(add, findsOneWidget);
      expect(find.text('自动换用'), findsNothing);
      await tap(tester, add);
      expect(byKey('model-account-sheet'), findsOneWidget);
      expect(byKey('model-picker'), findsNothing);
      await tap(tester, byKey('provider-field'));
      await tap(tester, byKey('provider-custom'));
      await tester.enterText(byKey('custom-provider-name'), '团队网关');
      await tester.enterText(
        byKey('custom-base-url-input'),
        'https://fixture.example/v1',
      );
      await tester.enterText(byKey('model-key-input'), 'test-only');
      await tester.pumpAndSettle();
      await tap(tester, byKey('model-fetch'));
      await tap(tester, find.text('second-model').last);
      await tap(tester, byKey('model-icon-picker'));
      await tap(tester, byKey('model-icon-claude'));
      await tap(tester, byKey('model-save'));
      await settle(tester);
      expect(byKey('model-account-sheet'), findsNothing);
      expect(draft(tester), '保留草稿');
      final account = (await runtime.accounts.load()).active!;
      expect(account.display.name, '团队网关');
      expect(account.profile.model, 'second-model');
      expect(account.display.icons, {'second-model': 'claude'});
      await tap(tester, byKey('add-attachment'));
      final icon = find.descendant(
        of: find.byType(ChatModelButton),
        matching: find.byType(BrandLogo),
      );
      expect(tester.widget<BrandLogo>(icon).brand, AiBrand.claude);
      final current = find.descendant(
        of: find.byType(ChatModelButton),
        matching: find.byType(Text),
      );
      final text = tester.widget<Text>(current);
      expect(
        text.semanticsLabel ?? text.data,
        '团队网关 / second-model',
        reason: text.data,
      );
      expect(find.bySemanticsLabel('选择模型，团队网关 / second-model'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(draft(tester), '保留草稿');
      expect(scope.read(appPreferencesSnapshotProvider).autoRoute, isFalse);
      expect(gateway.directoryCalls, 1);
      expect(gateway.calls, 0);
    }),
  );

  testWidgets(
    '空账户从侧栏直接添加，取消后继续编辑草稿',
    (tester) => withApp(tester, () async {
      await typeDraft(tester, '暂不发送');
      await tap(tester, find.byTooltip('打开菜单'));
      await tap(tester, find.text(strings.addModelAccount));
      expect(byKey('model-account-sheet'), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(draft(tester), '暂不发送');
      expect(gateway.calls, 0);
    }),
  );

  testWidgets(
    '首条语音没有可用账户，保留文字和能直接操作的连接提示',
    (tester) => withApp(tester, () async {
      final gesture = await tester.startGesture(
        tester.getCenter(byKey('voice-input')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      final id = input.starts.single;
      await gesture.up();
      input.emit(id, SpeechEventKind.finalResult, text: '下周三开会');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 540));
      await settle(tester);
      expect(draft(tester), '下周三开会');
      expect(find.text(strings.couldntSendYourTextIsSaved), findsNothing);
      expect(find.text(strings.modelApiKeyRequired), findsOneWidget);
      await tap(tester, find.text(strings.addModelAccount));
      expect(byKey('model-account-sheet'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(draft(tester), '下周三开会');
      expect(gateway.calls, 0);
    }),
  );

  testWidgets(
    '密钥库暂时打不开时提示解锁，未创建回合且草稿保留',
    (tester) => withApp(tester, () async {
      await runtime.accounts.save(
        profile: ModelProfile(
          product: ProviderKind.kimiCode,
          model: 'kimi-for-coding',
        ),
        newKey: 'synthetic-only',
      );
      await settle(tester);
      (runtime.settings.vault as FakeKeyVault).failRead = true;
      await typeDraft(tester, '暂时留在本机');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await settle(tester);
      expect(
        find.text(strings.secureStorageIsUnavailableUnlockTheDevice),
        findsOneWidget,
      );
      expect(find.text(strings.addModelAccount), findsNothing);
      expect(draft(tester), '暂时留在本机');
      expect(gateway.calls, 0);
      expect(runtime.projection.data.turns, isEmpty);
    }),
  );

  testWidgets(
    '模型不可用时保留可重试卡片且没有成功震动',
    (tester) => withApp(tester, () async {
      await runtime.accounts.save(
        profile: ModelProfile(
          product: ProviderKind.kimiCode,
          model: 'kimi-for-coding',
        ),
        newKey: 'synthetic-only',
      );
      await settle(tester);
      final haptics = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      gateway.failure = const ModelFailure(
        ModelFailureCode.unavailableModel,
        statusCode: 400,
      );
      await typeDraft(tester, '回复一下');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await settle(tester);
      expect(gateway.calls, 1);
      expect(haptics, isNot(contains('HapticFeedbackType.mediumImpact')));
      expect(
        find.textContaining(strings.modelOrEndpointNotFoundCheckYour),
        findsOneWidget,
      );
      expect(find.textContaining('404'), findsNothing);

      gateway.failure = null;
      await tester.tap(find.text(strings.retry));
      await settle(tester);
      expect(gateway.calls, 2);
      expect(
        haptics.where((value) => value == 'HapticFeedbackType.mediumImpact'),
        hasLength(1),
      );
      expect(
        find.textContaining(strings.modelOrEndpointNotFoundCheckYour),
        findsNothing,
      );
    }),
  );
}
