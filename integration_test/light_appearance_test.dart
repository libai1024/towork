import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/appearance_skin_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/domain/models/settings.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/main.dart';
import 'package:towork/theme/app_colors.dart';

import '../test/support/free/fake_speech.dart';

class _Preview implements AppearanceSettingStore<bool> {
  bool enabled = false;
  @override
  Future<bool> load() async => enabled;
  @override
  Future<void> save(bool value) async => enabled = value;
}

/// Compare the same Flutter widgets, text, gesture and device in both modes.
/// All input and settings stay in memory. No microphone, network or credentials.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'light surfaces follow live dictation without losing the gesture',
    (tester) async {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      final speech = FakeSpeechInput();
      final root = GlobalKey();
      final scope = ProviderContainer(
        overrides: [
          appPreferencesSnapshotProvider.overrideWith(
            (_) => const AppPreferences(theme: 'light', language: 'zh'),
          ),
          userProfileProvider.overrideWithValue(
            const UserProfile(nickname: '小林', tier: '免费版'),
          ),
          currentAppearanceSkinProvider.overrideWithValue(
            AppearanceSkin.standard,
          ),
          lightPreviewBuildProvider.overrideWithValue(true),
          whitePreviewStoreProvider.overrideWithValue(_Preview()),
          speechInputProvider.overrideWithValue(speech),
          prefetchOfflineSpeechProvider.overrideWithValue(() {}),
        ],
      );
      addTearDown(speech.bus.close);
      addTearDown(scope.dispose);
      await tester.pumpWidget(
        RepaintBoundary(
          key: root,
          child: UncontrolledProviderScope(
            container: scope,
            child: const ToWorkApp(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder keyed(String name) => find.byKey(ValueKey(name));
      final images = <String, String>{};
      binding.reportData = {'screenshots': images};
      Future<void> capture(String name, {TestGesture? contact}) async {
        if (contact == null) {
          await tester.pumpAndSettle();
        } else {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 145));
        }
        expect(tester.takeException(), isNull, reason: name);
        final boundary =
            root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = boundary.toImageSync(
          pixelRatio: tester.view.devicePixelRatio,
        );
        try {
          // End the short press before waiting for PNG encoding, which can
          // take longer than the platform's long-press threshold.
          await contact?.cancel();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          images['${Platform.operatingSystem}-$name'] = base64Encode(
            bytes!.buffer.asUint8List(),
          );
        } finally {
          image.dispose();
        }
      }

      Future<void> compare(String name) async {
        for (final white in [false, true]) {
          await scope.read(whitePreviewProvider.notifier).select(white);
          await tester.pumpAndSettle();
          final colors = AppColors.of(tester.element(keyed('home-greeting')));
          expect(colors.whitePreview, white);
          await capture('${white ? 'white' : 'paper'}-$name');
        }
      }

      final targets = [
        'chat-header-menu',
        'chat-header-glass',
        'chat-composer',
      ];
      final frames = {
        for (final key in targets) key: tester.getRect(keyed(key)),
      };
      await compare('home');
      for (final key in targets) {
        expect(tester.getRect(keyed(key)), frames[key]);
      }
      for (final key in [
        'switch-to-keyboard',
        'add-attachment',
        'voice-input',
      ]) {
        expect(keyed(key).hitTestable(), findsOneWidget);
        expect(tester.getSize(keyed(key)).height, greaterThanOrEqualTo(44));
      }

      final voice = keyed('voice-input');
      for (final scene in ['press', 'hint']) {
        for (final white in [false, true]) {
          await scope.read(whitePreviewProvider.notifier).select(white);
          await tester.pumpAndSettle();
          final name = '${white ? 'white' : 'paper'}-$scene';
          if (scene == 'press') {
            final contact = await tester.startGesture(tester.getCenter(voice));
            await capture(name, contact: contact);
          } else {
            await tester.tap(voice);
            await capture(name);
            expect(find.text('按住开始录音，松开发送'), findsOneWidget);
          }
          await tester.pumpAndSettle();
          expect(speech.preparations, 0);
          expect(
            tester.getRect(keyed('chat-composer')),
            frames['chat-composer'],
          );
        }
      }
      final hold = await tester.startGesture(
        tester.getCenter(keyed('voice-input')),
      );
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      expect(find.text('按住开始录音，松开发送'), findsNothing);
      final id = speech.starts.single;
      for (final level in [.12, .23, .59, .76, .47, .35, .56, .24, .1]) {
        speech.bus.add(SpeechEvent(id, SpeechEventKind.level, level: level));
      }
      await compare('listening');
      const short = '明天下午三点提醒我开会';
      speech.emit(id, SpeechEventKind.partial, text: short);
      await compare('transcript');
      expect(find.text(short), findsOneWidget);
      for (final zone in ['cancel', 'revise']) {
        final target = keyed('voice-target-$zone');
        await hold.moveTo(tester.getCenter(target));
        await compare(zone);
        expect(find.text(zone == 'cancel' ? '松开取消' : '松开编辑'), findsOneWidget);
      }
      const long =
          '明天下午三点提醒我开会。把今天讨论的三个方案整理好，写明成本、需要的人手和预计完成时间。'
          '会前半小时再检查一遍演示文件，记得带上上周大家给的反馈。';
      speech.emit(id, SpeechEventKind.partial, text: long);
      await compare('long');
      await hold.up();
      await tester.pump();
      speech.emit(id, SpeechEventKind.finalResult, text: long);
      await tester.pumpAndSettle();
      final field = keyed('chat-text-input');
      expect(tester.widget<TextField>(field).controller!.text, long);
      expect(keyed('voice-live-panel'), findsNothing);
      await tester.enterText(field, short);
      await compare('keyboard');
      expect(tester.widget<TextField>(field).controller!.text, short);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      expect(speech.starts, [id]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
