import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/appearance_skin_provider.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/core/widgets/app_button.dart';
import 'package:towork/core/widgets/glass_surface.dart';
import 'package:towork/core/widgets/plush_edge.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/features/settings/widgets/appearance_skin_picker.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';
import 'package:towork/theme/app_colors.dart';
import 'package:towork/theme/app_skin_theme.dart';
import 'package:towork/theme/app_theme.dart';

class _MemorySkinStore implements AppearanceSkinStore {
  AppearanceSkin skin = AppearanceSkin.standard;

  @override
  Future<AppearanceSkin> load() async => skin;

  @override
  Future<void> save(AppearanceSkin skin) async => this.skin = skin;
}

void main() {
  test('skin has a safe default and preserves each base color palette', () {
    expect(AppearanceSkin.fromKey(null), AppearanceSkin.standard);
    expect(AppearanceSkin.fromKey('future'), AppearanceSkin.standard);
    expect(AppearanceSkin.fromKey('winter_plush'), AppearanceSkin.winterPlush);
    expect(AppTheme.lightFor(AppearanceSkin.standard), same(AppTheme.light));
    expect(AppTheme.darkFor(AppearanceSkin.standard), same(AppTheme.dark));
    for (final (base, winter) in [
      (AppTheme.light, AppTheme.lightFor(AppearanceSkin.winterPlush)),
      (AppTheme.dark, AppTheme.darkFor(AppearanceSkin.winterPlush)),
    ]) {
      expect(winter.colorScheme, base.colorScheme);
      expect(winter.textTheme, base.textTheme);
      expect(winter.scaffoldBackgroundColor, base.scaffoldBackgroundColor);
    }
  });

  testWidgets('appearance saves and restores the skin independently of dark', (
    tester,
  ) async {
    final storage = _MemorySkinStore();
    Future<void> open() async {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            appearanceSkinStoreProvider.overrideWithValue(storage),
            appPreferencesSnapshotProvider.overrideWith(
              (ref) => const AppPreferences(theme: 'dark', language: 'zh'),
            ),
            initialAppLocationProvider.overrideWithValue(AppRoutes.appearance),
          ],
          child: const ToWorkApp(),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open();
    final picker = find.byType(AppearanceSkinPicker);
    ThemeData theme() => Theme.of(tester.element(picker));
    expect(theme().brightness, Brightness.dark);
    expect(theme().extension<AppSkinTheme>(), isNull);
    final winter = find.text('冬日暖绒');
    await tester.ensureVisible(winter);
    await tester.pumpAndSettle();
    await tester.tap(winter);
    await tester.pumpAndSettle();
    expect(storage.skin, AppearanceSkin.winterPlush);
    expect(theme().brightness, Brightness.dark);
    expect(theme().extension<AppColors>(), same(AppColors.dark));
    expect(theme().extension<AppSkinTheme>(), AppSkinTheme.winter);

    await open();
    expect(theme().extension<AppSkinTheme>(), AppSkinTheme.winter);
    final standard = find.text('暖白底色（默认）');
    await tester.ensureVisible(standard);
    await tester.pumpAndSettle();
    await tester.tap(standard);
    await tester.pumpAndSettle();
    expect(storage.skin, AppearanceSkin.standard);
    expect(theme().extension<AppSkinTheme>(), isNull);
    expect(theme().brightness, Brightness.dark);
  });

  testWidgets('texture preserves geometry, controls and focused draft', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var taps = 0;
    Future<void> mount(AppearanceSkin skin, {bool highContrast = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightFor(skin),
          themeAnimationDuration: Duration.zero,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(highContrast: highContrast),
            child: child!,
          ),
          home: Scaffold(
            body: Column(
              children: [
                GlassSurface(
                  child: TextField(
                    key: const ValueKey('draft'),
                    focusNode: focus,
                  ),
                ),
                AppButton(label: 'Send', onPressed: () => taps++),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    int paintedEdges() => tester
        .widgetList<PlushEdge>(find.byType(PlushEdge))
        .where((edge) => edge.ink != null)
        .length;

    await mount(AppearanceSkin.standard);
    final draft = find.byKey(const ValueKey('draft'));
    await tester.enterText(draft, 'unsubmitted draft');
    final editable = find.byType(EditableText);
    final before = tester.state<EditableTextState>(editable);
    final button = find.byType(AppButton);
    final semantics = find.descendant(
      of: button,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == 'Send',
      ),
    );
    expect(tester.widget<Semantics>(semantics).properties.button, isTrue);
    final bounds = tester.getRect(button);
    expect(paintedEdges(), 0);
    await mount(AppearanceSkin.winterPlush);
    expect(paintedEdges(), greaterThanOrEqualTo(2));
    expect(tester.state<EditableTextState>(editable), same(before));
    expect(focus.hasFocus, isTrue);
    expect(find.text('unsubmitted draft'), findsOneWidget);
    expect(tester.getRect(button), bounds);
    expect(tester.widget<Semantics>(semantics).properties.button, isTrue);

    await mount(AppearanceSkin.winterPlush, highContrast: true);
    expect(paintedEdges(), 0);
    expect(tester.state<EditableTextState>(editable), same(before));
    expect(focus.hasFocus, isTrue);
    await tester.tap(button);
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });
}
