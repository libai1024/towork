import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/domain/models/settings.dart';
import 'package:towork/features/chat/widgets/chat_home_welcome.dart';
import 'package:towork/features/chat/widgets/home_work_mark.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  final title = find.byKey(const ValueKey('home-greeting'));
  final mark = find.byType(HomeWorkMark);

  Future<ProviderContainer> show(
    WidgetTester tester, {
    DateTime Function()? now,
    String nickname = '小林',
    bool defaultName = false,
    String locale = 'zh',
    double width = 370,
    double scale = 1,
    bool highContrast = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          workspaceNowProvider.overrideWithValue(
            now ?? () => DateTime(2026, 12, 28, 9),
          ),
          userProfileProvider.overrideWithValue(
            UserProfile(
              nickname: nickname,
              tier: '',
              hasDefaultNickname: defaultName,
            ),
          ),
        ],
        child: MaterialApp(
          locale: Locale(locale),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationDelegates,
          theme: AppTheme.light,
          home: Scaffold(
            body: Center(
              child: MediaQuery(
                data: MediaQueryData(
                  textScaler: TextScaler.linear(scale),
                  highContrast: highContrast,
                ),
                child: SizedBox(
                  width: width,
                  child: const SingleChildScrollView(child: ChatHomeWelcome()),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(title));
  }

  testWidgets('短问候与笔画对齐，并只向读屏提供一次完整的标题', (tester) async {
    await show(tester, nickname: ' 小林 ');
    final words = tester.getRect(title);
    final glyph = tester.getRect(mark);
    expect(words.left - glyph.right, closeTo(12, .1));
    expect(words.center.dy, closeTo(glyph.center.dy, .1));
    expect(tester.widget<Text>(title).data, '早上好，小林');
    expect(find.bySemanticsLabel('早上好，小林'), findsOneWidget);
    expect(find.bySemanticsLabel('ToWork'), findsNothing);
  });

  testWidgets('跨时段与后台恢复刷新称呼，保留已有部件和字号', (tester) async {
    var clock = DateTime(2026, 12, 28, 4, 59, 59);
    final scope = await show(tester, now: () => clock);
    final node = tester.element(title);
    expect(find.text('你好，小林'), findsOneWidget);
    clock = DateTime(2026, 12, 28, 5);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('早上好，小林'), findsOneWidget);
    for (final (hour, greeting) in [
      (11, '早上好'),
      (12, '下午好'),
      (17, '下午好'),
      (18, '晚上好'),
      (23, '晚上好'),
      (0, '你好'),
    ]) {
      clock = DateTime(2026, 12, 28, hour);
      scope.read(workspaceClockProvider.notifier).refresh();
      await tester.pump();
      expect(find.text('$greeting，小林'), findsOneWidget);
    }
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    clock = DateTime(2026, 12, 29, 15);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('下午好，小林'), findsOneWidget);
    expect(tester.element(title), same(node));
  });

  for (final (language, nickname, expected) in [
    ('zh', '小林，早🌅', '早上好\n小林，早🌅'),
    ('en', 'Alex, PhD', 'Good morning\nAlex, PhD'),
    ('ja', '花、海', '花、海さん\nおはようございます'),
  ]) {
    testWidgets('称呼自身带标点时保留姓名和完整字符 $language', (tester) async {
      await show(
        tester,
        nickname: nickname,
        locale: language,
        width: 170,
        scale: 1.5,
      );
      final greeting = tester.widget<Text>(title);
      expect(greeting.data, expected);
      expect(greeting.semanticsLabel, contains(nickname));
      expect(greeting.semanticsLabel, isNot(contains('\n')));
    });
  }

  for (final (language, prompt, greeting) in [
    ('zh', '想先做哪件事？', '早上好，阿遥的创意工作室'),
    ('en', 'Where should we start?', 'Good morning, 阿遥的创意工作室'),
    ('ja', '何から始めましょうか？', '阿遥的创意工作室さん、おはようございます'),
  ]) {
    testWidgets('空白昵称使用简短问题，$language 宽度不足时另起一行并保留完整称呼', (tester) async {
      final anonymous = await show(tester, locale: language, nickname: '  ');
      expect(find.text(prompt), findsOneWidget);
      expect(anonymous.exists(workspaceClockProvider), isFalse);
      await show(
        tester,
        locale: language,
        nickname: '阿遥的创意工作室',
        width: 240,
        scale: 2.2,
        highContrast: true,
      );
      final words = tester.getRect(title);
      final glyph = tester.getRect(mark);
      expect(words.width, lessThanOrEqualTo(240));
      expect(glyph.bottom, lessThan(words.top));
      expect(glyph.center.dx, closeTo(words.center.dx, 1));
      final text = tester.widget<Text>(title);
      expect(text.semanticsLabel, greeting);
      expect(text.data, contains('阿遥的创意工作室'));
      expect(text.data!.split('\n'), hasLength(2));
      expect(tester.widget<Text>(title).maxLines, isNull);
      expect(tester.takeException(), isNull);
    });
  }
}
