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
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/domain/models/settings.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/features/chat/widgets/home_work_mark.dart';
import 'package:towork/main.dart';

import '../test/support/free/fake_speech.dart';

/// Check the native font fallback, full safe area and real composer without
/// reading a profile or opening the microphone on the device.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('home signature, day parts and local scripts on device', (
    tester,
  ) async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    final speech = FakeSpeechInput();
    addTearDown(speech.bus.close);
    final images = <String, String>{};
    binding.reportData = {'screenshots': images};
    final title = find.byKey(const ValueKey('home-greeting'));
    final composer = find.byKey(const ValueKey('chat-composer'));
    final mark = find.byType(HomeWorkMark);
    Future<void> scene(
      String scene,
      String expected, {
      String? name = '小林',
      String locale = 'zh',
      int hour = 9,
      bool dark = false,
      bool white = true,
      bool plush = false,
      double scale = 1,
    }) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ProviderScope(
            overrides: [
              appPreferencesSnapshotProvider.overrideWith(
                (_) => AppPreferences(
                  theme: dark ? 'dark' : 'light',
                  language: locale,
                  fontScale: scale,
                ),
              ),
              userProfileProvider.overrideWithValue(
                UserProfile(
                  nickname: name ?? '本地用户',
                  tier: '免费版',
                  hasDefaultNickname: name == null,
                ),
              ),
              workspaceNowProvider.overrideWithValue(
                () => DateTime(2026, 12, 28, hour),
              ),
              currentAppearanceSkinProvider.overrideWithValue(
                plush ? AppearanceSkin.winterPlush : AppearanceSkin.standard,
              ),
              whiteLightEnabledProvider.overrideWithValue(white),
              speechInputProvider.overrideWithValue(speech),
              prefetchOfflineSpeechProvider.overrideWithValue(() {}),
            ],
            child: const ToWorkApp(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: scene);
      final welcome = tester.widget<Text>(title);
      expect(welcome.semanticsLabel, expected);
      if (scene == 'large') {
        expect(welcome.data, anyOf(expected, '下午好\n阿遥的创意工作室'));
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: title, matching: find.byType(RichText)),
        );
        final name = welcome.data!.indexOf('阿遥');
        final last = welcome.data!.length;
        if (paragraph.constraints.maxWidth >=
            MediaQuery.textScalerOf(tester.element(title)).scale(26) *
                (last - name)) {
          expect(
            paragraph
                .getBoxesForSelection(
                  TextSelection(baseOffset: name, extentOffset: last),
                )
                .map((box) => box.top)
                .toSet(),
            hasLength(1),
          );
        }
      }
      final glyph = tester.getRect(mark);
      final words = tester.getRect(title);
      expect(glyph.overlaps(words), isFalse);
      expect(words.bottom, lessThan(tester.getTopLeft(composer).dy));
      expect(find.byKey(const ValueKey('voice-input')), findsOneWidget);
      if (scene == 'white' &&
          words.width + glyph.width + 12 <=
              tester.view.physicalSize.width / tester.view.devicePixelRatio -
                  40) {
        expect((glyph.center.dy - words.center.dy).abs(), lessThan(1));
        expect(glyph.right, lessThan(words.left));
      }
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = boundary.toImageSync(
        pixelRatio: tester.view.devicePixelRatio,
      );
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        images['${Platform.operatingSystem}-$scene'] = base64Encode(
          bytes!.buffer.asUint8List(),
        );
      } finally {
        image.dispose();
      }
    }

    await scene('white', '早上好，小林');
    await scene('paper', '早上好，小林', white: false);
    await scene('default', '想先做哪件事？', name: null);
    await scene('dark', '晚上好，小林', hour: 19, dark: true);
    await scene('plush', '下午好，小林', hour: 15, plush: true);
    await scene('english', 'Good morning, Alex', name: 'Alex', locale: 'en');
    await scene('japanese', '美咲さん、おはようございます', name: '美咲', locale: 'ja');
    await scene(
      'large',
      '下午好，阿遥的创意工作室',
      name: '阿遥的创意工作室',
      hour: 14,
      scale: 1.15,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
