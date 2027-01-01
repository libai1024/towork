import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/core/todo/daily_overview_panel.dart';
import 'package:towork/core/todo/todo_detail_sheet.dart';
import 'package:towork/core/widgets/app_pressable.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/features/chat/widgets/chat_header.dart';
import 'package:towork/main.dart';

void main() {
  final now = DateTime(2026, 12, 28, 9);
  final input = find.byKey(const ValueKey('chat-text-input'));
  final overview = find.byType(DailyOverviewPanel);
  final reveal = find.byKey(const ValueKey('mobile-reveal-surface'));
  Finder header(String title) => find.descendant(
    of: find.byType(ChatHeader),
    matching: find.byTooltip(title),
  );
  TextField field(WidgetTester tester) => tester.widget<TextField>(input);
  late ProviderContainer container;
  late TodoRepository todos;
  late ChatMessage source;

  Future<void> mount(
    WidgetTester tester, {
    Size size = const Size(390, 844),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    todos = TodoRepository(initial: [], clock: () => now);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialInputModeProvider.overrideWithValue(ChatInputMode.keyboard),
          workspaceNowProvider.overrideWithValue(() => now),
          todoListProvider.overrideWith((ref) => todos),
        ],
        child: const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();
    container = ProviderScope.containerOf(
      tester.element(find.byType(ToWorkApp)),
    );
    final chats = container.read(sessionListProvider.notifier);
    final session = chats.createSession();
    source = ChatMessage(
      id: chats.nextMessageId(),
      sessionId: session.id,
      role: ChatRole.user,
      type: ChatMessageType.text,
      content: '确认下一版的交付日期',
      createdAt: now,
    );
    chats.appendMessage(source);
    container.read(currentSessionIdProvider.notifier).state = session.id;
    await tester.pumpAndSettle();
  }

  Future<void> typeDraft(WidgetTester tester) async {
    await tester.enterText(input, '未发送的草稿');
    await tester.pumpAndSettle();
    expect(field(tester).focusNode!.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  }

  for (final target in ['close', 'same', 'another']) {
    testWidgets('搜索返回不恢复键盘，保留原会话草稿 $target', (tester) async {
      await mount(tester);
      final chats = container.read(sessionListProvider.notifier);
      final other = chats.createSession();
      chats.appendMessage(
        ChatMessage(
          id: chats.nextMessageId(),
          sessionId: other.id,
          role: ChatRole.user,
          type: ChatMessageType.text,
          content: '另一个目标会话',
          createdAt: now,
        ),
      );
      await typeDraft(tester);
      await tester.tap(header('搜索会话和待办'));
      await tester.pumpAndSettle();
      if (target == 'close') {
        await tester.tap(find.byKey(const ValueKey('workspace-search-close')));
      } else {
        await tester.enterText(
          find.byKey(const ValueKey('workspace-search-input')),
          target == 'same' ? '交付日期' : '另一个目标',
        );
        await tester.pumpAndSettle();
        final id = target == 'same' ? source.sessionId : other.id;
        await tester.tap(find.byKey(ValueKey('search-session-$id')));
      }
      await tester.pumpAndSettle();
      expect(field(tester).focusNode!.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      if (target == 'another') {
        expect(container.read(currentSessionIdProvider), other.id);
        expect(field(tester).controller!.text, isEmpty);
        container.read(currentSessionIdProvider.notifier).state =
            source.sessionId;
        await tester.pumpAndSettle();
      }
      expect(field(tester).controller!.text, '未发送的草稿');
      expect(find.text(source.content), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('新会话不带走上一段草稿和输入焦点', (tester) async {
    await mount(tester);
    await typeDraft(tester);
    await tester.tap(header('新建会话'));
    await tester.pumpAndSettle();
    expect(container.read(currentSessionIdProvider), isNull);
    expect(field(tester).controller!.text, isEmpty);
    expect(field(tester).focusNode!.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    container.read(currentSessionIdProvider.notifier).state = source.sessionId;
    await tester.pumpAndSettle();
    expect(field(tester).controller!.text, '未发送的草稿');
  });

  for (final size in [const Size(390, 844), const Size(1024, 768)]) {
    testWidgets('今日总览跳回同一会话时收起遮挡，显示来源消息 $size', (tester) async {
      await mount(tester, size: size);
      final task = todos.addTodo(
        title: '核对发布日期',
        source: TodoSource.ai,
        sourceMessageId: source.id,
        dueAt: now.add(const Duration(hours: 1)),
      );
      await tester.pumpAndSettle();
      await tester.tap(header('打开今日总览'));
      await tester.pumpAndSettle();
      final row = find.byKey(ValueKey('overview-task-${task.id}'));
      await tester.ensureVisible(row);
      await tester.tap(find.text(task.title).hitTestable().first);
      await tester.pumpAndSettle();
      final origin = find.byWidgetPredicate(
        (w) =>
            w is AppPressable &&
            (w.semanticLabel?.startsWith('由对话生成，原文：') ?? false),
      );
      await tester.scrollUntilVisible(
        origin,
        180,
        scrollable: find
            .descendant(
              of: find.byType(TodoDetailSheet),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(origin);
      await tester.pumpAndSettle();
      expect(find.byType(TodoDetailSheet), findsNothing);
      expect(container.read(currentSessionIdProvider), source.sessionId);
      if (size.width < 900) {
        expect(tester.getRect(reveal).left, 0);
      } else {
        expect(overview, findsNothing);
      }
      expect(find.text(source.content).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('窄桌面总览打开时隔离被覆盖页面，Esc 关闭并保留草稿', (tester) async {
    await mount(tester, size: const Size(1024, 768));
    await typeDraft(tester);
    await tester.tap(header('打开今日总览'));
    await tester.pumpAndSettle();
    expect(overview, findsOneWidget);
    expect(field(tester).focusNode!.hasFocus, isFalse);
    expect(field(tester).focusNode!.canRequestFocus, isFalse);
    expect(find.bySemanticsLabel('未发送的草稿'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(overview, findsNothing);
    expect(field(tester).focusNode!.canRequestFocus, isTrue);
    expect(field(tester).controller!.text, '未发送的草稿');
    expect(tester.testTextInput.isVisible, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄桌面系统返回先收起总览，改变窗口模式不留下旧返回记录', (tester) async {
    await mount(tester, size: const Size(1024, 768));
    final route = ModalRoute.of(tester.element(input))!;
    for (final closing in ['back', 'barrier', 'portrait']) {
      await tester.tap(header('打开今日总览'));
      await tester.pumpAndSettle();
      expect(route.willHandlePopInternally, isTrue);
      if (closing == 'back') {
        expect(await tester.binding.handlePopRoute(), isTrue);
      } else if (closing == 'barrier') {
        await tester.tapAt(tester.getTopLeft(input) + const Offset(8, 4));
      } else {
        tester.view.physicalSize = const Size(768, 1024);
        await tester.pumpAndSettle();
        expect(route.willHandlePopInternally, isFalse);
        tester.view.physicalSize = const Size(1024, 768);
      }
      await tester.pumpAndSettle();
      expect(overview, findsNothing, reason: closing);
      expect(
        ModalRoute.of(tester.element(input))!.willHandlePopInternally,
        isFalse,
      );
      expect(container.read(currentSessionIdProvider), source.sessionId);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('宽桌面并排的今日总览保留会话编辑能力', (tester) async {
    await mount(tester, size: const Size(1440, 960));
    await typeDraft(tester);
    await tester.tap(header('打开今日总览'));
    await tester.pumpAndSettle();
    expect(overview, findsOneWidget);
    expect(input.hitTestable(), findsOneWidget);
    expect(field(tester).focusNode!.canRequestFocus, isTrue);
    await tester.enterText(input, '对照总览继续编辑');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(overview, findsNothing);
    expect(field(tester).controller!.text, '对照总览继续编辑');
    expect(tester.takeException(), isNull);
  });
}
