import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/core/todo/todo_detail_sheet.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/features/chat/widgets/chat_thread.dart';
import 'package:towork/features/chat/widgets/chat_todo_edit_sheet.dart';
import 'package:towork/theme/app_theme.dart';

final _created = DateTime(2026, 12, 1, 9);

Future<TodoRepository> _mount(
  WidgetTester tester, {
  bool recurring = false,
  bool steps = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 780);
  addTearDown(tester.view.reset);
  final todos = TodoRepository(
    initial: [
      Todo(
        id: 'card',
        createdAt: _created,
        title: '检查版本计划',
        dueAt: DateTime(2027, 5, 14, 11, 25),
        source: TodoSource.ai,
        seriesId: recurring ? 'repeat' : null,
        repeatRule: recurring ? 'FREQ=DAILY' : null,
        steps: steps ? const [TodoStep(id: 's1', title: '检查附件')] : const [],
      ),
    ],
  );
  final controller = ScrollController();
  final container = ProviderContainer(
    overrides: [todoListProvider.overrideWith((ref) => todos)],
  );
  final chats = container.read(sessionListProvider.notifier);
  final session = chats.createSession();
  chats.appendMessage(
    ChatMessage(
      id: chats.nextMessageId(),
      sessionId: session.id,
      role: ChatRole.assistant,
      type: ChatMessageType.todoCard,
      content: '已添加',
      createdAt: _created,
      todoId: 'card',
    ),
  );
  addTearDown(() {
    AppToast.dismiss();
    controller.dispose();
    container.dispose();
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ChatThread(sessionId: session.id, controller: controller),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.bySemanticsLabel('修改待办').first);
  await tester.pumpAndSettle();
  return todos;
}

Future<void> _askDelete(WidgetTester tester) async {
  final action = find.text('删除这条待办');
  await tester.scrollUntilVisible(
    action,
    220,
    scrollable: find
        .descendant(
          of: find.byType(TodoDetailSheet),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
  await tester.tap(action);
  await tester.pumpAndSettle();
  expect(find.text('删除这条待办？'), findsOneWidget);
}

void main() {
  testWidgets(
    'a recurring card without steps also opens the scope-aware detail editor',
    (tester) async {
      await _mount(tester, recurring: true, steps: false);
      expect(find.byType(TodoDetailSheet), findsOneWidget);
      expect(find.byType(ChatTodoEditSheet), findsNothing);
    },
  );

  testWidgets(
    'deleting through a card keeps the chat and offers a full ten seconds to undo',
    (tester) async {
      final repo = await _mount(tester);
      await _askDelete(tester);
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(repo.byId('card'), isNull);
      expect(find.byType(TodoDetailSheet), findsNothing);
      expect(find.byType(ChatThread), findsOneWidget);
      await tester.pump(const Duration(seconds: 8));
      await tester.tap(find.byKey(const ValueKey('toast-action')));
      await tester.pumpAndSettle();
      expect(repo.byId('card')!.steps.single.title, '检查附件');
      expect(find.text('检查版本计划'), findsOneWidget);
    },
  );

  testWidgets(
    'another edit during deletion keeps the current task and its detail visible',
    (tester) async {
      final repo = await _mount(tester);
      await _askDelete(tester);
      repo.updateTodo(repo.byId('card')!.copyWith(note: '后来补充的内容'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(repo.byId('card')?.note, '后来补充的内容');
      expect(find.byType(TodoDetailSheet), findsOneWidget);
      expect(find.textContaining('记录已变化'), findsOneWidget);
    },
  );
}
