import 'dart:typed_data';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/appearance_skin_provider.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/core/widgets/felt_face.dart';
import 'package:towork/core/widgets/voice_prompt_wave.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/features/chat/widgets/voice_waveform.dart';
import 'package:towork/main.dart';
import 'package:towork/theme/app_theme.dart';

import '../../support/free/fake_speech.dart';

void main() {
  final voice = find.byKey(const ValueKey('voice-input'));
  final composer = find.byKey(const ValueKey('chat-composer'));
  const frame = ValueKey('voice-paint');
  final prompt = find.text('按住说话');
  final help = find.text('按住开始录音，松开发送');
  late FakeSpeechInput input;

  setUp(() => input = FakeSpeechInput());
  tearDown(() async {
    AppToast.dismiss();
    await input.bus.close();
  });

  Future<void> show(
    WidgetTester tester, {
    AppearanceSkin skin = AppearanceSkin.standard,
    Brightness brightness = Brightness.light,
    bool reduce = false,
    double scale = 1,
  }) async {
    if (skin == AppearanceSkin.winterPlush) {
      await tester.runAsync(() => ReferenceFelt.forBrightness(brightness));
    }
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: reduce);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentAppearanceSkinProvider.overrideWithValue(skin),
          prefetchOfflineSpeechProvider.overrideWithValue(() {}),
          speechInputProvider.overrideWithValue(input),
        ],
        child: const RepaintBoundary(key: frame, child: ToWorkApp()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<Uint8List> raster(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(frame),
    );
    final bytes = await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final data = await image.toByteData(format: ImageByteFormat.rawRgba);
        return data!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    });
    return bytes!;
  }

  for (final reduce in [true, false]) {
    testWidgets('只在进入语音模式时扫过一次，空闲时没有动画 reduce=$reduce', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: reduce);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Center(
            child: RepaintBoundary(
              key: frame,
              child: SizedBox(
                width: 220,
                child: VoicePromptWave(
                  color: Colors.black,
                  label: Text('按住说话', style: TextStyle(fontSize: 14)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final original = await raster(tester);
      await tester.pump(const Duration(milliseconds: 250));
      expect(listEquals(original, await raster(tester)), reduce);
      await tester.pump(const Duration(milliseconds: 500));
      expect(listEquals(original, await raster(tester)), isTrue);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  for (final skin in AppearanceSkin.values) {
    for (final brightness in Brightness.values) {
      testWidgets('触摸和取消不改变语音框像素或布局 $skin $brightness', (tester) async {
        await show(tester, skin: skin, brightness: brightness);
        final original = tester.getRect(voice);
        final rect = tester.getRect(composer);
        final word = tester.getRect(prompt);
        final before = await raster(tester);
        final gesture = await tester.startGesture(original.center);
        await tester.pump();
        for (final delay in [150, 270]) {
          await tester.pump(Duration(milliseconds: delay));
          expect(tester.getRect(voice), original);
          expect(tester.getRect(composer), rect);
          expect(tester.getRect(prompt), word);
          expect(listEquals(before, await raster(tester)), isTrue);
        }
        expect(input.preparations, 0);
        await gesture.cancel();
        await tester.pump(const Duration(milliseconds: 60));
        expect(listEquals(before, await raster(tester)), isTrue);
        expect(help, findsNothing);
        expect(input.starts, isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final reduce in [false, true]) {
    testWidgets('音量驱动波形，出字后仍然保留，减少动态效果时静止 reduce=$reduce', (tester) async {
      await show(tester, reduce: reduce);
      final hold = await tester.startGesture(tester.getCenter(voice));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      final id = input.starts.single;
      input.emit(id, SpeechEventKind.partial, text: '今天下午');
      input.bus.add(SpeechEvent(id, SpeechEventKind.level, level: .1));
      await tester.pumpAndSettle();
      expect(find.byType(VoiceLevelWave), findsOneWidget);
      expect(
        find.byKey(const ValueKey('voice-level-wave')),
        reduce ? findsNothing : findsOneWidget,
      );
      final before = await raster(tester);
      input.bus.add(SpeechEvent(id, SpeechEventKind.level, level: .95));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final between = await raster(tester);
      await tester.pumpAndSettle();
      final after = await raster(tester);
      expect(listEquals(before, between), reduce);
      expect(listEquals(between, after), reduce);
      await tester.pump(const Duration(milliseconds: 200));
      expect(listEquals(after, await raster(tester)), isTrue);
      await hold.cancel();
      await tester.pumpAndSettle();
      expect(find.byType(VoiceLevelWave), findsNothing);
    });
  }

  testWidgets('轻点在原位解释，重复轻点续时，不盖住录音层', (tester) async {
    await show(tester);
    final before = tester.getRect(composer);
    await tester.tap(voice);
    await tester.pumpAndSettle();
    expect(find.descendant(of: voice, matching: help), findsOneWidget);
    expect(tester.getRect(composer), before);
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.tap(voice);
    await tester.pump(const Duration(milliseconds: 1200));
    expect(help, findsOneWidget);
    expect(input.preparations, 0);
    await tester.pump(const Duration(seconds: 2));
    expect(prompt, findsOneWidget);
    await tester.tap(voice);
    await tester.pumpAndSettle();
    final hold = await tester.startGesture(tester.getCenter(voice));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(help, findsNothing);
    expect(input.starts, hasLength(1));
    await hold.cancel();
    await tester.pumpAndSettle();
    expect(help, findsNothing);
  });

  testWidgets('双倍字号时保留完整提示，录音开始后撤掉提示', (tester) async {
    await show(tester, scale: 2);
    final before = tester.getRect(composer);
    await tester.tap(voice);
    await tester.pumpAndSettle();
    expect(help, findsOneWidget);
    expect(tester.getRect(composer), before);
    final hold = await tester.startGesture(tester.getCenter(voice));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(help, findsNothing);
    expect(input.starts, hasLength(1));
    await hold.cancel();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
