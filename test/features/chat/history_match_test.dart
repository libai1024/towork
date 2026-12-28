import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/data/repositories/chat_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/features/chat/chat_page.dart';
import 'package:towork/features/chat/widgets/chat_header.dart';
import 'package:towork/features/chat/widgets/chat_messages.dart';
import 'package:towork/features/chat/widgets/workspace_search.dart';
import 'package:towork/main.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  testWidgets('打开变高长会话首帧只加载末尾，切换或离开再回来仍停在阅读位置', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final sessions = [
      for (final id in ['a', 'b'])
        ChatSession(id: id, title: id, createdAt: now, updatedAt: now),
    ];
    final repo = ChatRepository(
      initial: sessions,
      messages: {
        for (final session in sessions)
          session.id: [
            for (var i = 0; i < 600; i++)
              ChatMessage(
                id: '${session.id}-$i',
                sessionId: session.id,
                role: ChatRole.user,
                type: ChatMessageType.text,
                content: '第$i条${i < 570 ? "" : "\n后半段逐行展开" * (1 + i % 15)}',
                createdAt: now.add(Duration(seconds: i)),
              ),
          ],
      },
    );
    final scope = ProviderContainer(
      overrides: [sessionListProvider.overrideWith((_) => repo)],
    );
    addTearDown(scope.dispose);
    Future<void> render() => tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(theme: AppTheme.light, home: const ChatPage()),
      ),
    );
    final selected = scope.read(currentSessionIdProvider.notifier);
    selected.state = 'a';
    await render();
    const last = ValueKey('a-599');
    expect(find.byKey(last), findsOneWidget);
    expect(find.byKey(const ValueKey('a-0')), findsNothing);
    expect(find.byType(UserBubble).evaluate().length, lessThan(28));
    await tester.pumpAndSettle();
    final list = find.byKey(const ValueKey('chat-message-list'));
    final jump = find.byKey(const ValueKey('chat-jump-latest'));
    await tester.drag(list, const Offset(0, 520));
    await tester.pumpAndSettle();
    expect(jump, findsOneWidget);
    final target = find.byKey(const ValueKey('a-598'));
    final top = tester.getTopLeft(target).dy;
    selected.state = 'b';
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('b-599')), findsOneWidget);
    expect(jump, findsNothing);
    selected.state = 'a';
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(target).dy, closeTo(top, 1));
    expect(jump, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await render();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(target).dy, closeTo(top, 1));
    expect(jump, findsOneWidget);
    await tester.tap(jump);
    await tester.pump();
    expect(find.byKey(last), findsOneWidget);
    await tester.pumpAndSettle();
    expect(jump, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });

  testWidgets('search opens a deep result without building the whole thread', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final session = ChatSession(
      id: 'long',
      title: '工作记录',
      createdAt: now,
      updatedAt: now,
    );
    final history = [
      for (var i = 0; i < 600; i++)
        ChatMessage(
          id: 'm-$i',
          sessionId: session.id,
          role: ChatRole.user,
          type: ChatMessageType.text,
          content: '第$i条记录${'\n有额外的说明' * (i % 3)}',
          createdAt: now.add(Duration(seconds: i)),
        ),
    ];
    final repo = ChatRepository(
      initial: [session],
      messages: {session.id: history},
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sessionListProvider.overrideWith((_) => repo)],
        child: const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    Future<void> open(int i) async {
      unawaited(showWorkspaceSearch(tester.element(find.byType(ChatPage))));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('workspace-search-input')),
        '第$i条记录',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('search-session-long')));
      await tester.pumpAndSettle();
      expect(container.read(currentSessionIdProvider), session.id);
      final target = find.byKey(ValueKey('m-$i'));
      expect(target, findsOneWidget);
      final header = tester.getRect(find.byType(ChatHeader));
      expect(tester.getTopLeft(target).dy, greaterThanOrEqualTo(header.bottom));
      expect(tester.getBottomLeft(target).dy, lessThan(550));
      expect(find.byType(UserBubble).evaluate().length, lessThan(32));
      expect(tester.takeException(), isNull);
    }

    final list = find.byKey(const ValueKey('chat-message-list'));
    final jump = find.byKey(const ValueKey('chat-jump-latest'));
    await open(240);
    expect(jump, findsOneWidget);
    await tester.drag(list, const Offset(0, 340));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('m-238')), findsOneWidget);
    await tester.tap(jump);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('m-599')), findsOneWidget);
    expect(jump, findsNothing);
    await open(42);
    await open(240);
    await open(0);
    await tester.tap(jump);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('m-599')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await open(599);
    expect(jump, findsNothing);
    expect(container.read(chatLocationProvider), isNull);
  });
}
