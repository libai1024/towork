import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/core/todo/todo_detail_sheet.dart';
import 'package:towork/core/widgets/workspace_bottom_bar.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/models/todo.dart';
import 'package:towork/features/todo/todo_list_page.dart';
import 'package:towork/theme/app_theme.dart';

const _end = ValueKey('dock-task-23');
const _category = 'cat_stock_position';
final _day = DateTime(2026, 12, 2, 12);
final _items = [
  for (var i = 0; i < 24; i++)
    Todo(
      id: 'dock-task-$i',
      title: 'Task $i',
      categoryId: _category,
      sortOrder: i,
      createdAt: _day,
    ),
];

Future<void> _mount(WidgetTester tester, {bool category = false}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(430, 950);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        todoListProvider.overrideWith(
          (ref) => TodoRepository(initial: _items, clock: () => _day),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: TodoListPage(categoryId: category ? _category : null),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _vertical() => find
    .byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    )
    .first;

Future<void> _scrollToLast(WidgetTester tester) async {
  final row = find.byKey(_end);
  final list = _vertical();
  if (row.evaluate().isEmpty) {
    await tester.scrollUntilVisible(row, 230, scrollable: list);
  }
  final position = tester.state<ScrollableState>(list).position;
  for (var i = 0; i < 3; i++) {
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
  }
  expect(row, findsOneWidget);
}

void main() {
  for (final category in [false, true]) {
    for (final board in [false, true]) {
      testWidgets(
        'last task stays above its dock (category=$category, board=$board)',
        (tester) async {
          await _mount(tester, category: category);
          if (board) {
            await tester.tap(find.byTooltip('切换到看板'));
            await tester.pumpAndSettle();
            await tester.drag(find.byType(PageView), const Offset(-360, 0));
            await tester.pumpAndSettle();
          }
          for (final scale in [1.0, 4.0]) {
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            await tester.pumpAndSettle();
            await _scrollToLast(tester);
            final dock = tester.getRect(find.byType(WorkspaceBottomBar));
            final task = tester.getRect(find.byKey(_end));
            expect(dock.height, scale == 1 ? closeTo(72, 1) : greaterThan(96));
            expect(
              dock.top - task.bottom,
              greaterThanOrEqualTo(23),
              reason:
                  'End clearance at scale $scale (dock height: ${dock.height})',
            );
            expect(tester.takeException(), isNull);
          }
          expect(find.byKey(_end).hitTestable(), findsOneWidget);
          tester.platformDispatcher.textScaleFactorTestValue = 1;
          await tester.pumpAndSettle();
          await _scrollToLast(tester);
          if (!board) {
            await tester.longPress(find.byKey(_end));
            await tester.pumpAndSettle();
            expect(find.byType(WorkspaceBottomBar), findsNothing);
            expect(find.text('已选 1 项'), findsOneWidget);
            await _scrollToLast(tester);
            expect(find.byKey(_end).hitTestable(), findsOneWidget);
            await tester.tap(find.text('取消'));
            await tester.pumpAndSettle();
            expect(find.byType(WorkspaceBottomBar), findsOneWidget);
            await _scrollToLast(tester);
          }
          await tester.tap(find.byKey(_end));
          await tester.pumpAndSettle();
          expect(find.byType(TodoDetailSheet), findsOneWidget);
        },
      );
    }
  }
}
