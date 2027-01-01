import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';

import '../../support/free/fake_model_gateway.dart';

void main() {
  late FakeKimiConfigurationStore db;
  late FakeKeyVault vault;
  late ModelAccountService service;
  late ModelAccount first, second;

  Future<void> mount(
    WidgetTester tester, {
    String language = 'zh',
    String name = '研发',
  }) async {
    db = FakeKimiConfigurationStore();
    vault = FakeKeyVault();
    service = ModelAccountService(
      ModelSettingsService(db, vault, FakeKimiGateway()),
      db,
    );
    for (final host in ['a', 'b']) {
      await service.save(
        profile: ModelProfile(
          product: ProviderKind.custom,
          baseUrl: 'https://$host.example.test/v1',
          model: 'same-id',
        ),
        display: ModelDisplay(name: name),
        newKey: 'fixture-$host',
      );
    }
    [first, second] = (await service.load()).accounts;
    tester.platformDispatcher.localesTestValue = [Locale(language)];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialAppLocationProvider.overrideWithValue(AppRoutes.modelAccounts),
          modelAccountServiceProvider.overrideWith((ref) async => service),
        ],
        child: const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder card(ModelAccount row) => find.byKey(ValueKey('account-${row.id}'));
  Finder menu(ModelAccount row) => find.descendant(
    of: card(row),
    matching: find.byTooltip(strings.moreActions),
  );
  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  final confirm = find.byKey(const ValueKey('account-remove-confirm'));
  void simulatePeerEdit() {
    // Another engine writes without notifying this connection's watch stream.
    db.accounts[second.id] = second.copyWith(
      display: ModelDisplay(name: '新线路'),
    );
  }

  for (final action in ['删除账户', '提高优先级', '不参与自动换用', '设为当前使用']) {
    testWidgets('旧菜单执行$action时保留新配置，刷新另一窗口修改的内容', (tester) async {
      await mount(tester);
      await tap(tester, menu(second));
      if (action == '删除账户') await tap(tester, find.text(action));
      simulatePeerEdit();
      await tap(tester, action == '删除账户' ? confirm : find.text(action));
      final current = await service.load();
      expect(current.accounts.map((e) => e.id), [first.id, second.id]);
      expect(current.accounts.last.autoRoute, isTrue);
      expect(current.activeId, first.id);
      expect(vault.values.values, unorderedEquals(['fixture-a', 'fixture-b']));
      expect(find.text(strings.modelAccountsChanged), findsOneWidget);
      expect(
        find.descendant(of: card(second), matching: find.text('新线路')),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('小屏大字的账户操作标题保留同名编号和模型后缀', (tester) async {
    const name = '应用研发移动客户端与项目周报整理共用推理线路备份测试环境接入服务';
    await mount(tester, name: name);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    tester.view.physicalSize = const Size(320, 680);
    await tester.pumpAndSettle();
    for (final (account, number) in [(first, 1), (second, 2)]) {
      await tap(tester, menu(account));
      final full = '$name ($number) same-id';
      final title = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byWidgetPredicate(
          (w) => w is Text && (w.semanticsLabel ?? w.data) == full,
        ),
      );
      final text = tester.widget<Text>(title);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: title, matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(text.data, contains('($number)'));
      expect(text.data, endsWith('id'));
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
  });

  for (final language in ['zh', 'en', 'ja']) {
    testWidgets('大字体横屏删除 $language 可核对同名编号、取消和重试', (tester) async {
      const name = '移动端开发团队共用线路与周报整理模型账户';
      await mount(tester, language: language, name: name);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      tester.view.physicalSize = const Size(640, 320);
      await tester.pumpAndSettle();
      await tap(tester, menu(second));
      await tap(tester, find.text(strings.deleteAccount));
      expect(find.textContaining('$name (2)'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect((await service.load()).accounts, hasLength(2));
      await tap(tester, menu(second));
      await tap(tester, find.text(strings.deleteAccount));
      await tap(tester, confirm);
      expect((await service.load()).accounts.single.id, first.id);
      expect(vault.values.values, ['fixture-a']);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  }
}
