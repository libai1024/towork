import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/ai/quota.dart';
import 'package:towork/features/chat/widgets/sidebar_quota_strip.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/features/chat/widgets/chat_model_button.dart';
import 'package:towork/core/widgets/app_pressable.dart';
import 'package:towork/core/ai/brand_logos.dart';
import 'package:towork/theme/app_theme.dart';

import '../../support/free/fake_model_gateway.dart';

class _Runtime extends Fake implements LocalChatRuntime {}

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
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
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

  testWidgets('drawer shows only the supplier and the returned plan windows', (
    tester,
  ) async {
    await add(ProviderKind.zhipuCoding, model: 'glm-5.3-flash');
    final id = (await service.load()).active!.id;
    await store.recordQuota(
      id,
      QuotaSnapshot(
        fetchedAt: DateTime.utc(2026),
        windows: const [
          QuotaWindow(label: '每周', usedRatio: .41),
          QuotaWindow(label: '5 小时', usedRatio: .2),
        ],
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: SidebarQuotaStrip(onNavigate: (_) {})),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('GLM Coding'), findsOneWidget);
    expect(find.textContaining('5.3'), findsNothing);
    expect(
      tester.getTopLeft(find.text('5h')).dy,
      tester.getTopLeft(find.text('周限')).dy,
    );
    expect(find.text('59%'), findsOneWidget);
    expect(find.text('80%'), findsOneWidget);
    expect(find.text('月限'), findsNothing);
    expect(find.text('日限'), findsNothing);
  });

  testWidgets(
    'named compatible connections with identical IDs are selected separately',
    (tester) async {
      const model = 'team/DeepSeek-chat';
      const officeName = '公司网关（开发和集成测试环境的长名称）';
      for (final home in [true, false]) {
        await service.save(
          profile: ModelProfile(
            product: ProviderKind.custom,
            model: model,
            baseUrl: home ? 'https://home.test/v1' : 'https://office.test/v1',
          ),
          newKey: 'synthetic-key',
          display: ModelDisplay(
            name: home ? '家里的 Mac' : officeName,
            icons: home ? {} : {model: 'qwen'},
          ),
        );
      }
      final before = await service.load();
      final home = before.activeId!;
      final office = before.accounts.last.id;
      await mount(tester, scale: 1.4, size: const Size(320, 620));
      AiBrand icon(String key) => tester
          .widget<BrandLogo>(
            find.descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(BrandLogo),
            ),
          )
          .brand;
      expect(menuText('家里的 Mac'), findsOneWidget);
      expect(menuText(officeName), findsOneWidget);
      expect(icon('provider-custom-$home'), AiBrand.deepseek);
      expect(icon('provider-custom-$office'), AiBrand.qwen);
      final homeRow = find.byKey(ValueKey('provider-custom-$home'));
      final officeRow = find.byKey(ValueKey('provider-custom-$office'));
      expect(tester.getSemantics(homeRow).value, '自动识别的图标，DeepSeek');
      expect(tester.getSemantics(officeRow).value, '手动图标，Qwen');
      await provider(tester, 'custom-$office');
      final back = tester.getSemantics(
        find.byKey(const ValueKey('model-picker-back')),
      );
      expect(back.label, '返回供应商列表');
      expect(back.value, officeName);
      expect(menuText(model), findsOneWidget);
      expect(find.byKey(ValueKey('model-$home-$model')), findsNothing);
      expect(icon('model-$office-$model'), AiBrand.qwen);
      expect(find.bySemanticsLabel('$officeName，$model'), findsOneWidget);
      expect((await service.load()).activeId, home);
      await tester.tap(menuText(model));
      await tester.pumpAndSettle();
      expect((await service.load()).activeId, office);
      final compact = find.descendant(
        of: find.byType(ChatModelButton),
        matching: find.byType(Text),
      );
      final text = tester.widget<Text>(compact);
      expect(text.semanticsLabel, '$officeName / $model');
      expect(
        text.data,
        allOf(startsWith('公司'), contains(' / '), endsWith('chat')),
      );
      expect(
        find.bySemanticsLabel('选择模型，$officeName / $model'),
        findsOneWidget,
      );
      expect(
        tester.widget<BrandLogo>(find.byType(BrandLogo)).brand,
        AiBrand.qwen,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('兼容账户与内置服务同名同模型时仍能按名称选中正确图标', (tester) async {
    const model = 'deepseek-chat';
    await add(ProviderKind.deepseek, model: model);
    final data = await service.save(
      profile: ModelProfile(
        product: ProviderKind.custom,
        model: model,
        baseUrl: 'https://private.test/v1',
      ),
      display: ModelDisplay(name: 'DeepSeek', icons: const {model: 'qwen'}),
      newKey: 'fixture',
    );
    final alias = data.accounts.last;
    await mount(tester, size: const Size(320, 640));
    expect(menuText('DeepSeek'), findsOneWidget);
    expect(menuText('DeepSeek (1)'), findsOneWidget);
    expect(find.bySemanticsLabel('DeepSeek (1)'), findsOneWidget);
    await tester.tap(menuText('DeepSeek (1)'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('DeepSeek (1)，$model'), findsOneWidget);
    await tester.tap(menuText(model));
    await tester.pumpAndSettle();
    expect((await service.load()).activeId, alias.id);
    expect(
      tester.widget<BrandLogo>(find.byType(BrandLogo)).brand,
      AiBrand.qwen,
    );
    expect(find.bySemanticsLabel('选择模型，DeepSeek (1) / $model'), findsOneWidget);
  });

  testWidgets('unnamed legacy accounts keep individual selectable rows', (
    tester,
  ) async {
    for (final host in ['one', 'two']) {
      await service.save(
        profile: ModelProfile(
          product: ProviderKind.custom,
          model: 'private-route',
          baseUrl: 'https://$host.test/v1',
        ),
        newKey: 'synthetic-key',
      );
    }
    await mount(tester);
    expect(menuText('自定义 (1)'), findsOneWidget);
    expect(menuText('自定义 (2)'), findsOneWidget);
    await tester.tap(menuText('自定义 (2)'));
    await tester.pumpAndSettle();
    expect(menuText('private-route'), findsOneWidget);
    await tester.tap(menuText('private-route'));
    await tester.pumpAndSettle();
    expect(store.configuration.profile.baseUrl, 'https://two.test/v1');
    expect(find.text('自定义 (2) / private-route'), findsOneWidget);
    expect(
      tester.widget<BrandLogo>(find.byType(BrandLogo)).brand,
      AiBrand.compatible,
    );
  });

  testWidgets('同名同模型的侧栏使用与菜单一致的编号', (tester) async {
    for (final host in ['one', 'two']) {
      await service.save(
        profile: ModelProfile(
          product: ProviderKind.custom,
          model: 'same-model',
          baseUrl: 'https://$host.test/v1',
        ),
        newKey: 'synthetic-key',
        display: ModelDisplay(name: '项目组'),
        activate: host == 'two',
      );
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Column(
              children: [
                SidebarQuotaStrip(onNavigate: (_) {}),
                const ChatModelButton(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('项目组 (2)'), findsOneWidget);
    expect(find.text('项目组 (2) / same-model'), findsOneWidget);
    await tester.tap(find.byTooltip('选择模型'));
    await tester.pumpAndSettle();
    expect(menuText('项目组 (2)'), findsOneWidget);
    await tester.tap(menuText('自动换用'));
    await tester.pumpAndSettle();
    expect(find.text('自动换用'), findsOneWidget);
    expect(find.text('项目组 (2) / same-model'), findsNothing);
    expect(find.text('项目组 (2)'), findsOneWidget);
  });

  testWidgets('单行输入栏极窄时保留模型区别和完整读屏标签', (tester) async {
    for (final suffix in ['a', 'b']) {
      final name = '公司开发部门$suffix号测试环境推理网关';
      final model = 'project/preview-model-$suffix';
      await service.save(
        profile: ModelProfile(
          product: ProviderKind.custom,
          baseUrl: 'https://gateway-$suffix.test/v1',
          model: model,
        ),
        activate: true,
        display: ModelDisplay(name: name),
        newKey: 'fixture',
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: Center(
                child: MediaQuery(
                  data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                  child: const SizedBox(
                    width: 132,
                    child: ChatModelButton(mobile: true),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final label = tester.widget<Text>(
        find.descendant(
          of: find.byType(ChatModelButton),
          matching: find.byType(Text),
        ),
      );
      expect(label.data, endsWith(suffix));
      expect(label.semanticsLabel, '$name / $model');
      expect(find.bySemanticsLabel('选择模型，$name / $model'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('同名的 K3 显示原始模型 ID 并提交准确的选项', (tester) async {
    await add(ProviderKind.moonshot, model: 'kimi-k3');
    await mount(tester);
    await provider(tester, 'platform');
    expect(menuText('Kimi K3 (kimi-k3)'), findsOneWidget);
    expect(menuText('Kimi K3 (k3)'), findsOneWidget);
    expect(menuText('Kimi K3 256K'), findsOneWidget);
    final alias = menuText('Kimi K3 (k3)');
    await tester.ensureVisible(alias);
    await tester.tap(alias);
    await tester.pumpAndSettle();
    expect(store.configuration.profile.model, 'k3');
    expect(find.bySemanticsLabel('选择模型，Kimi K3 (k3)'), findsOneWidget);
  });

  testWidgets('同一模型的不同订阅和同组账户在选择后仍可区分', (tester) async {
    await add(ProviderKind.moonshot, model: 'kimi-k3');
    await add(ProviderKind.kimiCode, model: 'k3');
    await add(ProviderKind.kimiCode, model: 'k3');
    final saved = await service.load();
    final secondCode = saved.accounts.last;
    await mount(tester, size: const Size(320, 660), scale: 1.34);
    expect(
      find.bySemanticsLabel('选择模型，Kimi / Kimi K3 (kimi-k3)'),
      findsOneWidget,
    );
    await provider(tester, 'code');
    final option = find.byKey(ValueKey('model-${secondCode.id}-k3'));
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect((await service.load()).activeId, secondCode.id);
    expect(
      find.bySemanticsLabel('选择模型，Kimi Code (2) / Kimi K3'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('provider then model, browsing preserves configuration', (
    tester,
  ) async {
    await add(ProviderKind.moonshot);
    await add(ProviderKind.deepseek);
    final before = store.configuration;
    await mount(tester);
    expect(menuText('Kimi K3'), findsNothing);
    expect(menuText('DS V4 Pro'), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('model-picker'))).width,
      208,
    );
    expect(tester.widget<Text>(menuText('DeepSeek')).style!.fontSize, 12);
    final panel = tester.getRect(find.byKey(const ValueKey('model-picker')));
    final row = tester.getRect(find.byKey(const ValueKey('provider-deepseek')));
    expect(row.size, const Size(200, 36));
    expect(panel.height, 157);
    expect(tester.getRect(menuText('DeepSeek')).left - panel.left, 32);
    expect(tester.getSize(find.byTooltip('选择模型')).height, 44);
    await provider(tester, 'deepseek');
    expect(store.configuration, same(before));
    expect(menuText('DS V4 Pro'), findsOneWidget);
    final models = tester.getRect(find.byKey(const ValueKey('model-picker')));
    expect(models.width, 208);
    expect(tester.getRect(menuText('DS V4 Pro')).left - models.left, 32);
    final modelRow = find.ancestor(
      of: menuText('DS V4 Pro'),
      matching: find.byType(AppPressable),
    );
    expect(
      tester
          .widget<BrandLogo>(
            find.descendant(of: modelRow, matching: find.byType(BrandLogo)),
          )
          .brand,
      AiBrand.deepseek,
    );
    await tester.tap(menuText('DS V4 Pro'));
    await tester.pumpAndSettle();
    expect(store.configuration.profile.model, 'deepseek-v4-pro');
    expect(store.configuration.profile.product, ProviderKind.deepseek);
    expect(container.read(appPreferencesSnapshotProvider).autoRoute, isFalse);
    expect(find.byKey(const ValueKey('model-picker')), findsNothing);
    expect(find.text('DeepSeek'), findsNothing);
    expect(find.text('DS V4 Pro'), findsOneWidget);
    expect(
      tester.widget<BrandLogo>(find.byType(BrandLogo)).brand,
      AiBrand.deepseek,
    );
  });

  testWidgets(
    'same provider groups multiple accounts and retains custom models',
    (tester) async {
      await add(ProviderKind.deepseek, model: 'glm-private-route');
      await add(ProviderKind.deepseek);
      await mount(tester, scale: 1.6);
      expect(find.byKey(const ValueKey('provider-deepseek')), findsOneWidget);
      await provider(tester, 'deepseek');
      expect(menuText('glm-private-route'), findsOneWidget);
      final legacy = menuText('glm-private-route');
      await tester.ensureVisible(legacy);
      await tester.tap(legacy);
      await tester.pumpAndSettle();
      expect(store.configuration.profile.model, 'glm-private-route');
      expect(
        tester.widget<BrandLogo>(find.byType(BrandLogo)).brand,
        AiBrand.deepseek,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('back returns to providers and auto route remains accessible', (
    tester,
  ) async {
    await add(ProviderKind.moonshot);
    await mount(tester);
    await provider(tester, 'platform');
    await tester.tap(find.byKey(const ValueKey('model-picker-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('provider-platform')), findsOneWidget);
    await tester.tap(menuText('自动换用'));
    await tester.pumpAndSettle();
    expect(container.read(appPreferencesSnapshotProvider).autoRoute, isTrue);
    expect(find.byKey(const ValueKey('model-picker')), findsNothing);
    expect(find.text('自动换用'), findsOneWidget);
    expect(find.byType(BrandLogo), findsNothing);
  });

  testWidgets(
    'outside tap closes the second level without changing the model',
    (tester) async {
      await add(ProviderKind.deepseek);
      final before = store.configuration;
      await mount(tester);
      await provider(tester, 'deepseek');
      await tester.tapAt(const Offset(340, 100));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('model-picker')), findsNothing);
      expect(store.configuration, same(before));
    },
  );

  testWidgets('没填密钥的旧账户显示连接入口并允许补填', (tester) async {
    await add(ProviderKind.deepseek);
    await service.settings.deleteKey(
      expectedVersion: store.configuration.version,
    );
    await mount(tester);
    expect(find.text('连接模型'), findsOneWidget);
    expect(menuText('添加模型账户'), findsOneWidget);
    expect(menuText('自动换用'), findsNothing);
    await provider(tester, 'deepseek');
    expect(menuText('添加 Key').hitTestable(), findsOneWidget);
    expect(
      find.byKey(
        ValueKey(
          'model-${store.activeId}-${store.configuration.profile.model}',
        ),
      ),
      findsNothing,
    );
    await tester.tap(menuText('添加 Key'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('model-picker')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty account list offers management in compact menu', (
    tester,
  ) async {
    await mount(tester);
    expect(menuText('添加模型账户'), findsOneWidget);
    expect(menuText('管理账户'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long model names grow and remain reachable above the keyboard', (
    tester,
  ) async {
    const model = 'custom-model-with-a-long-name-for-compact-layout';
    await add(ProviderKind.deepseek, model: model);
    await mount(tester, scale: 2, size: const Size(320, 680), keyboard: 260);
    await provider(tester, 'deepseek');
    final label = menuText(model);
    await tester.ensureVisible(label);
    await tester.pumpAndSettle();
    final row = find.ancestor(of: label, matching: find.byType(AppPressable));
    expect(tester.getSize(row).height, greaterThan(36));
    final panel = tester.getRect(find.byKey(const ValueKey('model-picker')));
    expect(panel.width, 208);
    expect(panel.top, greaterThanOrEqualTo(8));
    expect(panel.bottom, lessThanOrEqualTo(408));
    expect(label.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(label);
    await tester.pumpAndSettle();
    expect(store.configuration.profile.model, model);
  });

  testWidgets('iOS 大字号的模型菜单利用横向空间并避开键盘', (tester) async {
    const model = 'custom-model-with-a-long-name-for-compact-layout';
    await add(ProviderKind.deepseek, model: model);
    await mount(tester, scale: 2, size: const Size(320, 680), keyboard: 260);
    await provider(tester, 'deepseek');
    final label = menuText(model);
    await tester.ensureVisible(label);
    await tester.pumpAndSettle();
    final panel = tester.getRect(find.byKey(const ValueKey('model-picker')));
    expect(panel.width, greaterThan(208));
    expect(panel.left, greaterThanOrEqualTo(8));
    expect(panel.right, lessThanOrEqualTo(312));
    expect(panel.bottom, lessThanOrEqualTo(408));
    expect(label.hitTestable(), findsOneWidget);
    await tester.tap(label);
    await tester.pumpAndSettle();
    expect(store.configuration.profile.model, model);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('compact provider row still supports keyboard activation', (
    tester,
  ) async {
    await add(ProviderKind.deepseek);
    await mount(tester);
    final row = find.byKey(const ValueKey('provider-deepseek'));
    final pointer = find.descendant(
      of: row,
      matching: find.byType(GestureDetector),
    );
    Focus.of(tester.element(pointer)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('model-picker-back')), findsOneWidget);
    expect(menuText('DS V4 Pro'), findsOneWidget);
  });
}
