import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/appearance_skin_provider.dart';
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

class _Setting<T> implements AppearanceSettingStore<T> {
  _Setting(this.choice);
  T choice;
  int reads = 0;
  bool fail = false;
  Completer<void>? gate;
  final writes = <T>[];

  @override
  Future<T> load() async {
    reads++;
    if (fail) throw StateError('read');
    return choice;
  }

  @override
  Future<void> save(T value) async {
    await gate?.future;
    if (fail) throw StateError('write');
    writes.add(value);
    choice = value;
  }
}

void main() {
  late _Setting<bool> preview;
  late _Setting<AppearanceSkin> skin;
  final toggle = find.byKey(const ValueKey('white-light-preview'));
  const quick = ValueKey('quick-frame');

  setUp(() {
    preview = _Setting(true);
    skin = _Setting(AppearanceSkin.standard);
  });

  Future<ProviderContainer> mount(
    WidgetTester tester, {
    bool trial = true,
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
          lightPreviewBuildProvider.overrideWithValue(trial),
          whitePreviewStoreProvider.overrideWithValue(preview),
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

  testWidgets('普通构建不读取预览开关，也不改变原有默认浅色', (tester) async {
    await mount(tester, trial: false);
    expect(appearance(tester), same(AppColors.light));
    expect(toggle, findsNothing);
    expect(preview.reads, 0);
    expect(preview.writes, isEmpty);
  });

  testWidgets('体验包切换浅色可对照，重启后保留选择，且不写入皮肤', (tester) async {
    final scope = await mount(tester);
    expect(appearance(tester), same(AppColors.whiteLight));
    expect(find.text('Claude 白预览'), findsOneWidget);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(appearance(tester), same(AppColors.light));
    expect(preview.writes, [false]);
    expect(skin.writes, isEmpty);
    expect(scope.read(appPreferencesSnapshotProvider).theme, 'light');
    await mount(tester);
    expect(appearance(tester), same(AppColors.light));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(appearance(tester), same(AppColors.whiteLight));
    expect(preview.writes, [false, true]);
  });

  testWidgets('深色和冬日软绒保留原有外观', (tester) async {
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

  testWidgets('快问窗口重新进入前台时同步预览和皮肤，读取失败沿用已知值', (tester) async {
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

    expect(AppColors.of(panel()), same(AppColors.whiteLight));
    preview.choice = false;
    await resume();
    expect(AppColors.of(panel()), same(AppColors.light));
    preview.fail = true;
    await resume();
    expect(AppColors.of(panel()), same(AppColors.light));
    skin.choice = AppearanceSkin.winterPlush;
    await resume();
    expect(Theme.of(panel()).extension<AppSkinTheme>(), AppSkinTheme.winter);
    expect(preview.writes, isEmpty);
  });

  testWidgets('预览切换不关闭键盘，不丢草稿、光标或输入焦点', (tester) async {
    final scope = await mount(tester, location: AppRoutes.home);
    await tester.tap(find.byKey(const ValueKey('switch-to-keyboard')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('chat-text-input'));
    await tester.enterText(field, '正在输入的文字');
    final editor = tester.widget<TextField>(field);
    const caret = TextSelection.collapsed(offset: 3);
    editor.controller!.selection = caret;
    final oldState = tester.state<EditableTextState>(find.byType(EditableText));
    await scope.read(whitePreviewProvider.notifier).select(false);
    await tester.pumpAndSettle();
    expect(
      tester.state<EditableTextState>(find.byType(EditableText)),
      same(oldState),
    );
    expect(editor.controller!.text, '正在输入的文字');
    expect(editor.controller!.selection, caret);
    expect(editor.focusNode!.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('保存与刷新有序，保存失败不覆盖已生效的选择', (tester) async {
    final scope = await mount(tester);
    final controller = scope.read(whitePreviewProvider.notifier);
    preview.gate = Completer<void>();
    final first = controller.select(false);
    final reload = controller.refresh();
    final second = controller.select(true);
    preview.gate!.complete();
    await Future.wait([first, reload, second]);
    expect(preview.writes, [false, true]);
    expect(scope.read(whiteLightEnabledProvider), isTrue);
    preview.fail = true;
    await expectLater(controller.select(false), throwsStateError);
    expect(scope.read(whiteLightEnabledProvider), isTrue);
    preview.fail = false;
    await controller.select(false);
    expect(scope.read(whiteLightEnabledProvider), isFalse);
  });
}
