import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/appearance_skin_provider.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/core/widgets/plush_edge.dart';
import 'package:towork/core/widgets/surf_foam_painter.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/features/chat/widgets/summer_recording.dart';
import 'package:towork/features/chat/widgets/voice_gesture_geometry.dart';
import 'package:towork/features/chat/widgets/winter_recording.dart';
import 'package:towork/main.dart';
import 'package:towork/theme/app_colors.dart';
import 'package:towork/theme/app_skin_theme.dart';
import 'package:towork/theme/summer_surf_palette.dart';

import '../../support/free/fake_speech.dart';

void main() {
  Finder key(String name) => find.byKey(ValueKey(name));
  final foam = find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is SurfFoamPainter,
  );
  final felt = find.byWidgetPredicate((w) => w is PlushEdge && w.ink != null);
  final voice = key('voice-input');
  final composer = key('chat-composer');
  final rails = [key('chat-header-menu'), key('chat-header-glass')];

  Future<FakeSpeechInput> show(WidgetTester tester, Brightness mode) async {
    final input = FakeSpeechInput();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    addTearDown(input.bus.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentAppearanceSkinProvider.overrideWithValue(
            AppearanceSkin.summerSurf,
          ),
          appPreferencesSnapshotProvider.overrideWith(
            (_) => AppPreferences(theme: mode.name, language: 'zh'),
          ),
          speechInputProvider.overrideWithValue(input),
          prefetchOfflineSpeechProvider.overrideWithValue(() {}),
        ],
        child: const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();
    return input;
  }

  for (final mode in Brightness.values) {
    final surf = mode == Brightness.light
        ? SummerSurfPalette.light
        : SummerSurfPalette.night;
    final colors = mode == Brightness.light ? AppColors.light : AppColors.dark;

    testWidgets('手机两侧浮层和输入框使用浪花，不使用绒边 $mode', (tester) async {
      await show(tester, mode);
      expect(felt, findsNothing);
      expect(AppColors.of(tester.element(composer)).bgGround, surf.ground);
      expect(PlushEdgeScope.referenceHomeOf(tester.element(composer)), isFalse);
      for (final target in [...rails, composer]) {
        final layer = find.descendant(of: target, matching: foam);
        final painter =
            tester.widget<CustomPaint>(layer).painter as SurfFoamPainter;
        expect(painter.composer, target == composer);
        expect(painter.dark, mode == Brightness.dark);
        expect(painter.hitTest(Offset.zero), isFalse);
      }
      expect(tester.getSize(composer).height, 56);
      for (final id in [
        'voice-input',
        'add-attachment',
        'switch-to-keyboard',
      ]) {
        expect(tester.getSize(key(id)).height, greaterThanOrEqualTo(48));
      }
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.tap(key('switch-to-keyboard'));
      await tester.pumpAndSettle();
      final field = key('chat-text-input');
      await tester.enterText(field, '我的草稿');
      final state = tester.state<EditableTextState>(find.byType(EditableText));
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      for (final features in [
        const FakeAccessibilityFeatures(highContrast: true),
        const FakeAccessibilityFeatures(accessibleNavigation: true),
      ]) {
        tester.platformDispatcher.accessibilityFeaturesTestValue = features;
        await tester.pumpAndSettle();
        expect(foam, findsNothing);
        expect(felt, findsNothing);
        expect(AppSkinTheme.summerOf(tester.element(composer)), isFalse);
        expect(
          tester.state<EditableTextState>(find.byType(EditableText)),
          same(state),
        );
        expect(tester.widget<TextField>(field).controller!.text, '我的草稿');
        expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('夏日转写卡、编辑和取消保持原有手势 $mode', (tester) async {
      final input = await show(tester, mode);
      final hold = await tester.startGesture(tester.getCenter(voice));
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      final id = input.starts.single;
      const line = '下周去海边';
      input.emit(id, SpeechEventKind.partial, text: line);
      await tester.pumpAndSettle();
      expect(find.byType(WinterRecordingBackdrop), findsNothing);
      final back = find.byType(SummerRecordingBackdrop);
      final text = key('voice-live-text');
      BoxDecoration card() =>
          tester
                  .widget<Container>(
                    find
                        .ancestor(of: text, matching: find.byType(Container))
                        .first,
                  )
                  .decoration!
              as BoxDecoration;
      expect(card().gradient, surf.transcript);
      expect(tester.widget<Text>(text).style!.color, surf.ink);
      expect(tester.widget<SummerRecordingBackdrop>(back).zone, VoiceZone.none);
      await hold.moveTo(tester.getCenter(key('voice-target-cancel')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SummerRecordingBackdrop>(back).zone,
        VoiceZone.cancel,
      );
      expect(card().color, colors.overdueSurface);
      expect(card().gradient, isNull);
      expect(tester.widget<Text>(text).style!.color, colors.overdueForeground);
      await hold.moveTo(tester.getCenter(key('voice-target-revise')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SummerRecordingBackdrop>(back).zone,
        VoiceZone.revise,
      );
      expect(card().border!.top.color, surf.wave);
      expect(card().gradient, surf.transcript);
      await hold.up();
      await tester.pump();
      input.emit(id, SpeechEventKind.finalResult, text: line);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(key('chat-text-input')).controller!.text,
        line,
      );
      expect(back, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
