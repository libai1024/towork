import 'dart:convert';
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
import 'package:towork/app/attachment_provider.dart';
import 'package:towork/main.dart';

import '../test/support/free/fake_speech.dart';

/// Phone layout using production components and synthetic preferences.
/// No account, workspace files or real microphone are needed.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('one phone row from voice to text, draft and model selection', (
    tester,
  ) async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    final speech = FakeSpeechInput();
    addTearDown(speech.bus.close);
    final images = <String, String>{};
    binding.reportData = {'screenshots': images};
    Finder byKey(String key) => find.byKey(ValueKey(key));
    final bar = byKey('chat-composer');
    final add = byKey('add-attachment');
    final field = byKey('chat-text-input');
    for (final style in ['white', 'classic', 'winter', 'dark']) {
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ProviderScope(
            overrides: [
              appPreferencesSnapshotProvider.overrideWith(
                (_) => AppPreferences(
                  language: 'zh',
                  theme: style == 'dark' ? 'dark' : 'light',
                  inputMode: 'keyboard',
                ),
              ),
              currentAppearanceSkinProvider.overrideWithValue(
                style == 'winter'
                    ? AppearanceSkin.winterPlush
                    : AppearanceSkin.standard,
              ),
              whiteLightEnabledProvider.overrideWithValue(style == 'white'),
              userProfileProvider.overrideWithValue(
                const UserProfile(nickname: 'Nova', tier: '免费版'),
              ),
              workspaceNowProvider.overrideWithValue(
                () => DateTime(2026, 12, 28, 9),
              ),
              speechInputProvider.overrideWithValue(speech),
              prefetchOfflineSpeechProvider.overrideWithValue(() {}),
              chatAttachmentsEnabledProvider.overrideWithValue(true),
            ],
            child: const ToWorkApp(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> capture(String step) async {
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: step);
        final name = '$style-$step';
        final layer =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final frame = await layer.toImage(
          pixelRatio: tester.view.devicePixelRatio,
        );
        try {
          final bytes = await frame.toByteData(format: ui.ImageByteFormat.png);
          images[name] = base64Encode(bytes!.buffer.asUint8List());
        } finally {
          frame.dispose();
        }
      }

      void row(Finder entry, Finder trailing) {
        final bounds = tester.getRect(bar);
        expect(bounds.height, closeTo(56, 1));
        for (final item in [add, entry, trailing]) {
          expect(item.hitTestable(), findsOneWidget);
          expect(tester.getCenter(item).dy, closeTo(bounds.center.dy, .5));
          expect(tester.getSize(item).height, greaterThanOrEqualTo(48));
        }
        expect(
          tester.getRect(add).right,
          lessThanOrEqualTo(tester.getRect(entry).left),
        );
        expect(
          tester.getRect(trailing).left,
          greaterThanOrEqualTo(tester.getRect(entry).right),
        );
      }

      // The unfocused empty editor routes the first tap or hold through the
      // speech surface. Its tap must still focus the actual text field.
      row(byKey('voice-input'), byKey('switch-to-voice'));
      expect(find.text('尽管问…'), findsOneWidget);
      await capture('text');
      await tester.tapAt(tester.getCenter(field));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      row(field, byKey('switch-to-voice'));
      await capture('focused');
      await tester.tap(byKey('switch-to-voice'));
      await tester.pumpAndSettle();
      row(byKey('voice-input'), byKey('switch-to-keyboard'));
      await capture('voice');
      await tester.tap(byKey('switch-to-keyboard'));
      await tester.pumpAndSettle();
      await tester.enterText(field, '明天上午十点，提醒我发会议纪要');
      tester.widget<TextField>(field).focusNode!.unfocus();
      await tester.pump(const Duration(milliseconds: 380));
      await tester.pumpAndSettle();
      final controller = tester.widget<TextField>(field).controller!;
      expect(controller.text, '明天上午十点，提醒我发会议纪要', reason: style);
      final original = controller.value;
      expect(find.byTooltip('发送消息').hitTestable(), findsOneWidget);
      await capture('draft');
      if (style == 'white' || style == 'winter') {
        await tester.tap(add);
        await capture('menu');
        await tester.tap(byKey('composer-model-menu'));
        await capture('models');
        expect(byKey('model-picker'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(controller.value, original);
      }
      const longText = '帮我整理这周的安排\n周三和设计组讨论新方案\n周五前确认下一版的计划';
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.enterText(field, longText);
      await tester.pumpAndSettle();
      debugPrint(
        'COMPOSER $style focused length=${controller.text.length} height=${tester.getSize(bar).height}',
      );
      expect(controller.text, longText, reason: '$style focused');
      tester.widget<TextField>(field).focusNode!.unfocus();
      await tester.pump(const Duration(milliseconds: 380));
      await tester.pumpAndSettle();
      debugPrint(
        'COMPOSER $style collapsed length=${controller.text.length} height=${tester.getSize(bar).height}',
      );
      expect(controller.text, longText, reason: '$style collapsed');
      expect(tester.getSize(bar).height, greaterThan(80), reason: style);
      expect(find.byTooltip('发送消息').hitTestable(), findsOneWidget);
      await capture('more');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });
}
