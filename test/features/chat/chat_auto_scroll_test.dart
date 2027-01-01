import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/features/chat/widgets/chat_auto_scroll.dart';
import 'package:towork/features/chat/widgets/chat_composer_layout.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  testWidgets('底部上推与回弹不闪跳转按钮，持续生成时滑回末尾立即跟随', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    late StateSetter update;
    var tail = 80.0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light.copyWith(platform: TargetPlatform.iOS),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) {
              update = setState;
              return ChatAutoScroll(
                controller: controller,
                sessionId: 'bounce',
                latestUserId: 'one',
                child: ListView(
                  controller: controller,
                  physics: const BouncingScrollPhysics(),
                  children: [
                    const SizedBox(height: 2000),
                    SizedBox(height: tail),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final list = find.byType(ListView);
    final button = find.byKey(const ValueKey('chat-jump-latest'));
    final drag = await tester.startGesture(tester.getCenter(list));
    await drag.moveBy(const Offset(0, -64));
    await drag.moveBy(const Offset(0, -64));
    await tester.pump();
    expect(controller.position.outOfRange, isTrue);
    expect(button, findsNothing);
    await drag.up();
    for (var i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(button, findsNothing);
    }
    await tester.pumpAndSettle();
    await tester.drag(list, const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(button, findsOneWidget);
    await tester.fling(list, const Offset(0, -250), 1800);
    for (var i = 0; i < 45; i++) {
      update(() => tail += 4);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(controller.position.extentAfter, lessThan(1));
    expect(button, findsNothing);
  });

  testWidgets(
    'follows streamed layout, pauses for reading and resumes on send',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      late StateSetter update;
      var count = 30;
      var user = 'user-1';
      var session = 'session-1';
      var height = 300.0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return SizedBox(
                  height: height,
                  child: ChatAutoScroll(
                    controller: controller,
                    sessionId: session,
                    latestUserId: user,
                    child: ListView.builder(
                      controller: controller,
                      itemCount: count,
                      itemBuilder: (_, i) =>
                          SizedBox(height: 48, child: Text('内容 $i')),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.position.extentAfter, lessThan(1));
      update(() => count += 15);
      await tester.pumpAndSettle();
      expect(controller.position.extentAfter, lessThan(1));
      // Reading just one line above the latest reply is still intentional.
      await tester.drag(find.byType(ListView), const Offset(0, 42));
      await tester.pumpAndSettle();
      final oneLineUp = controller.offset;
      expect(controller.position.extentAfter, inExclusiveRange(1, 80));
      update(() => count++);
      await tester.pumpAndSettle();
      expect(controller.offset, closeTo(oneLineUp, 1));
      await tester.drag(find.byType(ListView), const Offset(0, -140));
      await tester.pumpAndSettle();
      expect(controller.position.extentAfter, lessThan(1));
      expect(find.byKey(const ValueKey('chat-jump-latest')), findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, 230));
      await tester.pumpAndSettle();
      final held = controller.offset;
      expect(find.byKey(const ValueKey('chat-jump-latest')), findsOneWidget);
      update(() => count += 20);
      await tester.pumpAndSettle();
      expect(controller.offset, closeTo(held, 1));
      await tester.tap(find.byKey(const ValueKey('chat-jump-latest')));
      await tester.pumpAndSettle();
      expect(controller.position.extentAfter, lessThan(1));
      expect(find.byKey(const ValueKey('chat-jump-latest')), findsNothing);
      update(() => height = 180);
      await tester.pumpAndSettle();
      expect(controller.position.extentAfter, lessThan(1));
      await tester.drag(find.byType(ListView), const Offset(0, 150));
      await tester.pumpAndSettle();
      update(() => user = 'user-2');
      await tester.pumpAndSettle();
      expect(controller.position.extentAfter, lessThan(1));
      update(() {
        session = 'session-2';
        count = 100;
      });
      await tester.pumpAndSettle();
      expect(controller.position.extentAfter, lessThan(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('resume control stays above a measured overlay composer', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ChatComposerLayout(
            messages: (bottomPadding) => ChatAutoScroll(
              controller: controller,
              sessionId: 'session',
              latestUserId: 'user',
              bottomInset: bottomPadding,
              child: ListView.builder(
                controller: controller,
                itemCount: 60,
                padding: EdgeInsets.only(bottom: bottomPadding),
                itemBuilder: (_, i) =>
                    SizedBox(height: 48, child: Text('内容 $i')),
              ),
            ),
            composer: Container(
              key: const ValueKey('overlay-composer'),
              height: 190,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 200));
    await tester.pumpAndSettle();
    final button = find.byKey(const ValueKey('chat-jump-latest'));
    expect(
      tester.getBottomRight(button).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const ValueKey('overlay-composer'))).dy,
      ),
    );
    await tester.tap(button, warnIfMissed: true);
    await tester.pumpAndSettle();
    expect(controller.position.extentAfter, lessThan(1));
    expect(button, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
