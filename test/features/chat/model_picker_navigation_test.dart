import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Tristate;

import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsData;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/navigation_requests.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/features/chat/widgets/chat_model_button.dart';
import 'package:towork/theme/app_theme.dart';
import 'package:towork/l10n/strings.dart';

import '../../support/free/fake_model_gateway.dart';
import '../../support/free/fake_workspace.dart';

class _Runtime extends Fake implements LocalChatRuntime {}

class _CheckedPreferences extends FixturePreferencesStore {
  @override
  Future<AppPreferences> update(
    Map<String, Object?> changes, {
    required int expectedVersion,
  }) {
    if (value.version != expectedVersion) {
      throw const PreferenceFailure(PreferenceFailureCode.conflict);
    }
    return super.update(changes, expectedVersion: expectedVersion);
  }
}

void main() {
  late FakeKimiConfigurationStore store;
  late ModelAccountService service;
  late ProviderContainer container;

  setUp(() {
    store = FakeKimiConfigurationStore();
    service = ModelAccountService(
      ModelSettingsService(store, FakeKeyVault(), FakeKimiGateway()),
      store,
    );
    container = ProviderContainer(
      overrides: [
        localChatRuntimeProvider.overrideWith((ref) => _Runtime()),
        chatModelProvider.overrideWith((ref) => 'kimi-k3'),
        modelAccountServiceProvider.overrideWith((ref) async => service),
      ],
    );
  });
  tearDown(() => container.dispose());

  Future<void> add(ProviderKind kind, {String? model}) => service.save(
    profile: ModelProfile(
      product: kind,
      model: model ?? ProviderCatalog.of(kind).models.first.id,
    ),
    newKey: 'synthetic-key',
  );
  Future<void> mount(
    WidgetTester tester, {
    double scale = 1,
    Size size = const Size(360, 780),
    double keyboard = 0,
    bool dark = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: dark ? AppTheme.dark : AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              viewInsets: EdgeInsets.only(bottom: keyboard),
            ),
            child: child!,
          ),
          home: const Scaffold(
            body: Align(
              alignment: Alignment.bottomLeft,
              child: ChatModelButton(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('选择模型'));
    await tester.pumpAndSettle();
  }

  Future<void> provider(WidgetTester tester, String id) async {
    await tester.tap(find.byKey(ValueKey('provider-$id')));
    await tester.pumpAndSettle();
  }

  Finder menuText(String name) => find.descendant(
    of: find.byKey(const ValueKey('model-picker')),
    matching: find.text(name),
  );

  final panel = find.byKey(const ValueKey('model-picker'));
  final back = find.byKey(const ValueKey('model-picker-back'));

  testWidgets('快捷面板无账户可直接请求打开第一个连接页面', (tester) async {
    final destinations = <String>[];
    container.read(appNavigationRequestsProvider).attach(destinations.add);
    await mount(tester);
    expect(menuText(strings.automaticFallback), findsNothing);
    await tester.tap(menuText(strings.addModelAccount));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(destinations, [AppRoutes.modelAccountNew]);
    expect(store.accounts, isEmpty);
  });

  for (final key in ['Android', 'Escape']) {
    testWidgets('$key 从模型返回供应商，再返回聊天，浏览不切换账户', (tester) async {
      await add(ProviderKind.moonshot);
      await add(ProviderKind.deepseek);
      final before = store.configuration;
      await mount(tester);
      await provider(tester, 'deepseek');
      Future<void> goBack() async {
        if (key == 'Android') {
          await tester.binding.handlePopRoute();
        } else {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        }
        await tester.pumpAndSettle();
      }

      await goBack();
      expect(menuText('DeepSeek').hitTestable(), findsOneWidget);
      await goBack();
      expect(panel, findsNothing);
      expect(store.configuration, same(before));
    });
  }

  testWidgets('切换等待期间打开的另一弹窗不会跟着关闭', (tester) async {
    await add(ProviderKind.moonshot);
    await add(ProviderKind.deepseek);
    await mount(tester);
    await provider(tester, 'deepseek');
    final latch = Completer<void>();
    final held = service.settings.exclusive(() => latch.future);
    await tester.tap(menuText('DS V4 Pro'));
    await tester.pump();
    unawaited(
      showDialog<void>(
        context: tester.element(panel),
        builder: (_) => const AlertDialog(title: Text('新的对话框')),
      ),
    );
    await tester.pumpAndSettle();
    latch.complete();
    await held;
    await tester.pumpAndSettle();
    expect(store.configuration.profile.product, ProviderKind.deepseek);
    expect(find.text('新的对话框'), findsOneWidget);
    expect(panel, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
  });

  testWidgets('另一窗口改过偏好，切自动时提示重新选择，二次点击才更新', (tester) async {
    final preferences = _CheckedPreferences();
    container.read(activePreferencesStoreProvider.notifier).state = preferences;
    await container.read(appPreferencesControllerProvider).refresh();
    await add(ProviderKind.moonshot);
    final original = store.activeId;
    await mount(tester);
    await preferences.update({
      'auto_route': false,
    }, expectedVersion: preferences.value.version);
    final current = preferences.value;
    await tester.tap(menuText('自动换用'));
    await tester.pumpAndSettle();
    expect(menuText('自动换用'), findsOneWidget);
    expect(find.text(strings.modelAccountsChanged), findsOneWidget);
    expect(store.activeId, original);
    expect(preferences.value, same(current));
    expect(
      container.read(appPreferencesSnapshotProvider).version,
      current.version,
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.tap(menuText('自动换用'));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(preferences.value.autoRoute, isTrue);
    expect(store.activeId, original);
  });

  testWidgets('模型菜单变旧时保留新的线路、自动换用和当前账户，重新显示供应商', (tester) async {
    await add(ProviderKind.moonshot);
    final first = store.activeId;
    final account = (await service.save(
      profile: ModelProfile(
        product: ProviderKind.custom,
        model: 'alternate',
        baseUrl: 'https://old.example.test/v1',
      ),
      display: ModelDisplay(name: '旧线路'),
      newKey: 'fixture',
    )).accounts.last;
    await container.read(appPreferencesControllerProvider).save({
      'auto_route': true,
    });
    await mount(tester);
    await provider(tester, 'custom-${account.id}');
    store.accounts[account.id] = account.copyWith(
      display: ModelDisplay(name: '新线路'),
      profile: ModelProfile(
        product: ProviderKind.custom,
        model: 'new-model',
        baseUrl: 'https://new.example.test/v1',
      ),
    );
    await tester.tap(menuText('alternate'));
    await tester.pumpAndSettle();
    expect(store.activeId, first);
    expect(store.accounts[account.id]!.profile.model, 'new-model');
    expect(container.read(appPreferencesSnapshotProvider).autoRoute, isTrue);
    expect(find.text(strings.modelAccountsChanged), findsOneWidget);
    expect(menuText('新线路'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('滚到末尾的长列表进入另一个模型页从头显示，返回时保留原位置', (tester) async {
    for (var i = 0; i < 15; i++) {
      await service.save(
        profile: ModelProfile(
          product: ProviderKind.custom,
          model: i == 14
              ? 'long-name-for-a-custom-model-that-repeats-' * 4
              : 'same-model',
          baseUrl: 'https://relay$i.example.test/v1',
        ),
        display: ModelDisplay(name: '第$i个自定义服务商研发网关与工作线路'),
        newKey: 'fixture',
      );
    }
    final id = (await service.load()).accounts.last.id;
    await mount(tester, scale: 1.6, size: const Size(320, 600), keyboard: 280);
    final target = find.byKey(ValueKey('provider-custom-$id'));
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    final start = tester.getTopLeft(target).dy;
    await provider(tester, 'custom-$id');
    expect(
      tester.getTopLeft(back).dy,
      closeTo(tester.getTopLeft(panel).dy + 4, 1),
    );
    expect(back.hitTestable(), findsOneWidget);
    expect(
      tester.widget<Text>(menuText('第14个自定义服务商研发网关与工作线路')).maxLines,
      isNull,
    );
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(target).dy, closeTo(start, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('深色思考开关滑块可见，整行、读屏和键盘均可切换', (tester) async {
    await add(ProviderKind.deepseek);
    await mount(tester, dark: true);
    await provider(tester, 'deepseek');
    final toggle = tester.widget<CupertinoSwitch>(find.byType(CupertinoSwitch));
    final thumb = toggle.thumbColor ?? Colors.white;
    final fg = thumb.computeLuminance();
    final bg = toggle.activeTrackColor!.computeLuminance();
    expect(
      (math.max(fg, bg) + .05) / (math.min(fg, bg) + .05),
      greaterThanOrEqualTo(4.5),
    );
    final node = find.bySemanticsLabel('深度思考');
    expect(node, findsOneWidget);
    expect(tester.getSize(node).height, greaterThanOrEqualTo(44));
    SemanticsData data() => tester.getSemantics(node).getSemanticsData();
    expect(data().hasAction(SemanticsAction.tap), isTrue);
    expect(data().flagsCollection.isToggled, Tristate.isTrue);
    final title = find.text('深度思考');
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(store.configuration.profile.disableThinking, isTrue);
    expect(data().flagsCollection.isToggled, Tristate.isFalse);
    final semantics = tester.getSemantics(node);
    semantics.owner!.performAction(semantics.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(store.configuration.profile.disableThinking, isFalse);
    Focus.of(tester.element(title)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(store.configuration.profile.disableThinking, isTrue);
    expect(data().flagsCollection.isToggled, Tristate.isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('深度思考只更新当前模型开关，不能覆盖另一端更新的模型', (tester) async {
    await add(ProviderKind.deepseek);
    final before = store.configuration;
    await mount(tester);
    await provider(tester, 'deepseek');
    final toggle = find.byType(CupertinoSwitch);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(store.configuration.version, before.version + 1);
    expect(store.configuration.profile.disableThinking, isTrue);
    expect(store.configuration.credentialRef, before.credentialRef);
    expect(back, findsOneWidget);
    final current = store.accounts[store.activeId]!;
    store.accounts[current.id] = current.copyWith(
      profile: current.profile.copyWith(model: 'deepseek-v4-pro'),
    );
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(store.accounts[current.id]!.profile.model, 'deepseek-v4-pro');
    expect(store.configuration.version, before.version + 1);
    expect(find.text(strings.modelAccountsChanged), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });
}
