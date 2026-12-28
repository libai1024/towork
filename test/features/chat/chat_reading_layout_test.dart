import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/features/chat/widgets/chat_messages.dart';
import 'package:towork/main.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  for (final (language, prompt) in [
    ('zh', '想先做哪件事？'),
    ('en', 'Where should we start?'),
    ('ja', '何から始めましょうか？'),
  ]) {
    testWidgets('默认称呼不进入首页问候，用户设置的同名昵称照常显示 $language', (tester) async {
      Future<String?> greeting(bool placeholder) async {
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              appPreferencesSnapshotProvider.overrideWith(
                (_) => AppPreferences(language: language),
              ),
              userProfileProvider.overrideWithValue(
                UserProfile(
                  nickname: '本地用户',
                  tier: '',
                  hasDefaultNickname: placeholder,
                ),
              ),
            ],
            child: const ToWorkApp(),
          ),
        );
        await tester.pumpAndSettle();
        return tester
            .widget<Text>(find.byKey(const ValueKey('home-greeting')))
            .semanticsLabel;
      }

      expect(await greeting(true), prompt);
      expect(await greeting(false), contains('本地用户'));
    });
  }

  for (final size in [const Size(320, 640), const Size(1280, 900)]) {
    testWidgets('首页衬线问候在 $size 与双倍字号下可用', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(const ProviderScope(child: ToWorkApp()));
      await tester.pumpAndSettle();
      final greeting = tester.widget<Text>(
        find.byKey(const ValueKey('home-greeting')),
      );
      expect(greeting.style!.fontFamily, 'serif');
      expect(greeting.style!.fontSize, size.width < 500 ? 26 : 30);
      expect(find.byKey(const ValueKey('voice-input')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('用户消息宽度跟随阅读栏并使用统一正文行高', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: UserBubble(
                message: ChatMessage(
                  id: 'm',
                  sessionId: 's',
                  role: ChatRole.user,
                  type: ChatMessageType.text,
                  content: '这是一段用来检查阅读栏中消息宽度和行高的长消息。' * 3,
                  createdAt: DateTime(2026, 11, 15),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final text = find.textContaining('这是一段');
    expect(tester.getSize(text).width, lessThanOrEqualTo(300 * .78 - 28));
    expect(tester.widget<Text>(text).style!.height, 23 / 15);
    expect(tester.takeException(), isNull);
  });
}
