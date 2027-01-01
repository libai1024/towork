import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/appearance_skin_provider.dart';
import 'package:towork/app/chat_bootstrap_provider.dart';
import 'package:towork/app/free_workspace_bootstrap.dart';
import 'package:towork/app/local_profile_provider.dart';
import 'package:towork/app/workspace_command_provider.dart';
import 'package:towork/core/widgets/felt_face.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/features/settings/appearance_page.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/quick_assist_app.dart';
import 'package:towork/shell/router.dart';
import 'package:towork/theme/app_colors.dart';
import 'package:towork/theme/app_skin_theme.dart';
import 'package:towork/theme/app_theme.dart';

import 'support/free/fake_workspace.dart';

class _Setting implements AppearanceSkinStore {
  _Setting(this.choice);
  AppearanceSkin choice;
  int reads = 0;
  bool fail = false;
  Completer<void>? gate, readGate;
  final writes = <AppearanceSkin>[];

  @override
  Future<AppearanceSkin> load() async {
    reads++;
    await readGate?.future;
    if (fail) throw StateError('read');
    return choice;
  }

  @override
  Future<void> save(AppearanceSkin value) async {
    await gate?.future;
    if (fail) throw StateError('write');
    writes.add(value);
    choice = value;
  }
}

void main() {
  late _Setting skin;
  const quick = ValueKey('quick-frame');

  setUp(() {
    skin = _Setting(AppearanceSkin.standard);
  });

  Future<ProviderContainer> mount(
    WidgetTester tester, {
    bool panel = false,
    String location = AppRoutes.appearance,
    String theme = 'light',
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          appearanceSkinStoreProvider.overrideWithValue(skin),
          appPreferencesSnapshotProvider.overrideWith(
            (_) => AppPreferences(theme: theme, language: 'zh'),
          ),
          initialAppLocationProvider.overrideWithValue(location),
        ],
        child: panel
            ? const QuickAssistApp(home: SizedBox(key: quick))
            : const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(
        panel ? find.byType(QuickAssistApp) : find.byType(ToWorkApp),
      ),
    );
  }

  AppColors appearance(WidgetTester tester) =>
      AppColors.of(tester.element(find.byType(AppearancePage)));

  Future<void> startWorkspace(WidgetTester tester, {bool panel = false}) async {
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          appearanceSkinStoreProvider.overrideWithValue(skin),
          localChatLoaderProvider.overrideWith((_) async => null),
          appPreferencesStoreProvider.overrideWith(
            (_) async => FixturePreferencesStore(),
          ),
          workspaceCommandStoreProvider.overrideWith(
            (_) async => EmptyWorkspaceStore(),
          ),
          localProfileStoreProvider.overrideWith(
            (_) async => FixtureProfileStore(),
          ),
          initialAppLocationProvider.overrideWithValue(AppRoutes.appearance),
        ],
        child: FreeWorkspaceBootstrap(
          placeholder: (_, _) => const SizedBox(),
          child: panel
              ? const QuickAssistApp(home: SizedBox(key: quick))
              : const ToWorkApp(),
        ),
      ),
    );
    await tester.pump();
  }

  for (final panel in [true, false]) {
    testWidgets('保存的外观加载完成才显示首帧，一次读取后使用暖白 panel=$panel', (tester) async {
      skin.readGate = Completer<void>();
      await startWorkspace(tester, panel: panel);
      final content = panel ? find.byKey(quick) : find.byType(AppearancePage);
      expect(content, findsNothing);
      expect(skin.reads, 1);
      skin.readGate!.complete();
      await tester.pump();
      await tester.pump();
      expect(content, findsOneWidget);
      expect(AppColors.of(tester.element(content)), same(AppColors.light));
    });
  }

  testWidgets('读取皮肤异常或超时不会锁住工作区', (tester) async {
    skin.fail = true;
    await startWorkspace(tester);
    await tester.pumpAndSettle();
    expect(appearance(tester), same(AppColors.light));
    skin.fail = false;
    skin.readGate = Completer<void>();
    await startWorkspace(tester);
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pumpAndSettle();
    expect(appearance(tester), same(AppColors.light));
    skin.readGate!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('冬日暖绒首帧两种明暗的材质都就绪，跟随系统切换无过渡混色', (tester) async {
    skin.choice = AppearanceSkin.winterPlush;
    await tester.runAsync(ReferenceFelt.prepare);
    await startWorkspace(tester, panel: true);
    await tester.pumpAndSettle();
    final frame = find.byKey(quick);
    for (final mode in Brightness.values) {
      tester.platformDispatcher.platformBrightnessTestValue = mode;
      await tester.pump();
      expect(Theme.of(tester.element(frame)).brightness, mode);
      expect(ReferenceFelt.readyFor(mode), isNotNull);
      expect(
        tester
            .widget<MaterialApp>(find.byType(MaterialApp))
            .themeAnimationDuration,
        Duration.zero,
      );
    }
    tester.platformDispatcher.clearPlatformBrightnessTestValue();
    expect(AppSkinTheme.winter.lerp(null, .5).edgeOpacity, closeTo(.12, .001));
    expect(AppSkinTheme.winter.lerp(null, 1).edgeOpacity, 0);
  });

  testWidgets('减少动态效果对主窗口和快问的主题切换同时生效', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    for (final panel in [true, false]) {
      await mount(tester, panel: panel);
      expect(
        tester
            .widget<MaterialApp>(find.byType(MaterialApp))
            .themeAnimationDuration,
        Duration.zero,
      );
    }
  });

  testWidgets('默认暖白，字号在皮肤上方，不再提供旧版配色开关', (tester) async {
    await mount(tester);
    expect(appearance(tester), same(AppColors.light));
    expect(
      AppSkinTheme.warmWhiteOf(tester.element(find.byType(AppearancePage))),
      isTrue,
    );
    expect(find.byKey(const ValueKey('white-light-preview')), findsNothing);
    expect(find.byKey(const ValueKey('warm-white')), findsNothing);
    expect(find.text('暖白底色（默认）'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('字号')).dy,
      lessThan(tester.getTopLeft(find.text('皮肤')).dy),
    );
    expect(skin.writes, isEmpty);
  });

  testWidgets('深色和冬日暖绒保留原有外观', (tester) async {
    await mount(tester, theme: 'dark');
    expect(appearance(tester), same(AppColors.dark));
    skin.choice = AppearanceSkin.winterPlush;
    await mount(tester);
    expect(appearance(tester), same(AppColors.light));
    final theme = Theme.of(tester.element(find.byType(AppearancePage)));
    expect(theme.extension<AppSkinTheme>(), AppSkinTheme.winter);
    expect(theme.colorScheme, AppTheme.light.colorScheme);
    await mount(tester, theme: 'dark', panel: true);
    final context = tester.element(find.byKey(quick));
    expect(AppColors.of(context), same(AppColors.dark));
    expect(Theme.of(context).extension<AppSkinTheme>(), AppSkinTheme.winter);
  });

  testWidgets('快问窗口重新进入前台时同步皮肤，读取失败沿用已知值', (tester) async {
    await mount(tester, panel: true);
    BuildContext panel() => tester.element(find.byKey(quick));
    Future<void> resume() async {
      for (final state in const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
    }

    expect(AppColors.of(panel()), same(AppColors.light));
    skin.choice = AppearanceSkin.winterPlush;
    await resume();
    expect(Theme.of(panel()).extension<AppSkinTheme>(), AppSkinTheme.winter);
    skin.choice = AppearanceSkin.standard;
    skin.fail = true;
    await resume();
    expect(Theme.of(panel()).extension<AppSkinTheme>(), AppSkinTheme.winter);
    skin.fail = false;
    await resume();
    expect(AppSkinTheme.warmWhiteOf(panel()), isTrue);
    skin.choice = AppearanceSkin.summerSurf;
    await resume();
    expect(AppSkinTheme.summerOf(panel()), isTrue);
    expect(skin.writes, isEmpty);
  });

  testWidgets('皮肤切换不关闭键盘，不丢草稿、光标或输入焦点', (tester) async {
    final scope = await mount(tester, location: AppRoutes.home);
    await tester.tap(find.byKey(const ValueKey('switch-to-keyboard')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('chat-text-input'));
    await tester.enterText(field, '正在输入的文字');
    final editor = tester.widget<TextField>(field);
    const caret = TextSelection.collapsed(offset: 3);
    editor.controller!.selection = caret;
    final oldState = tester.state<EditableTextState>(find.byType(EditableText));
    for (final skin in [
      AppearanceSkin.winterPlush,
      AppearanceSkin.summerSurf,
      AppearanceSkin.standard,
    ]) {
      await scope.read(appearanceSkinProvider.notifier).select(skin);
      await tester.pumpAndSettle();
      expect(
        tester.state<EditableTextState>(find.byType(EditableText)),
        same(oldState),
      );
      expect(editor.focusNode!.hasFocus, isTrue);
      expect(editor.controller!.value.selection, caret);
    }
    expect(editor.controller!.text, '正在输入的文字');
    expect(editor.controller!.selection, caret);
    expect(editor.focusNode!.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('保存与刷新有序，保存失败不覆盖已生效的选择', (tester) async {
    final scope = await mount(tester);
    final controller = scope.read(appearanceSkinProvider.notifier);
    skin.gate = Completer<void>();
    final first = controller.select(AppearanceSkin.winterPlush);
    final reload = controller.refresh();
    final second = controller.select(AppearanceSkin.standard);
    skin.gate!.complete();
    await Future.wait([first, reload, second]);
    expect(skin.writes, [AppearanceSkin.winterPlush, AppearanceSkin.standard]);
    expect(scope.read(currentAppearanceSkinProvider), AppearanceSkin.standard);
    skin.fail = true;
    await expectLater(
      controller.select(AppearanceSkin.winterPlush),
      throwsStateError,
    );
    expect(scope.read(currentAppearanceSkinProvider), AppearanceSkin.standard);
    skin.fail = false;
    await controller.select(AppearanceSkin.winterPlush);
    expect(
      scope.read(currentAppearanceSkinProvider),
      AppearanceSkin.winterPlush,
    );
  });
}
