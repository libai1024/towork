import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/features/visualization/widgets/calendar_card.dart';
import 'package:towork/features/visualization/widgets/viz_day_sheet.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

final _now = DateTime(2027, 11, 6, 14, 33);
DateTime _day(int day) => DateTime(_now.year, _now.month, day);
Todo _task(
  int index, {
  DateTime? due,
  TodoStatus status = TodoStatus.pending,
}) => Todo(
  id: 'event$index',
  title: '检查项目进度 $index',
  source: TodoSource.ai,
  dueAt: due ?? DateTime(_now.year, _now.month, 8, 10, index),
  status: status,
  createdAt: _day(1),
);

Future<TodoRepository> _mount(
  WidgetTester tester,
  List<Todo> tasks, {
  double width = 390,
  double scale = 1,
  String language = 'zh',
  DateTime Function()? clock,
  bool Function(Todo)? visible,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 780);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(AppToast.dismiss);
  final todos = TodoRepository(initial: tasks);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        workspaceNowProvider.overrideWithValue(clock ?? () => _now),
        todoListProvider.overrideWith((ref) => todos),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale(language),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Consumer(
                builder: (_, ref, _) {
                  final data = ref.watch(todoListProvider);
                  return CalendarCard(
                    categories: const [],
                    todos: visible == null
                        ? data
                        : data.where(visible).toList(),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return todos;
}

Finder _date(int day) =>
    find.bySemanticsLabel(RegExp('^${_now.month} 月 $day 日，'));

Future<void> _openDay(WidgetTester tester, int day) async {
  final date = _date(day);
  await tester.ensureVisible(date);
  await tester.pumpAndSettle();
  await tester.tap(date);
  await tester.pumpAndSettle();
  expect(find.byType(VizDaySheet), findsOneWidget);
}

Future<void> _drop(WidgetTester tester, Todo task, DateTime day) async {
  final cell = find.byKey(ValueKey(day));
  final target = tester.widget<DragTarget<Todo>>(cell);
  final drag = DragTargetDetails<Todo>(
    data: task,
    offset: tester.getCenter(cell),
  );
  if (target.onWillAcceptWithDetails!(drag)) target.onAcceptWithDetails!(drag);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('clock changes leave 42 distinct local midnight drop targets', (
    tester,
  ) async {
    await _mount(tester, [_task(1, due: DateTime(2027, 11, 8, 0, 15).toUtc())]);
    final days = tester
        .widgetList<DragTarget<Todo>>(find.byType(DragTarget<Todo>))
        .map((target) => (target.key! as ValueKey<DateTime>).value)
        .toList();
    expect(days, List.generate(42, (i) => DateTime(2027, 11, 1 + i)));
    await _openDay(tester, 8);
    expect(find.textContaining('00:15 截止'), findsOneWidget);
  });

  testWidgets(
    'long-press reschedule preserves the local wall time and can be undone',
    (tester) async {
      final due = DateTime(_now.year, _now.month, 8, 0, 15, 33, 406, 101);
      final task = _task(1, due: due.toUtc());
      final todos = await _mount(tester, [task]);
      final chip = find.byType(LongPressDraggable<Todo>);
      final drag = await tester.startGesture(tester.getCenter(chip));
      await tester.pump(const Duration(milliseconds: 400));
      await drag.moveTo(tester.getCenter(find.byKey(ValueKey(_day(10)))));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(todos.byId(task.id)!.dueAt!.toLocal(), due.copyWith(day: 10));
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(todos.byId(task.id)!.dueAt, task.dueAt);
    },
  );

  testWidgets('a stale drag never overwrites a newer deadline', (tester) async {
    final task = _task(1);
    final todos = await _mount(tester, [task]);
    todos.updateTodo(task.rescheduled(_day(15)));
    await tester.pumpAndSettle();
    await _drop(tester, task, _day(11));
    expect(todos.byId(task.id)!.dueAt, _day(15));
    expect(find.text('记录已变化，请重新打开后再操作'), findsOneWidget);
  });

  for (final (width, scale, lang) in [
    (390.0, 1.0, 'zh'),
    (320.0, 2.0, 'zh'),
    (320.0, 2.0, 'en'),
    (375.0, 1.6, 'ja'),
  ]) {
    testWidgets('crowded month fits $width at $scale in $lang', (tester) async {
      await _mount(
        tester,
        List.generate(6, (i) => _task(i)),
        width: width,
        scale: scale,
        language: lang,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('+4'), findsOneWidget);
      expect(find.byType(LongPressDraggable<Todo>), findsNWidgets(2));
      if (lang == 'zh') {
        await _openDay(tester, 8);
        expect(tester.takeException(), isNull);
        expect(find.text('检查项目进度 0').hitTestable(), findsWidgets);
      }
    });
  }

  testWidgets(
    'the day sheet keeps the search scope, excludes cancelled tasks and offers undo',
    (tester) async {
      final todos = await _mount(
        tester,
        [_task(1), _task(2), _task(3, status: TodoStatus.cancelled)],
        width: 740,
        visible: (task) => task.id != 'event2',
      );
      await _openDay(tester, 8);
      expect(find.text('检查项目进度 2'), findsNothing);
      expect(find.text('检查项目进度 3'), findsNothing);
      final complete = find.bySemanticsLabel('完成：检查项目进度 1');
      await tester.tap(complete);
      await tester.pumpAndSettle();
      expect(todos.byId('event1')!.status, TodoStatus.done);
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(todos.byId('event1')!.status, TodoStatus.pending);
    },
  );

  testWidgets('the month follows midnight until the user navigates away', (
    tester,
  ) async {
    var now = DateTime(2027, 1, 31, 23, 59, 55);
    await _mount(tester, [], clock: () => now);
    expect(find.text('2027 年 1 月'), findsOneWidget);
    now = DateTime(2027, 2, 1);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('2027 年 2 月'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('上一月'));
    await tester.pumpAndSettle();
    expect(find.text('2027 年 1 月'), findsOneWidget);
    now = DateTime(2027, 3, 1);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.text('2027 年 1 月'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('回到今天'));
    await tester.pumpAndSettle();
    expect(find.text('2027 年 3 月'), findsOneWidget);
  });
}
