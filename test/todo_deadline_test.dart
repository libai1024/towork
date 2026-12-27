import 'package:flutter/cupertino.dart' show CupertinoDatePicker;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/todo/daily_overview.dart';
import 'package:towork/app/todo/todo_view_model.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/core/todo/todo_due_editor.dart';
import 'package:towork/core/todo/todo_utils.dart';
import 'package:towork/core/widgets/app_sheet.dart';
import 'package:towork/domain/models/todo.dart';
import 'package:towork/features/chat/widgets/chat_todo_edit_sheet.dart';
import 'package:towork/theme/app_theme.dart';

final _now = DateTime(2026, 9, 23, 9);
Todo _task(DateTime? due, {String id = 'deadline'}) => Todo(
  id: id,
  title: '核对一周计划',
  createdAt: _now,
  dueAt: due,
  remindRules: const [RemindRule(id: 'due', offsetMinutes: 0)],
);

Future<void> _mount(WidgetTester tester, Widget child, {DateTime? now}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [workspaceNowProvider.overrideWithValue(() => now ?? _now)],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('midnight is an exact time even on a different local day from UTC', () {
    final midnight = DateTime(2026, 9, 23);
    expect(dueSmartLabel(midnight, _now), '今天 00:00');
    expect(dueSmartLabel(midnight.toUtc(), _now), '今天 00:00');
    expect(dueBadgeLabel(_task(midnight), _now), contains('00:00'));
    expect(dueSmartLabel(DateTime(2027, 2, 6, 9, 30), _now), contains('09:30'));
  });

  test('relative labels, filters and groups use civil days across DST', () {
    for (final sunday in [DateTime(2026, 3, 8), DateTime(2026, 11, 1)]) {
      final monday = DateTime(sunday.year, sunday.month, sunday.day + 1, 9);
      final tomorrow = _task(monday.toUtc());
      expect(dueSmartLabel(monday, sunday), '明天 09:00');
      expect(dueSmartLabel(sunday, monday), '昨天 00:00');
      expect(relativeTimeLabel(sunday, monday), '昨天 00:00');
      expect(weekStart(monday), dayOnly(monday));
      expect(weekEnd(sunday), sunday);
      expect(filterTodos([tomorrow], TodoQuickFilter.today, monday), [
        tomorrow,
      ]);
      expect(filterTodos([tomorrow], TodoQuickFilter.week, sunday), isEmpty);
      expect(
        groupTodos(
          [tomorrow],
          TodoGroupBy.due,
          [],
          sunday,
          TodoQuickFilter.all,
        ).single.key,
        'tomorrow',
      );
    }
  });

  testWidgets('return to 18:00 leaves morning task pending and alerts intact', (
    tester,
  ) async {
    final task = _task(DateTime(2026, 9, 23, 16, 30));
    DateTime? value;
    await _mount(
      tester,
      TodoDueEditor(todo: task, onChanged: (next) => value = next),
    );
    await tester.tap(find.text('恢复 18:00'));
    await tester.pumpAndSettle();
    expect(value, DateTime(2026, 9, 23, 18));
    final updated = task.copyWith(dueAt: value);
    final view = DailyOverview.from(todos: [updated], day: _now, now: _now);
    expect(view.overdue, isEmpty);
    expect(view.pending.single.remindRules.single.offsetMinutes, 0);
    expect(updated.isOverdue(DateTime(2026, 9, 23, 18, 1)), isTrue);
    expect(find.textContaining('固定时间提醒'), findsOneWidget);
  });

  testWidgets(
    'a precise midnight can be moved and edited directly without clearing it',
    (tester) async {
      final task = _task(DateTime(2026, 9, 23));
      final changes = <DateTime?>[];
      await _mount(tester, TodoDueEditor(todo: task, onChanged: changes.add));
      await tester.tap(find.text('明天'));
      expect(changes.single, DateTime(2026, 9, 24));
      await tester.tap(find.text('00:00'));
      await tester.pumpAndSettle();
      final picker = tester.widget<CupertinoDatePicker>(
        find.byType(CupertinoDatePicker),
      );
      expect(picker.initialDateTime, task.dueAt);
      picker.onDateTimeChanged(DateTime(2026, 9, 23, 14, 25));
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(changes, [DateTime(2026, 9, 24), DateTime(2026, 9, 23, 14, 25)]);
    },
  );

  testWidgets(
    'chat shortcut one week later uses 18:00 through a clock change',
    (tester) async {
      Todo? saved;
      await _mount(tester, const Text('会话'), now: DateTime(2026, 10, 29, 11));
      AppSheet.show<void>(
        tester.element(find.text('会话')),
        guarded: true,
        child: ChatTodoEditSheet(
          todo: _task(null),
          categories: const [],
          onSave: (todo) async {
            saved = todo;
            return TodoMutation(count: 0);
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('11月5日'));
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(saved!.dueAt, DateTime(2026, 11, 5, 18));
    },
  );

  testWidgets(
    'a new date defaults to 18:00 and cancelling the wheel does not write a change',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final changes = <DateTime?>[];
      await _mount(
        tester,
        TodoDueEditor(todo: _task(null), onChanged: changes.add),
      );
      await tester.tap(find.text('今天'));
      expect(changes.single, DateTime(2026, 9, 23, 18));
      await tester.ensureVisible(find.text('添加时间'));
      await tester.tap(find.text('添加时间'));
      await tester.pumpAndSettle();
      final picker = tester.widget<CupertinoDatePicker>(
        find.byType(CupertinoDatePicker),
      );
      expect(picker.initialDateTime, changes.single);
      picker.onDateTimeChanged(DateTime(2026, 9, 23, 11));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(changes, [DateTime(2026, 9, 23, 18)]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a time wheel cannot overwrite a newer deadline', (tester) async {
    final value = ValueNotifier<Todo>(_task(DateTime(2026, 9, 23, 9, 30)));
    addTearDown(value.dispose);
    final changes = <DateTime?>[];
    await _mount(
      tester,
      ValueListenableBuilder(
        valueListenable: value,
        builder: (context, todo, _) =>
            TodoDueEditor(todo: todo, onChanged: changes.add),
      ),
    );
    await tester.tap(find.text('09:30'));
    await tester.pumpAndSettle();
    final picker = tester.widget<CupertinoDatePicker>(
      find.byType(CupertinoDatePicker),
    );
    picker.onDateTimeChanged(DateTime(2026, 9, 23, 15));
    value.value = _task(DateTime(2026, 9, 24, 10));
    await tester.pump();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    expect(find.text('10:00'), findsOneWidget);
    expect(find.textContaining('待办已变化'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
