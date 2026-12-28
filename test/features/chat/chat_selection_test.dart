import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/data/repositories/chat_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/features/chat/widgets/chat_thread.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  late ScrollController scroll;
  String? copied;
  final now = DateTime(2026, 9, 12);
  setUp(() {
    scroll = ScrollController();
    copied = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
  });
  tearDown(() {
    scroll.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> render(WidgetTester tester, String answer) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 780);
    addTearDown(tester.view.reset);
    final session = ChatSession(
      id: 'chat',
      title: '测试',
      createdAt: now,
      updatedAt: now,
    );
    ChatMessage message(ChatRole role, String content) => ChatMessage(
      id: role.name,
      sessionId: 'chat',
      role: role,
      type: ChatMessageType.text,
      content: content,
      createdAt: now,
    );
    final repo = ChatRepository(
      initial: [session],
      messages: {
        'chat': [
          message(ChatRole.user, '用户正文'),
          message(ChatRole.assistant, answer),
        ],
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sessionListProvider.overrideWith((_) => repo)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ChatThread(sessionId: 'chat', controller: scroll),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> copy(WidgetTester tester) async {
    Actions.invoke(
      tester.element(find.byKey(const ValueKey('chat-message-list'))),
      CopySelectionTextIntent.copy,
    );
    await tester.pump();
  }

  testWidgets('用户与助手正文可以一起选取，不带代码语言、日期和操作提示', (tester) async {
    await render(tester, '第一段\n\n```fixturelang\nanswer_code\n```\n\n第二段');
    expect(find.text('fixturelang'), findsOneWidget);
    final region = tester.state<SelectableRegionState>(
      find.byType(SelectableRegion),
    );
    region.selectAll(SelectionChangedCause.keyboard);
    await tester.pump();
    await copy(tester);
    expect(copied, isNotNull);
    expect(copied!.replaceAll(RegExp(r'\s'), ''), '用户正文第一段answer_code第二段');
  });

  testWidgets('长回复拖选到视口边缘时可以自动滚动和复制', (tester) async {
    await render(tester, List.generate(80, (i) => '第$i段可供选取的内容').join('\n\n'));
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    final first = find.text('第0段可供选取的内容', findRichText: true);
    final start = tester.getTopLeft(first) + const Offset(2, 10);
    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(45, 0));
    await tester.pump();
    await gesture.moveTo(const Offset(245, 790));
    for (var i = 0; i < 130; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
    expect(scroll.offset, greaterThan(300));
    await copy(tester);
    expect(copied, contains('第0段'));
    expect(copied, contains('第20段'));
    expect(tester.takeException(), isNull);
  });
}
