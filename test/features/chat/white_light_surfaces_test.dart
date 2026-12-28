import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/appearance_skin_provider.dart';
import 'package:towork/app/attachment_provider.dart';
import 'package:towork/core/widgets/glass_surface.dart';
import 'package:towork/features/chat/view_models/speech_capture_controller.dart';
import 'package:towork/features/chat/widgets/chat_model_button.dart';
import 'package:towork/features/chat/widgets/chat_voice_feedback.dart';
import 'package:towork/features/chat/widgets/voice_gesture_geometry.dart'
    show VoiceGestureGeometry;
import 'package:towork/features/chat/widgets/winter_recording.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/main.dart';
import 'package:towork/theme/app_colors.dart';
import 'package:towork/theme/app_theme.dart';
import 'package:towork/theme/white_light_surfaces.dart';

void main() {
  Finder key(String name) => find.byKey(ValueKey(name));
  Iterable<ShapeDecoration> shapes(WidgetTester tester, Finder surface) =>
      tester
          .widgetList<DecoratedBox>(
            find.descendant(of: surface, matching: find.byType(DecoratedBox)),
          )
          .map((box) => box.decoration)
          .whereType<ShapeDecoration>();

  testWidgets('左右悬浮控件同一材质，白色输入框不做背景模糊，高对比度回退到实底', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [whiteLightEnabledProvider.overrideWithValue(true)],
        child: const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();
    final rails = [key('chat-header-menu'), key('chat-header-glass')];
    final composer = key('chat-composer');
    Finder blur(Finder root) => find.descendant(
      of: root,
      matching: find.byWidgetPredicate((w) => w is BackdropFilter && w.enabled),
    );
    for (final side in rails) {
      expect(
        shapes(tester, side).any((s) => s.gradient == WhiteLightSurfaces.rail),
        isTrue,
      );
      expect(
        shapes(
          tester,
          side,
        ).any((s) => s.shadows == WhiteLightSurfaces.railShadows),
        isTrue,
      );
      expect(blur(side), findsOneWidget);
    }
    final plate = shapes(tester, composer);
    expect(plate.any((s) => s.color == Colors.white), isTrue);
    expect(
      plate.any((s) => s.shadows == WhiteLightSurfaces.composerShadows),
      isTrue,
    );
    expect(blur(composer), findsNothing);
    for (final control in [key('add-attachment'), key('switch-to-keyboard')]) {
      expect(tester.getSize(control).height, greaterThanOrEqualTo(48));
      expect(control.hitTestable(), findsOneWidget);
    }
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    for (final control in [key('add-attachment'), key('switch-to-keyboard')]) {
      final boxes = tester.widgetList<DecoratedBox>(
        find.descendant(of: control, matching: find.byType(DecoratedBox)),
      );
      expect(
        boxes
            .map((b) => b.decoration)
            .whereType<BoxDecoration>()
            .any(
              (d) => d.border?.top.color == AppColors.whiteLight.labelSecondary,
            ),
        isTrue,
      );
    }
    for (final target in [...rails, composer]) {
      expect(blur(target), findsNothing);
      expect(
        shapes(
          tester,
          target,
        ).any((s) => s.gradient != null || (s.shadows?.isNotEmpty ?? false)),
        isFalse,
      );
    }
  });

  testWidgets('白色模式的模型菜单、附件面板和侧栏分别使用自己的透明度和阴影', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          whiteLightEnabledProvider.overrideWithValue(true),
          chatAttachmentsEnabledProvider.overrideWithValue(true),
        ],
        child: const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();

    void checkSurface(Finder surface) {
      final glass = tester.widget<GlassSurface>(surface);
      final plate = shapes(tester, surface);
      expect(plate.any((s) => s.gradient == WhiteLightSurfaces.rail), isFalse);
      expect(
        plate.any((s) => s.shadows == WhiteLightSurfaces.railShadows),
        isFalse,
      );
      final tint = AppColors.whiteLight.bgPrimary.withValues(
        alpha: glass.opacity ?? .92,
      );
      expect(plate.any((s) => s.color == tint), isTrue);
      if (!glass.elevated) expect(plate.first.shadows, isEmpty);
    }

    await tester.tap(key('add-attachment'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(ChatModelButton)).height,
      greaterThanOrEqualTo(48),
    );
    await tester.tap(find.byType(ChatModelButton));
    await tester.pumpAndSettle();
    checkSurface(key('model-picker'));
    await tester.tapAt(const Offset(10, 200));
    await tester.pumpAndSettle();
    await tester.tap(key('add-attachment'));
    await tester.pumpAndSettle();
    checkSurface(
      find
          .ancestor(of: find.text('附件和模型'), matching: find.byType(GlassSurface))
          .first,
    );
    await tester.tapAt(const Offset(10, 12));
    await tester.pumpAndSettle();
    await tester.tap(key('chat-header-menu'));
    await tester.pumpAndSettle();
    checkSurface(key('sidebar-profile'));
    expect(tester.takeException(), isNull);
  });

  Future<void> recording(
    WidgetTester tester, {
    VoiceZone zone = VoiceZone.none,
    bool holding = true,
    Size size = const Size(390, 844),
    double scale = 1,
    bool highContrast = false,
    bool accessibleNavigation = false,
    String language = 'zh',
  }) async {
    final levels = SpeechMeter();
    addTearDown(levels.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.whiteLight,
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationDelegates,
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(scale),
            highContrast: highContrast,
            accessibleNavigation: accessibleNavigation,
          ),
          child: VoiceRecordingPanel(
            snapshot: SpeechCaptureState(
              phase: SpeechPhase.recording,
              text: '明天下午三点提醒我开会。' * 12,
            ),
            levels: levels,
            zone: zone,
            targets: GlobalKey(),
            holding: holding,
            onActivate: () {},
            onCancel: holding ? null : () {},
            onEdit: holding ? null : () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final size in [
    const Size(320, 620),
    const Size(360, 780),
    const Size(480, 200),
    const Size(720, 320),
  ]) {
    testWidgets('大字号日文操作文字四角都在滑动区域内 $size', (tester) async {
      for (final left in [true, false]) {
        await recording(
          tester,
          size: size,
          scale: 2.3,
          language: 'ja',
          zone: left ? VoiceZone.cancel : VoiceZone.revise,
        );
        final target = key(
          left ? 'voice-target-cancel' : 'voice-target-revise',
        );
        final label = find.descendant(
          of: target,
          matching: find.text(left ? 'キャンセル' : '編集'),
        );
        final box = tester.renderObject<RenderBox>(label);
        final bounds = Offset.zero & box.size;
        final geometry = VoiceGestureGeometry(size);
        for (final point in [
          bounds.topLeft,
          bounds.topRight,
          bounds.bottomLeft,
          bounds.bottomRight,
        ]) {
          final global = box.localToGlobal(point);
          expect(
            geometry.wing(left).contains(global),
            isTrue,
            reason: '$global in $size',
          );
        }
        expect(tester.widget<Text>(label).maxLines, 1);
        expect(tester.getSize(target).height, greaterThanOrEqualTo(44));
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('高对比和辅助导航模式为录音弧面补充边线', (tester) async {
    final outlines = key('voice-action-outlines');
    await recording(tester);
    expect(outlines, findsNothing);
    await recording(tester, highContrast: true);
    expect(outlines, findsOneWidget);
    await recording(tester, accessibleNavigation: true);
    expect(outlines, findsOneWidget);
  });

  for (final zone in VoiceZone.values) {
    testWidgets('浅色转写文字和提示随手势变化 $zone', (tester) async {
      await recording(tester, zone: zone);
      final phrase = key('voice-live-text');
      final ink = tester.widget<Text>(phrase).style!.color;
      final background = tester
          .widget<RecordingSurface>(
            find.ancestor(of: phrase, matching: find.byType(RecordingSurface)),
          )
          .color;
      final c = AppColors.whiteLight;
      final cancel = zone == VoiceZone.cancel;
      expect(background, cancel ? c.overdueSurface : c.bgPrimary);
      expect(ink, cancel ? c.overdueForeground : c.labelPrimary);
      final cue = tester.widget<Text>(key('voice-inline-status'));
      expect(cue.style!.color, switch (zone) {
        VoiceZone.cancel => c.overdueForeground,
        VoiceZone.revise => c.accentText,
        VoiceZone.none => c.labelSecondary,
      });
      expect(
        (background!.computeLuminance() + .05) /
            (ink!.computeLuminance() + .05),
        greaterThanOrEqualTo(4.5),
      );
    });
  }

  for (final size in [
    const Size(320, 620),
    const Size(640, 300),
    const Size(480, 200),
  ]) {
    for (final holding in [false, true]) {
      testWidgets('大字号小窗口的转写和录音操作不相互覆盖 $size holding=$holding', (tester) async {
        await recording(tester, holding: holding, size: size, scale: 2);
        final cue = tester.getRect(key('voice-inline-status'));
        final cancel = tester.getRect(key('voice-target-cancel'));
        final edit = tester.getRect(key('voice-target-revise'));
        final result = tester.getRect(find.byType(RecordingSurface));
        expect(result.bottom, lessThanOrEqualTo(cue.top));
        expect(result.top, greaterThanOrEqualTo(0));
        expect(cue.bottom, lessThanOrEqualTo(cancel.top));
        expect(cue.bottom, lessThanOrEqualTo(edit.top));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
