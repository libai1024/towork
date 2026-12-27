import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/appearance_skin_provider.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/main.dart';

import '../../support/free/fake_speech.dart';

void main() {
  final voice = find.byKey(const ValueKey('voice-input'));
  final composer = find.byKey(const ValueKey('chat-composer'));
  final cue = find.byKey(const ValueKey('voice-press-shade'));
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
    bool white = false,
    bool reduce = false,
    double scale = 1,
  }) async {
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
          whiteLightEnabledProvider.overrideWithValue(white),
          prefetchOfflineSpeechProvider.overrideWithValue(() {}),
          speechInputProvider.overrideWithValue(input),
        ],
        child: const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  double pressure(WidgetTester tester) {
    final decoration =
        tester.widget<DecoratedBox>(cue).decoration as BoxDecoration;
    return decoration.color!.a;
  }

  for (final reduce in [false, true]) {
    for (final white in [true, false]) {
      testWidgets('短按有反馈且没有录音，提起还原命中区域 white=$white reduce=$reduce', (
        tester,
      ) async {
        await show(tester, white: white, reduce: reduce);
        final original = tester.getRect(voice);
        final start = original.center;
        final rect = tester.getRect(composer);
        final word = tester.getRect(prompt);
        expect(pressure(tester), 0);
        final gesture = await tester.startGesture(start);
        await tester.pump();
        if (!reduce) await tester.pump(const Duration(milliseconds: 130));
        expect(pressure(tester), greaterThan(0));
        expect(tester.getRect(voice), original);
        expect(tester.getRect(composer), rect);
        if (reduce) expect(tester.getRect(prompt), word);
        expect(input.preparations, 0);
        await gesture.cancel();
        await tester.pumpAndSettle();
        expect(pressure(tester), 0);
        expect(help, findsNothing);
        expect(input.starts, isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('轻点在原位解释，重复轻点续时，不盖住录音层', (tester) async {
    await show(tester, white: true);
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
