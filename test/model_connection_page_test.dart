import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/core/ai/brand_logos.dart';
import 'package:towork/features/settings/widgets/settings_shared.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';
import 'package:towork/features/settings/widgets/model_action_button.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/features/settings/model_connection_page.dart';
import 'package:towork/theme/app_theme.dart';

import 'support/free/fake_model_gateway.dart';

void main() {
  late FakeKimiConfigurationStore db;
  late FakeKeyVault vault;
  late FakeKimiGateway gateway;
  late ModelSettingsService service;
  late ModelAccountService accounts;
  setUp(() {
    db = FakeKimiConfigurationStore();
    vault = FakeKeyVault();
    gateway = FakeKimiGateway();
    service = ModelSettingsService(db, vault, gateway);
    accounts = ModelAccountService(service, db);
  });
  Future<void> mount(WidgetTester tester, {double width = 390}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          modelAccountServiceProvider.overrideWith((ref) async => accounts),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const ModelConnectionPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> mountAccounts(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialAppLocationProvider.overrideWithValue(AppRoutes.modelAccounts),
          modelAccountServiceProvider.overrideWith((ref) async => accounts),
        ],
        child: const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> editCustomModel(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('choose-account-model')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义模型').last);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'add and edit open from the bottom, keyboard keeps the header visible and back returns to the account list',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final snapshot = await accounts.save(
        profile: ModelProfile(
          model: 'fixture-id',
          product: ProviderKind.custom,
          baseUrl: 'https://fixture.test/v1',
        ),
        newKey: 'fixture-key',
      );
      final id = snapshot.accounts.single.id;
      await mountAccounts(tester);
      final sheet = find.byKey(const ValueKey('model-account-sheet'));
      await tester.tap(find.byKey(const ValueKey('account-add')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      final entering = tester.getRect(sheet);
      expect(entering.left, 0);
      expect(entering.top, greaterThan(422));
      await tester.pumpAndSettle();
      final opened = tester.getRect(sheet);
      expect(entering.top, greaterThan(opened.top));
      expect(opened.bottom, 844);
      expect(opened.width, 390);
      expect(opened.height, lessThan(422));
      final lastRow = find.byKey(const ValueKey(ProviderKind.kimiCode));
      expect(opened.bottom - tester.getRect(lastRow).bottom, 6);
      await tester.tapAt(const Offset(175, 200));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      await tester.tap(find.byKey(ValueKey('account-$id')));
      await tester.pumpAndSettle();
      final edited = tester.getRect(sheet);
      expect(edited.height, lessThan(422));
      final customRow = find.byKey(const ValueKey(ProviderKind.custom));
      expect(edited.bottom - tester.getRect(customRow).bottom, 6);
      expect(find.text('编辑模型账户'), findsOneWidget);
      final model = find.byKey(const ValueKey('model-name-input'));
      expect(tester.widget<TextField>(model).controller!.text, 'fixture-id');
      final label = tester.getRect(find.text('模型 ID'));
      final editor = tester.getRect(model);
      expect(label.right, lessThan(editor.left));
      expect((label.center.dy - editor.center.dy).abs(), lessThan(2));
      await tester.tap(model);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.getRect(sheet).bottom, 544);
      expect(
        tester.getRect(find.byKey(const ValueKey('model-save'))).bottom,
        lessThan(editor.top),
      );
      await tester.enterText(model, 'edited-id');
      await tester.pump();
      await tester.tap(find.byTooltip('保存'));
      await tester.pumpAndSettle();
      expect((await accounts.load()).byId(id)!.profile.model, 'edited-id');
      expect(sheet, findsNothing);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('account-$id')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(model).controller!.text, 'edited-id');
      tester.view.viewInsets = const FakeViewPadding(bottom: 650);
      await tester.pumpAndSettle();
      expect(tester.getRect(sheet).bottom, 194);
      expect(
        find.byKey(const ValueKey('model-save')).hitTestable(),
        findsOneWidget,
      );
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: sheet, matching: find.byType(Scrollable)).first,
      );
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const ValueKey('model-sheet-header')),
        const Offset(0, 90),
      );
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(find.byKey(ValueKey('account-$id')), findsOneWidget);
    },
  );

  testWidgets('编辑期间另一端改名换图标，保存保留双方内容并允许重新加载', (tester) async {
    final original = (await accounts.save(
      profile: ModelProfile(
        product: ProviderKind.custom,
        baseUrl: 'https://relay.example.com/v1',
        model: 'shared-id',
      ),
      display: ModelDisplay(name: '原名称'),
      newKey: 'local-fixture',
    )).active!;
    await mount(tester);
    final name = find.byKey(const ValueKey('custom-provider-name'));
    await tester.enterText(name, '我的草稿');
    await tester.pump();
    await accounts.save(
      id: original.id,
      profile: original.profile,
      display: ModelDisplay(name: '另一端的名称', icons: {'shared-id': 'qwen'}),
    );
    await tester.tap(find.byKey(const ValueKey('model-save')));
    await tester.pumpAndSettle();
    final stored = (await accounts.load()).active!;
    expect(stored.display.name, '另一端的名称');
    expect(stored.display.icons, {'shared-id': 'qwen'});
    expect(find.text('我的草稿'), findsOneWidget);
    expect(find.text('配置已变化，请重新载入后再操作'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('model-reload')));
    await tester.pumpAndSettle();
    expect(find.text('另一端的名称'), findsOneWidget);
    expect(find.text('我的草稿'), findsNothing);
  });

  testWidgets('新增备用供应商保留原手选、模型版本和新账户的独立图标', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final before = await accounts.save(
      profile: ModelProfile(
        product: ProviderKind.custom,
        baseUrl: 'https://primary.test/v1',
        model: 'deepseek-chat',
      ),
      display: ModelDisplay(name: '生产', icons: const {'deepseek-chat': 'qwen'}),
      newKey: 'fixture-key',
    );
    await mountAccounts(tester);
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> tap(String name) async {
      await tester.ensureVisible(key(name));
      await tester.tap(key(name));
      await tester.pumpAndSettle();
    }

    await tap('account-add');
    await tap('provider-field');
    await tap('provider-custom');
    await tester.enterText(key('custom-provider-name'), '备用');
    await tester.enterText(
      key('custom-base-url-input'),
      'https://backup.test/v1',
    );
    await tester.enterText(key('model-key-input'), 'fixture-backup');
    await tester.enterText(key('model-name-input'), 'deepseek-chat');
    await tester.pumpAndSettle();
    await tap('model-icon-picker');
    await tap('model-icon-claude');
    await tap('model-save');
    final after = await accounts.load();
    expect(after.accounts, hasLength(2));
    expect(after.activeId, before.activeId);
    expect(after.configuration.version, before.configuration.version);
    expect(after.active!.display.icons, const {'deepseek-chat': 'qwen'});
    final backup = after.accounts.last;
    expect(backup.display.name, '备用');
    expect(backup.display.icons, const {'deepseek-chat': 'claude'});
    expect(backup.credentialRef, isNot(before.active!.credentialRef));
    expect(find.byTooltip('当前使用'), findsOneWidget);
    await tap('account-${backup.id}');
    expect(
      tester.widget<TextField>(key('custom-provider-name')).controller!.text,
      '备用',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('自动换用时不把上一次手选账户标成当前使用', (tester) async {
    final snapshot = await accounts.save(
      profile: ModelProfile(
        product: ProviderKind.custom,
        baseUrl: 'https://manual.test/v1',
        model: 'hand-picked',
      ),
      newKey: 'fixture-manual',
      autoRoute: false,
      display: ModelDisplay(name: '仅人工选择'),
    );
    await accounts.save(
      profile: ModelProfile(
        product: ProviderKind.custom,
        baseUrl: 'https://auto.test/v1',
        model: 'auto-choice',
      ),
      newKey: 'fixture-auto',
    );
    await mountAccounts(tester);
    final card = find.byKey(ValueKey('account-${snapshot.activeId}'));
    final scope = ProviderScope.containerOf(tester.element(card));
    expect(find.byTooltip('当前使用'), findsOneWidget);
    await scope.read(appPreferencesControllerProvider).save({
      'auto_route': true,
    });
    await tester.pumpAndSettle();
    expect(find.byTooltip('当前使用'), findsNothing);
    expect(tester.getSemantics(card).label, isNot(contains('当前使用')));
    expect(tester.getSemantics(card).label, contains('仅手动'));
    final more = find.descendant(of: card, matching: find.byTooltip('更多操作'));
    final action = find.descendant(
      of: more,
      matching: find.bySemanticsLabel('更多操作，仅人工选择'),
    );
    expect(action, findsOneWidget);
    expect(
      tester.getSemantics(action),
      isSemantics(isButton: true, hasTapAction: true),
    );
    await tester.tap(
      find.descendant(of: card, matching: find.byTooltip('更多操作')),
    );
    await tester.pumpAndSettle();
    expect(find.text('设为当前使用'), findsOneWidget);
    await tester.tap(find.text('设为当前使用'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('当前使用'), findsOneWidget);
    expect(scope.read(appPreferencesSnapshotProvider).autoRoute, isFalse);
    expect((await accounts.load()).activeId, snapshot.activeId);
  });

  testWidgets('设置首页跟随自动换用开关显示模式或手选名称', (tester) async {
    final data = await accounts.save(
      profile: ModelProfile(
        product: ProviderKind.custom,
        baseUrl: 'https://test.example/v1',
        model: 'private',
      ),
      newKey: 'fixture',
      display: ModelDisplay(name: '上一次的手选'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialAppLocationProvider.overrideWithValue(AppRoutes.settings),
          liveModelAccountsProvider.overrideWithValue(data),
        ],
        child: const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.widgetWithText(SettingsRow, '模型与额度');
    String? value() => tester.widget<SettingsRow>(row).value;
    final scope = ProviderScope.containerOf(tester.element(row));
    expect(value(), contains('上一次的手选'));
    await scope.read(appPreferencesControllerProvider).save({
      'auto_route': true,
    });
    await tester.pumpAndSettle();
    expect(value(), '自动换用');
    await scope.read(appPreferencesControllerProvider).save({
      'auto_route': false,
    });
    await tester.pumpAndSettle();
    expect(value(), contains('上一次的手选'));
  });

  testWidgets('从设置中固定账户会关闭自动换用，卡片和操作菜单保留同名账户编号', (tester) async {
    for (final host in ['a', 'b']) {
      await accounts.save(
        profile: ModelProfile(
          product: ProviderKind.custom,
          baseUrl: 'https://$host.example.com/v1',
          model: 'same-id',
        ),
        display: ModelDisplay(name: '研发'),
        newKey: 'fixture-key',
      );
    }
    final second = (await accounts.load()).accounts.last;
    await mountAccounts(tester);
    final card = find.byKey(ValueKey('account-${second.id}'));
    final scope = ProviderScope.containerOf(tester.element(card));
    await scope.read(appPreferencesControllerProvider).save({
      'auto_route': true,
    });
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: card, matching: find.text('研发 (2)')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(of: card, matching: find.byTooltip('更多操作')),
    );
    await tester.pumpAndSettle();
    expect(find.text('研发 (2) same-id'), findsOneWidget);
    expect(find.text('选择后关闭自动换用'), findsOneWidget);
    await tester.tap(find.text('设为当前使用'));
    await tester.pumpAndSettle();
    expect(scope.read(appPreferencesSnapshotProvider).autoRoute, isFalse);
    expect((await accounts.load()).activeId, second.id);
  });

  testWidgets('probe feedback stays centered without moving the account form', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await mountAccounts(tester);
    await tester.tap(find.byKey(const ValueKey('account-add')));
    await tester.pumpAndSettle();
    final keyField = find.byKey(const ValueKey('model-key-input'));
    final sheet = find.byKey(const ValueKey('model-account-sheet'));
    await tester.enterText(keyField, 'fixture-key');
    await tester.pump();
    vault.failWrite = true;
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
    expect(tester.widget<TextField>(keyField).controller!.text, 'fixture-key');
    vault.failWrite = false;
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    final id = (await accounts.load()).active!.id;
    await tester.tap(find.byKey(ValueKey('account-$id')));
    await tester.pumpAndSettle();
    List<Rect> formBounds() => [
      tester.getRect(sheet),
      tester.getRect(keyField),
      tester.getRect(find.byKey(const ValueKey('choose-account-model'))),
    ];
    final initial = formBounds();
    gateway.waitForResponse = Completer<void>();
    await tester.tap(find.byTooltip('测试连接'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('取消测试'), findsOneWidget);
    expect(formBounds(), initial);
    gateway.waitForResponse!.complete();
    await tester.pumpAndSettle();
    final success = find.textContaining('连接成功');
    expect(tester.getCenter(success), const Offset(195, 422));
    expect(formBounds(), initial);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    final withKeyboard = formBounds();
    gateway.failure = const ModelFailure(ModelFailureCode.timeout);
    await tester.tap(find.byTooltip('测试连接'));
    await tester.pumpAndSettle();
    expect(success, findsNothing);
    final failure = find.text('连接超时，请检查网络后重试');
    expect(tester.getCenter(failure), const Offset(195, 272));
    expect(formBounds(), withKeyboard);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(failure, findsNothing);
    expect(formBounds(), withKeyboard);
  });

  testWidgets('provider billing and model presets stay compact until opened', (
    tester,
  ) async {
    await mount(tester);
    expect(find.text('plan'), findsOneWidget);
    expect(find.byKey(const ValueKey('model-name-input')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('choose-account-model')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kimi K3 256K'));
    await tester.pumpAndSettle();
    expect(find.text('Kimi K3 256K'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('provider-field')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('provider-custom')));
    await tester.pumpAndSettle();
    expect(find.text('api'), findsOneWidget);
    expect(find.byKey(const ValueKey('custom-base-url-input')), findsOneWidget);
    expect(find.byKey(const ValueKey('model-name-input')), findsOneWidget);
  });

  testWidgets(
    'compatible model artwork previews, survives refresh, cancels and resets',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 780);
      addTearDown(tester.view.reset);
      await mountAccounts(tester);
      Finder key(String id) => find.byKey(ValueKey(id));
      Future<void> tap(String id) async {
        await tester.ensureVisible(key(id));
        await tester.tap(key(id));
        await tester.pumpAndSettle();
      }

      AiBrand logo(Finder parent) => tester
          .widget<BrandLogo>(
            find.descendant(of: parent, matching: find.byType(BrandLogo)),
          )
          .brand;
      AiBrand preview() => logo(key('model-icon-picker'));
      await tap('account-add');
      expect(key('custom-provider-name'), findsNothing);
      expect(key('model-icon-picker'), findsNothing);
      await tap('provider-field');
      await tap('provider-custom');
      await tester.enterText(key('custom-provider-name'), '  公司网关  ');
      await tester.enterText(
        key('custom-base-url-input'),
        'https://office.test/v1',
      );
      await tester.enterText(key('model-key-input'), 'test-key');
      await tester.enterText(key('model-name-input'), 'team/DeepSeek-chat');
      await tester.pumpAndSettle();
      expect(preview(), AiBrand.deepseek);
      expect(find.byTooltip('更换模型图标'), findsOneWidget);
      await tap('model-icon-picker');
      await tap('model-icon-claude');
      expect(preview(), AiBrand.claude);
      await tester.enterText(key('model-name-input'), 'first-model');
      await tester.pumpAndSettle();
      expect(preview(), AiBrand.compatible);
      await tap('model-icon-picker');
      await tap('model-icon-qwen');
      expect(preview(), AiBrand.qwen);
      await tap('model-fetch');
      await tester.tap(find.byTooltip('刷新模型列表'));
      await tester.pumpAndSettle();
      expect(
        logo(find.widgetWithText(SheetOptionRow, 'first-model')),
        AiBrand.qwen,
      );
      expect(
        logo(find.widgetWithText(SheetOptionRow, 'second-model')),
        AiBrand.compatible,
      );
      await tester.tap(find.widgetWithText(SheetOptionRow, 'first-model'));
      await tester.pumpAndSettle();
      await tap('model-save');
      final saved = (await accounts.load()).active!;
      expect(saved.display.name, '公司网关');
      expect(saved.display.icons, {
        'first-model': 'qwen',
        'team/DeepSeek-chat': 'claude',
      });
      expect(saved.profile.model, 'first-model');
      expect(find.text('公司网关'), findsOneWidget);
      expect(logo(key('account-${saved.id}')), AiBrand.qwen);
      await tap('account-${saved.id}');
      await tap('model-icon-picker');
      expect(find.text('恢复自动识别'), findsOneWidget);
      await tap('model-icon-compatible');
      expect(preview(), AiBrand.compatible);
      await tester.tapAt(const Offset(32, 100));
      await tester.pumpAndSettle();
      expect(find.text('放弃这次编辑？'), findsOneWidget);
      await tester.tap(find.text('放弃编辑'));
      await tester.pumpAndSettle();
      await tap('account-${saved.id}');
      expect(preview(), AiBrand.qwen);
      await tap('model-icon-picker');
      await tap('model-icon-auto');
      expect(preview(), AiBrand.compatible);
      await tester.enterText(key('custom-provider-name'), '  ');
      await tester.pump();
      await tap('model-save');
      final reset = (await accounts.load()).active!;
      expect(reset.display.name, isEmpty);
      expect(reset.display.icons, {'team/DeepSeek-chat': 'claude'});
      expect(reset.credentialRef, saved.credentialRef);
      expect(reset.profile.model, saved.profile.model);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'fetch, search and select a model using the unsaved endpoint; reopen uses cache',
    (tester) async {
      await mount(tester);
      await tester.tap(find.byKey(const ValueKey('provider-field')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('provider-custom')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('custom-base-url-input')),
        'https://fixture.test/compatible/v1',
      );
      await tester.enterText(
        find.byKey(const ValueKey('model-key-input')),
        'fixture-key',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('获取模型列表'));
      await tester.pumpAndSettle();
      expect(gateway.directoryUri?.path, '/compatible/v1/models');
      expect(vault.values, isEmpty);
      final search = find.widgetWithText(TextField, '搜索模型');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(700 - tester.getBottomLeft(search).dy, inInclusiveRange(0, 50));
      await tester.enterText(search, 'second');
      await tester.pump();
      expect(find.text('first-model'), findsNothing);
      await tester.tap(find.text('second-model'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('model-name-input')))
            .controller!
            .text,
        'second-model',
      );
      await tester.tap(find.byTooltip('选择已获取的模型'));
      await tester.pumpAndSettle();
      expect(gateway.directoryCalls, 1);
      await tester.tap(find.byTooltip('刷新模型列表'));
      await tester.pumpAndSettle();
      expect(gateway.directoryCalls, 2);
    },
  );

  testWidgets(
    'custom local loopback HTTP endpoint enables fetch, test and save while remote HTTP stays disabled',
    (tester) async {
      await mount(tester);
      await tester.tap(find.byKey(const ValueKey('provider-field')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('provider-custom')));
      await tester.pumpAndSettle();
      final address = find.byKey(const ValueKey('custom-base-url-input'));
      final key = find.byKey(const ValueKey('model-key-input'));
      await tester.enterText(address, 'http://relay.example.com/v1');
      await tester.enterText(key, 'fixture-key');
      await tester.pump();
      expect(
        tester
            .widget<ModelActionButton>(
              find.byKey(const ValueKey('model-fetch')),
            )
            .onPressed,
        isNull,
      );

      await tester.enterText(address, 'http://127.0.0.1:8000/v1');
      await tester.enterText(key, 'sk-local-fixture');
      await tester.pump();
      expect(
        tester
            .widget<ModelActionButton>(
              find.byKey(const ValueKey('model-fetch')),
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.byTooltip('获取模型列表'));
      await tester.pumpAndSettle();
      expect(
        gateway.directoryUri.toString(),
        'http://127.0.0.1:8000/v1/models',
      );
      await tester.tap(find.widgetWithText(SheetOptionRow, 'first-model'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('model-test')));
      await tester.pumpAndSettle();
      expect(find.textContaining('连接成功（未保存）'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('model-save')));
      await tester.pumpAndSettle();
      final saved = (await accounts.load()).active!;
      expect(saved.profile.baseUrl, 'http://127.0.0.1:8000/v1');
      expect(saved.profile.model, 'first-model');
    },
  );

  testWidgets(
    'directory failure can be retried and changing endpoint drops cached results and the draft key',
    (tester) async {
      await mount(tester);
      await tester.tap(find.byKey(const ValueKey('provider-field')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('provider-custom')));
      await tester.pumpAndSettle();
      final address = find.byKey(const ValueKey('custom-base-url-input'));
      final key = find.byKey(const ValueKey('model-key-input'));
      await tester.enterText(address, 'https://first.example/v1');
      await tester.enterText(key, 'draft-key');
      await tester.pump();
      gateway.failure = const ModelFailure(
        ModelFailureCode.unavailableModel,
        statusCode: 404,
      );
      await tester.tap(find.byTooltip('获取模型列表'));
      await tester.pumpAndSettle();
      expect(find.textContaining('此接口未提供模型列表'), findsOneWidget);
      gateway.failure = null;
      await tester.tap(find.byTooltip('刷新模型列表'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SheetOptionRow, 'first-model'));
      await tester.pumpAndSettle();
      await tester.enterText(address, 'https://second.example/v1');
      await tester.pump();
      expect(tester.widget<TextField>(key).controller!.text, isEmpty);
      expect(
        tester
            .widget<ModelActionButton>(
              find.byKey(const ValueKey('model-fetch')),
            )
            .onPressed,
        isNull,
      );
      expect(find.byTooltip('选择已获取的模型'), findsNothing);
      expect(vault.values, isEmpty);
    },
  );

  testWidgets(
    'save clears secret field; real service probe and edits invalidate result',
    (tester) async {
      await mount(tester);
      await tester.enterText(
        find.byKey(const ValueKey('model-key-input')),
        'fixture-secret',
      );
      await tester.pump();
      await tester.pump();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('model-save')),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('model-save')));
      await tester.pumpAndSettle();
      expect(find.text('fixture-secret'), findsNothing);
      expect(vault.values.values, ['fixture-secret']);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('model-test')),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('model-test')));
      await tester.pumpAndSettle();
      expect(find.textContaining('连接成功'), findsOneWidget);
      await editCustomModel(tester);
      await tester.enterText(
        find.byKey(const ValueKey('model-name-input')),
        'another-model',
      );
      await tester.pump();
      expect(find.textContaining('连接成功'), findsNothing);
      expect(
        tester
            .widget<ModelActionButton>(find.byKey(const ValueKey('model-test')))
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    '401 is explained accurately and never prints raw server content',
    (tester) async {
      await service.save(
        profile: ModelProfile(model: 'fixture'),
        expectedVersion: 0,
        newKey: 'fixture-secret',
      );
      gateway.failure = const ModelFailure(
        ModelFailureCode.authentication,
        statusCode: 401,
      );
      await mount(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('model-test')),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('model-test')));
      await tester.pumpAndSettle();
      expect(find.textContaining('模型权益（401）'), findsOneWidget);
      expect(find.text('fixture-secret'), findsNothing);
    },
  );
  for (final cached in [false, true]) {
    testWidgets('连接测试挂起时可打开${cached ? "缓存" : "新"}目录，迟到的测试不干扰新模型', (
      tester,
    ) async {
      await mount(tester);
      Finder key(String id) => find.byKey(ValueKey(id));
      Future<void> tap(String id) async {
        await tester.ensureVisible(key(id));
        await tester.tap(key(id));
        await tester.pumpAndSettle();
      }

      await tap('provider-field');
      await tap('provider-custom');
      await tester.enterText(
        key('custom-base-url-input'),
        'https://office.test/v1',
      );
      await tester.enterText(key('model-key-input'), 'test-only');
      await tester.enterText(key('model-name-input'), 'missing-model');
      await tester.pumpAndSettle();
      if (cached) {
        await tap('model-fetch');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byTooltip('选择已获取的模型'), findsOneWidget);
      }
      final stale = Completer<void>();
      gateway.waitForResponse = stale;
      await tap('model-test');
      expect(gateway.calls, 1);
      expect(find.byTooltip('取消测试'), findsOneWidget);
      await tap('model-fetch');
      expect(
        find.widgetWithText(SheetOptionRow, 'second-model'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(SheetOptionRow, 'second-model'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('测试连接'), findsOneWidget);
      expect(gateway.directoryCalls, 1);
      expect(
        tester.widget<TextField>(key('model-name-input')).controller!.text,
        'second-model',
      );

      final current = Completer<void>();
      gateway.waitForResponse = current;
      await tap('model-test');
      expect(gateway.calls, 2);
      expect(gateway.request!.profile.model, 'second-model');
      stale.complete();
      await tester.pumpAndSettle();
      expect(find.byTooltip('取消测试'), findsOneWidget);
      expect(find.textContaining('连接成功'), findsNothing);
      expect(find.text('已取消测试'), findsNothing);
      current.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('连接成功（未保存）'), findsOneWidget);
      expect(vault.values, isEmpty);
    });
  }

  testWidgets('cancelled late response does not become successful', (
    tester,
  ) async {
    await service.save(
      profile: ModelProfile(model: 'fixture'),
      expectedVersion: 0,
      newKey: 'fixture-secret',
    );
    gateway.waitForResponse = Completer<void>();
    await mount(tester, width: 1100);
    await tester.tap(find.byKey(const ValueKey('model-test')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('取消测试'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('测试连接'), findsOneWidget);
    expect(find.text('已取消测试'), findsOneWidget);
    gateway.waitForResponse!.complete();
    await tester.pumpAndSettle();
    expect(find.text('已取消测试'), findsOneWidget);
    expect(find.textContaining('连接成功'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('vault failure offers retry without claiming a saved key', (
    tester,
  ) async {
    vault.failWrite = true;
    await mount(tester);
    await tester.enterText(
      find.byKey(const ValueKey('model-key-input')),
      'fixture-secret',
    );
    await tester.pump();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('model-save')),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('model-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('系统安全存储暂不可用'), findsOneWidget);
    expect(find.text('已保存到此设备，可测试连接'), findsNothing);
    expect((await service.load()).hasKey, isFalse);
  });

  testWidgets(
    'draft test never saves a key and rejects an edited draft result',
    (tester) async {
      await mount(tester);
      await tester.enterText(
        find.byKey(const ValueKey('model-key-input')),
        'draft-secret',
      );
      await tester.pump();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('model-test')),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('model-test')));
      await tester.pumpAndSettle();
      expect(find.textContaining('连接成功（未保存）'), findsOneWidget);
      expect(vault.values, isEmpty);
      expect((await service.load()).configuration.version, 0);

      gateway.waitForResponse = Completer<void>();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('model-test')),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('model-test')));
      await tester.pumpAndSettle();
      await editCustomModel(tester);
      await tester.enterText(
        find.byKey(const ValueKey('model-name-input')),
        'edited-during-test',
      );
      gateway.waitForResponse!.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('连接成功'), findsNothing);
      expect(find.textContaining('正在测试'), findsNothing);
      expect(vault.values, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed service initialization can be retried', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          modelAccountServiceProvider.overrideWith((ref) async {
            if (++attempts == 1) {
              throw StateError('private-initialization-detail');
            }
            return accounts;
          }),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const ModelConnectionPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('暂时无法完成操作，请重试'), findsOneWidget);
    expect(find.textContaining('private-initialization-detail'), findsNothing);
    await tester.tap(find.text('重新载入'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('model-key-input')), findsOneWidget);
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
  });
}
