import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/features/chat/widgets/chat_header.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/main.dart';

void main() {
  final name = find.byKey(const ValueKey('chat-session-name'));
  Future<void> reveal(WidgetTester tester, Finder control) async {
    await Scrollable.ensureVisible(tester.element(control), alignment: .5);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(control.hitTestable(), findsOneWidget);
  }

  for (final language in ['zh', 'en', 'ja']) {
    testWidgets('320dp 小窗会话选项兼容大字号和高键盘，删除前可撤回 $language', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 560);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appPreferencesSnapshotProvider.overrideWith(
              (_) => AppPreferences(language: language, fontScale: 1.15),
            ),
          ],
          child: const ToWorkApp(),
        ),
      );
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ToWorkApp)),
      );
      final session = scope.read(sessionListProvider.notifier).createSession();
      scope.read(currentSessionIdProvider.notifier).state = session.id;
      await tester.pumpAndSettle();
      final copy = tester.element(find.byType(ChatHeader)).strings;
      expect(copy.localeName, startsWith(language));
      expect(tester.takeException(), isNull);
      final options = find.byTooltip(copy.chatOptions);
      await tester.tap(options);
      await tester.pumpAndSettle();
      final controller = tester.widget<TextField>(name).controller!;
      await tester.enterText(name, 'Test 2');
      tester.view.viewInsets = const FakeViewPadding(bottom: 380);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.widget<TextField>(name).controller, same(controller));
      await reveal(tester, name);
      expect(controller.text, 'Test 2');
      final save = find.text(copy.save);
      final delete = find.text(copy.deleteChat);
      await reveal(tester, save);
      await reveal(tester, delete);
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(copy.deleteThisChat), findsOneWidget);
      final yes = find.text(copy.deleteLabel);
      final no = find.text(copy.cancel);
      await reveal(tester, yes);
      await reveal(tester, no);
      await tester.tap(no);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(name).controller!.text, 'Test 2');
      expect(scope.read(currentSessionIdProvider), session.id);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(copy.discardEditsTitle), findsOneWidget);
      final resume = find.text(copy.continueEditing);
      await reveal(tester, resume);
      await tester.tap(resume);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(name).controller!.text, 'Test 2');
      await reveal(tester, save);
      await tester.tap(save);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 450));
      expect(
        scope.read(sessionListProvider.notifier).sessionById(session.id)!.title,
        'Test 2',
      );
      expect(find.byKey(const ValueKey('chat-session-name')), findsNothing);
      await tester.tap(options);
      await tester.pumpAndSettle();
      await tester.enterText(name, 'Unsaved rename');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final discard = find.text(copy.discardEdits);
      await reveal(tester, discard);
      await tester.tap(discard);
      await tester.pumpAndSettle();
      expect(name, findsNothing);
      expect(
        scope.read(sessionListProvider.notifier).sessionById(session.id)!.title,
        'Test 2',
      );
      await tester.tap(options);
      await tester.pumpAndSettle();
      await reveal(tester, delete);
      await tester.tap(delete);
      await tester.pumpAndSettle();
      await reveal(tester, yes);
      await tester.tap(yes);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 450));
      expect(scope.read(currentSessionIdProvider), isNull);
      expect(
        scope.read(sessionListProvider.notifier).sessionById(session.id),
        isNull,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
