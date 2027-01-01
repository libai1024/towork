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
import 'package:towork/features/settings/widgets/skin_preview.dart';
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
    for (final skin in AppearanceSkin.values) {
      expect(AppearanceSkin.fromKey(skin.storageKey), skin);
    }
    expect(AppearanceSkin.fromKey(null), AppearanceSkin.standard);
    expect(AppearanceSkin.fromKey('future'), AppearanceSkin.standard);
    expect(AppearanceSkin.fromKey('winter_plush'), AppearanceSkin.winterPlush);
    expect(AppTheme.lightFor(AppearanceSkin.standard), same(AppTheme.light));
    expect(AppTheme.darkFor(AppearanceSkin.standard), same(AppTheme.dark));
    for (final (base, themed) in [
      (AppTheme.light, AppTheme.lightFor(AppearanceSkin.summerSurf)),
      (AppTheme.dark, AppTheme.darkFor(AppearanceSkin.summerSurf)),
      (AppTheme.light, AppTheme.lightFor(AppearanceSkin.winterPlush)),
      (AppTheme.dark, AppTheme.darkFor(AppearanceSkin.winterPlush)),
    ]) {
      expect(themed.colorScheme, base.colorScheme);
      expect(themed.textTheme, base.textTheme);
      expect(themed.scaffoldBackgroundColor, base.scaffoldBackgroundColor);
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
    final summer = find.text('夏日浪花');
    await tester.ensureVisible(summer);
    await tester.pumpAndSettle();
    await tester.tap(summer);
    await tester.pumpAndSettle();
    expect(storage.skin, AppearanceSkin.summerSurf);
    await open();
    expect(theme().extension<AppSkinTheme>(), AppSkinTheme.summer);
    expect(theme().brightness, Brightness.dark);
    final standard = find.text('暖白底色（默认）');
    await tester.ensureVisible(standard);
    await tester.pumpAndSettle();
    await tester.tap(standard);
    await tester.pumpAndSettle();
    expect(storage.skin, AppearanceSkin.standard);
    expect(theme().extension<AppSkinTheme>(), isNull);
    expect(theme().brightness, Brightness.dark);
  });

  testWidgets('三张预览按手机比例横排，左右滑动切换皮肤', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = _MemorySkinStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appearanceSkinStoreProvider.overrideWithValue(store),
          appPreferencesSnapshotProvider.overrideWith(
            (_) => const AppPreferences(theme: 'light', language: 'zh'),
          ),
          initialAppLocationProvider.overrideWithValue(AppRoutes.appearance),
        ],
        child: const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();
    final gallery = find.byKey(const ValueKey('skin-gallery'));
    await tester.ensureVisible(gallery);
    await tester.pumpAndSettle();
    final previews = find.byType(SkinPreview);
    expect(previews, findsNWidgets(3));
    List<Rect> rects() => [
      for (var i = 0; i < 3; i++) tester.getRect(previews.at(i)),
    ];
    final original = rects();
    for (final (index, rect) in original.indexed) {
      expect(rect.size.aspectRatio, closeTo(390 / 844, .001));
      expect(rect.top, original.first.top);
      if (index > 0) expect(rect.left, greaterThan(original[index - 1].right));
    }
    for (final (delta, expected) in const [
      (-86.0, AppearanceSkin.winterPlush),
      (-86.0, AppearanceSkin.summerSurf),
      (-86.0, AppearanceSkin.summerSurf),
      (86.0, AppearanceSkin.winterPlush),
      (86.0, AppearanceSkin.standard),
    ]) {
      await tester.drag(gallery, Offset(delta, 0));
      await tester.pumpAndSettle();
      expect(store.skin, expected);
      expect(rects(), original);
      expect(
        find.ancestor(
          of: previews,
          matching: find.byWidgetPredicate(
            (w) => w is PlushEdge && w.ink != null,
          ),
        ),
        findsNothing,
        reason: '选中冬日暖绒后，绒边仍只应出现在它自己的预览里',
      );
    }
    await tester.drag(gallery, const Offset(4, 120));
    await tester.pumpAndSettle();
    expect(store.skin, AppearanceSkin.standard);
    expect(tester.takeException(), isNull);
  });

  testWidgets('大字号窄屏仍可查看并点击所有皮肤预览', (tester) async {
    final store = _MemorySkinStore();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final locale in ['zh', 'en', 'ja']) {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            appearanceSkinStoreProvider.overrideWithValue(store),
            appPreferencesSnapshotProvider.overrideWith(
              (ref) => AppPreferences(theme: 'light', language: locale),
            ),
            initialAppLocationProvider.overrideWithValue(AppRoutes.appearance),
          ],
          child: const ToWorkApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byType(AppearanceSkinPicker),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      for (final skin in AppearanceSkin.values) {
        final row = find.byKey(ValueKey(skin));
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        final sample = find.descendant(
          of: row,
          matching: find.byType(SkinPreview),
        );
        await tester.tapAt(tester.getCenter(sample));
        await tester.pumpAndSettle();
        expect(store.skin, skin, reason: locale);
        expect(tester.takeException(), isNull);
      }
    }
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
