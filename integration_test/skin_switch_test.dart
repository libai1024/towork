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
import 'package:towork/app/routes.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/core/widgets/felt_face.dart';
import 'package:towork/domain/models/settings.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';

import '../test/support/free/fake_speech.dart';

class _Skins implements AppearanceSkinStore {
  AppearanceSkin selected = AppearanceSkin.standard;

  @override
  Future<AppearanceSkin> load() async => selected;

  @override
  Future<void> save(AppearanceSkin skin) async => selected = skin;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('外观预览、首页和语音层跟随相同的皮肤选择', (tester) async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await ReferenceFelt.prepare();
    final images = <String, String>{};
    binding.reportData = {'screenshots': images};
    final voice = find.byKey(const ValueKey('voice-input'));
    final speech = FakeSpeechInput();
    addTearDown(speech.bus.close);
    for (final mode in ['light', 'dark']) {
      final root = GlobalKey();
      final store = _Skins();
      final scope = ProviderContainer(
        overrides: [
          appPreferencesSnapshotProvider.overrideWith(
            (_) => AppPreferences(theme: mode, language: 'zh'),
          ),
          userProfileProvider.overrideWithValue(
            const UserProfile(nickname: '小林', tier: '免费版'),
          ),
          workspaceNowProvider.overrideWithValue(
            () => DateTime(2026, 12, 29, 9),
          ),
          speechInputProvider.overrideWithValue(speech),
          prefetchOfflineSpeechProvider.overrideWithValue(() {}),
          appearanceSkinStoreProvider.overrideWithValue(store),
        ],
      );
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
      Future<void> capture(String scene) async {
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: scene);
        final box = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(root),
        );
        final frame = await box.toImage(
          pixelRatio: tester.view.devicePixelRatio,
        );
        try {
          final bytes = await frame.toByteData(format: ui.ImageByteFormat.png);
          final name =
              '${Platform.operatingSystem}-$mode-${store.selected.storageKey}-$scene';
          images[name] = base64Encode(bytes!.buffer.asUint8List());
        } finally {
          frame.dispose();
        }
      }

      final router = scope.read(appRouterProvider);
      for (final skin in AppearanceSkin.values) {
        router.go(AppRoutes.appearance);
        await tester.pumpAndSettle();
        final option = find.byKey(ValueKey(skin));
        await tester.ensureVisible(option);
        await tester.pumpAndSettle();
        if (skin == AppearanceSkin.winterPlush) {
          await tester.drag(
            find.byKey(const ValueKey('skin-gallery')),
            const Offset(-88, 0),
          );
        } else {
          await tester.tap(option);
        }
        await tester.pumpAndSettle();
        expect(store.selected, skin);
        expect(scope.read(currentAppearanceSkinProvider), skin);
        await capture('picker');
        router.go(AppRoutes.home);
        await tester.pumpAndSettle();
        expect(voice.hitTestable(), findsOneWidget);
        await capture('home');
        final gesture = await tester.startGesture(tester.getCenter(voice));
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pumpAndSettle();
        final id = speech.starts.last;
        const phrase = '明早九点提醒我带上相机';
        speech.emit(id, SpeechEventKind.partial, text: phrase);
        for (final level in [.12, .35, .47, .29, .76, .56, .23, .67, .91]) {
          speech.bus.add(SpeechEvent(id, SpeechEventKind.level, level: level));
        }
        await tester.pumpAndSettle();
        expect(find.text(phrase), findsOneWidget);
        expect(find.byKey(const ValueKey('voice-level-wave')), findsOneWidget);
        await capture('transcript');
        await gesture.moveTo(
          tester.getCenter(find.byKey(const ValueKey('voice-target-cancel'))),
        );
        await tester.pumpAndSettle();
        expect(find.text('松开取消'), findsOneWidget);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(voice.hitTestable(), findsOneWidget);
        expect(find.text(phrase), findsNothing);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
}
