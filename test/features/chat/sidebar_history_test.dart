import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/data/repositories/chat_repository.dart';
import 'package:towork/domain/models/chat.dart';
import 'package:towork/features/chat/view_models/chat_drafts.dart';
import 'package:towork/features/chat/widgets/chat_drawer.dart';
import 'package:towork/main.dart';

class _Session extends ChatSession {
  _Session(int index, DateTime instant, this.reads)
    : super(
        id: 'room-$index',
        title: '历史对话 $index',
        createdAt: instant,
        updatedAt: instant,
        lastMessagePreview: '已回复',
      );

  final Set<String> reads;
  @override
  String get title {
    reads.add(id);
    return super.title;
  }
}

void main() {
  late DateTime now;
  late Set<String> reads;
  final sidebar = find.byType(ChatDrawer);
  final scrollable = find
      .descendant(of: sidebar, matching: find.byType(Scrollable))
      .first;

  Future<ProviderContainer> open(WidgetTester tester, {int count = 4}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    now = DateTime(2026, 12, 30, 23, 59);
    reads = {};
    final sessions = [
      for (var i = 0; i < count; i++)
        _Session(i, now.subtract(Duration(minutes: i)).toUtc(), reads),
    ];
    final repo = ChatRepository(initial: sessions);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionListProvider.overrideWith((ref) => repo),
          workspaceNowProvider.overrideWithValue(() => now),
        ],
        child: const ToWorkApp(),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(ToWorkApp)));
  }

  Future<void> showHistory(WidgetTester tester) async {
    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('历史会话'),
      100,
      scrollable: scrollable,
    );
    await tester.drag(scrollable, const Offset(0, -240));
    await tester.pumpAndSettle();
  }

  testWidgets('隐藏的草稿在侧栏有入口，不显示未发送的内容，发送成功时移除标记', (tester) async {
    final scope = await open(tester);
    final drafts = scope.read(chatDraftsProvider);
    drafts.forSession(null).text = '待整理的想法';
    scope.read(currentSessionIdProvider.notifier).state = 'room-0';
    await tester.pumpAndSettle();
    final pending = drafts.forSession('room-0')..text = '不应出现在侧栏的细节';
    scope.read(currentSessionIdProvider.notifier).state = 'room-1';
    await tester.pumpAndSettle();
    await showHistory(tester);
    expect(find.text('草稿'), findsNWidgets(2));
    expect(find.text('待整理的想法'), findsNothing);
    expect(find.text('不应出现在侧栏的细节'), findsNothing);
    await pending.submit(() async => true);
    await tester.pump();
    expect(find.text('草稿'), findsOneWidget);
    await tester.tap(find.text('新的对话'));
    await tester.pumpAndSettle();
    expect(scope.read(currentSessionIdProvider), isNull);
    expect(find.text('待整理的想法'), findsOneWidget);
    expect(sidebar, findsNothing);
  });

  testWidgets('侧栏跨本地午夜后从今天切换到昨天，无需重开', (tester) async {
    final scope = await open(tester);
    await showHistory(tester);
    Finder group(String label) => find.descendant(
      of: find.byKey(const ValueKey('sidebar-group-room-0')),
      matching: find.text(label),
    );
    expect(group('今天'), findsOneWidget);
    now = now.add(const Duration(minutes: 2));
    scope.read(workspaceClockProvider.notifier).refresh();
    await tester.pump();
    expect(group('昨天'), findsOneWidget);
    expect(group('今天'), findsNothing);
  });

  testWidgets('两千条历史记录只读取当前视口附近的标题，远端条目可以打开', (tester) async {
    final scope = await open(tester, count: 2000);
    reads.clear();
    await showHistory(tester);
    expect(reads.length, lessThan(100));
    expect(scope.read(chatDraftsProvider).existing('room-1500'), isNull);
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(
      position.maxScrollExtent - 499 * 48 + position.viewportDimension / 2,
    );
    await tester.pumpAndSettle();
    expect(reads.length, lessThan(150));
    final row = find.text('历史对话 1501');
    expect(row.hitTestable(), findsOneWidget);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(scope.read(currentSessionIdProvider), 'room-1501');
  });
}
