import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/assist_provider.dart';
import 'package:towork/app/navigation_requests.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/domain/assist/quick_assist.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/core/ai/brand_logos.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/features/settings/widgets/model_action_button.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';

import '../../support/free/fake_model_gateway.dart';

class _SlowVault extends FakeKeyVault {
  Completer<void>? gate;
  @override
  Future<void> write(String reference, String secret) async {
    await gate?.future;
    return super.write(reference, secret);
  }
}

Finder _key(String value) => find.byKey(ValueKey(value));
Finder get _editor => _key('model-account-sheet');
String _text(WidgetTester tester, String key) =>
    tester.widget<TextField>(_key(key)).controller!.text;
AiBrand _icon(WidgetTester tester) => tester
    .widget<BrandLogo>(
      find.descendant(
        of: _key('model-icon-picker'),
        matching: find.byType(BrandLogo),
      ),
    )
    .brand;
Future<void> _tap(WidgetTester tester, String key) async {
  final target = _key(key);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  late _SlowVault vault;
  late ModelAccountService accounts;
  late ModelAccount saved;
  Future<void> mount(WidgetTester tester) async {
    final db = FakeKimiConfigurationStore();
    vault = _SlowVault();
    accounts = ModelAccountService(
      ModelSettingsService(db, vault, FakeKimiGateway()),
      db,
    );
    final snapshot = await accounts.save(
      profile: ModelProfile(
        model: 'team/gpt-4.1',
        product: ProviderKind.custom,
        baseUrl: 'https://office.test/v1',
      ),
      display: ModelDisplay(name: '办公室', icons: const {'team/gpt-4.1': 'qwen'}),
      newKey: 'fixture',
    );
    saved = snapshot.accounts.single;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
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
    await _tap(tester, 'account-${saved.id}');
    expect(_editor, findsOneWidget);
  }

  testWidgets('快问只唤醒应用时保留未保存的连接，有目的地才确认是否离开', (tester) async {
    await mount(tester);
    final scope = ProviderScope.containerOf(tester.element(_editor));
    final handoff = scope.read(assistHandoffProvider);
    final session = scope.read(sessionListProvider).last.id;
    await tester.enterText(_key('custom-provider-name'), '留在这里');
    await _tap(tester, 'model-icon-picker');
    await _tap(tester, 'model-icon-claude');
    handoff(const AssistHandoff());
    handoff(const AssistHandoff(sessionId: 'removed-session'));
    await tester.pumpAndSettle();
    expect(_editor, findsOneWidget);
    expect(find.text('放弃这次编辑？'), findsNothing);
    handoff(AssistHandoff(sessionId: session));
    await tester.pumpAndSettle();
    expect(find.text('放弃这次编辑？'), findsOneWidget);
    expect(scope.read(currentSessionIdProvider), isNull);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(scope.read(currentSessionIdProvider), isNull);
    expect(_text(tester, 'custom-provider-name'), '留在这里');
    expect(_icon(tester), AiBrand.claude);
    handoff(const AssistHandoff(location: AppRoutes.modelAccounts));
    await tester.pumpAndSettle();
    expect(find.text('放弃这次编辑？'), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(_icon(tester), AiBrand.claude);
    handoff(AssistHandoff(sessionId: session));
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃编辑'));
    await tester.pumpAndSettle();
    expect(scope.read(currentSessionIdProvider), session);
    expect(scope.read(appRouterProvider).state.uri.path, AppRoutes.home);
    expect(_editor, findsNothing);
    expect((await accounts.load()).active!.display.icons, saved.display.icons);
  });

  testWidgets('从通知进入待办后返回仍可继续编辑模型名称和图标', (tester) async {
    await mount(tester);
    final scope = ProviderScope.containerOf(tester.element(_editor));
    await tester.enterText(_key('custom-provider-name'), '临时名字');
    await _tap(tester, 'model-icon-picker');
    await _tap(tester, 'model-icon-claude');
    scope
        .read(appNavigationRequestsProvider)
        .go('${AppRoutes.todos}?notice=first');
    await tester.pumpAndSettle();
    expect(find.text('放弃这次编辑？'), findsNothing);
    expect(scope.read(appRouterProvider).state.uri.path, AppRoutes.todos);
    scope
        .read(appNavigationRequestsProvider)
        .go('${AppRoutes.todos}?notice=second');
    await tester.pumpAndSettle();
    expect(
      scope.read(appRouterProvider).state.uri.queryParameters['notice'],
      'second',
    );
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(_editor, findsOneWidget);
    expect(_text(tester, 'custom-provider-name'), '临时名字');
    expect(_icon(tester), AiBrand.claude);
  });

  for (final language in ['zh', 'en', 'ja']) {
    testWidgets(
      'compact $language editor keeps draft, focus and IME through rotation',
      (tester) async {
        tester.platformDispatcher.localesTestValue = [Locale(language)];
        addTearDown(tester.platformDispatcher.clearLocalesTestValue);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await mount(tester);
        final field = _key('custom-provider-name');
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.showKeyboard(field);
        const value = TextEditingValue(
          text: '开发wang',
          selection: TextSelection.collapsed(offset: 6),
          composing: TextRange(start: 2, end: 6),
        );
        tester.testTextInput.updateEditingValue(value);
        await tester.pumpAndSettle();
        final controller = tester.widget<TextField>(field).controller;
        final focus = tester.widget<TextField>(field).focusNode;
        for (final (size, keyboard) in [
          (const Size(320, 568), 395.0),
          (const Size(844, 320), 236.0),
          (const Size(390, 844), 310.0),
        ]) {
          tester.view.physicalSize = size;
          tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$size');
          expect(tester.widget<TextField>(field).controller, same(controller));
          expect(controller!.value, value);
          expect(focus!.hasFocus, isTrue);
          expect(field.hitTestable(), findsOneWidget, reason: '$size');
          expect(
            tester.getRect(_editor).bottom,
            lessThanOrEqualTo(size.height - keyboard),
          );
          final save = _key('model-save');
          expect(save.hitTestable(), findsOneWidget, reason: '$size');
        }
        tester.view.resetViewInsets();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final entry in ['barrier', 'close', 'swipe', 'back', 'escape']) {
    testWidgets(
      'keep an edited model icon on $entry until explicitly discarded',
      (tester) async {
        await mount(tester);
        await _tap(tester, 'model-icon-picker');
        await _tap(tester, 'model-icon-claude');
        expect(_icon(tester), AiBrand.claude);
        switch (entry) {
          case 'barrier':
            await tester.tapAt(const Offset(20, 100));
          case 'close':
            await tester.tap(find.byTooltip('关闭'));
          case 'swipe':
            await tester.drag(_key('model-sheet-header'), const Offset(0, 90));
          case 'back':
            await tester.binding.handlePopRoute();
          case 'escape':
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        }
        await tester.pumpAndSettle();
        expect(find.text('放弃这次编辑？'), findsOneWidget);
        await tester.tap(find.text('继续编辑'));
        await tester.pumpAndSettle();
        expect(_icon(tester), AiBrand.claude);
        expect(_text(tester, 'model-name-input'), 'team/gpt-4.1');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('放弃编辑'));
        await tester.pumpAndSettle();
        expect(_editor, findsNothing);
        expect(
          (await accounts.load()).active!.display.icons,
          saved.display.icons,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'provider round trip keeps the exact model, name and icons but never a key',
    (tester) async {
      await mount(tester);
      await tester.enterText(_key('custom-provider-name'), '开发区');
      await tester.enterText(_key('model-name-input'), 'org/DeepSeek-v3');
      await tester.enterText(_key('model-key-input'), 'temporary-fixture');
      await tester.pumpAndSettle();
      await _tap(tester, 'model-icon-picker');
      await _tap(tester, 'model-icon-meta');
      await _tap(tester, 'provider-field');
      await _tap(tester, 'provider-deepseek');
      expect(_text(tester, 'model-key-input'), isEmpty);
      await _tap(tester, 'provider-field');
      await _tap(tester, 'provider-custom');
      expect(_text(tester, 'custom-provider-name'), '开发区');
      expect(_text(tester, 'model-name-input'), 'org/DeepSeek-v3');
      expect(_text(tester, 'model-key-input'), isEmpty);
      expect(_icon(tester), AiBrand.meta);
      await _tap(tester, 'model-save');
      expect(_editor, findsNothing);
      final result = (await accounts.load()).byId(saved.id)!;
      expect(result.credentialRef, saved.credentialRef);
      expect(result.display.icons, {
        'team/gpt-4.1': 'qwen',
        'org/DeepSeek-v3': 'meta',
      });
      expect(result.display.name, '开发区');
      expect(result.profile.model, 'org/DeepSeek-v3');
    },
  );

  testWidgets(
    'reverting the last edit disables save and leaves without a prompt',
    (tester) async {
      await mount(tester);
      await tester.enterText(_key('custom-provider-name'), '临时名称');
      await tester.enterText(_key('custom-provider-name'), '办公室');
      await tester.pumpAndSettle();
      expect(
        tester.widget<ModelActionButton>(_key('model-save')).onPressed,
        isNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_editor, findsNothing);
      expect(find.text('放弃这次编辑？'), findsNothing);
    },
  );

  testWidgets('back on the same frame as the last change sees the draft', (
    tester,
  ) async {
    await mount(tester);
    await tester.enterText(_key('custom-provider-name'), '团队接入');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('放弃这次编辑？'), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(_text(tester, 'custom-provider-name'), '团队接入');
    await _tap(tester, 'model-save');
    expect(_editor, findsNothing);
    expect((await accounts.load()).active!.display.name, '团队接入');
  });

  testWidgets(
    'a slow account save keeps its own editor until the write finishes',
    (tester) async {
      await mount(tester);
      await tester.enterText(_key('model-key-input'), 'new-fixture');
      await tester.pumpAndSettle();
      vault.gate = Completer<void>();
      await tester.tap(_key('model-save'));
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 550));
      expect(_editor, findsOneWidget);
      await tester.tapAt(const Offset(33, 97));
      await tester.pump(const Duration(milliseconds: 550));
      expect(_editor, findsOneWidget);
      expect(find.text('放弃这次编辑？'), findsNothing);
      vault.gate!.complete();
      await tester.pumpAndSettle();
      expect(_editor, findsNothing);
      expect(
        vault.values[(await accounts.load()).byId(saved.id)!.credentialRef],
        'new-fixture',
      );
      expect(tester.takeException(), isNull);
    },
  );
}
