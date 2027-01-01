import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/repositories/category_repository.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/features/todo/todo_list_page.dart';
import 'package:towork/theme/app_theme.dart';
import 'package:towork/l10n/strings.dart';

final _now = DateTime(2026, 10, 31, 8, 30);
final _one = DateTime(2026, 11, 3, 10, 30);
final _two = DateTime(2026, 11, 4, 15, 45);
final _fixed = DateTime(2026, 11, 2, 8);

Future<TodoRepository> _open(
  WidgetTester tester, {
  bool recurring = false,
  String language = 'zh',
  Size size = const Size(390, 844),
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(AppToast.dismiss);
  final todos = TodoRepository(
    clock: () => _now,
    initial: [
      Todo(
        id: 'one',
        title: '第一项',
        createdAt: _now,
        dueAt: _one,
        categoryId: 'a',
        seriesId: recurring ? 'series' : null,
        // Weekly occurrences three days ahead are visible in the task list.
        repeatRule: recurring ? 'FREQ=WEEKLY' : null,
        remindRules: [
          const RemindRule(id: 'early', offsetMinutes: 15),
          RemindRule(id: 'fixed', absoluteAt: _fixed),
        ],
      ),
      Todo(
        id: 'two',
        title: '第二项',
        createdAt: _now,
        dueAt: _two,
        categoryId: 'b',
        sortOrder: 1,
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        workspaceNowProvider.overrideWithValue(() => _now),
        todoListProvider.overrideWith((ref) => todos),
        categoryListProvider.overrideWith(
          (ref) => CategoryRepository(
            initial: const [
              Category(id: 'a', name: '个人', colorValue: 0xff345678),
              Category(
                id: 'b',
                name: '工作',
                colorValue: 0xff876543,
                sortOrder: 1,
              ),
            ],
          ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const TodoListPage(),
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationDelegates,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return todos;
}

Future<void> _tap(WidgetTester tester, String label) async {
  final text = find.text(label);
  final target = text.evaluate().isNotEmpty
      ? text.last
      : find.byTooltip(label).last;
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _select(WidgetTester tester) async {
  await tester.longPress(find.byKey(const ValueKey('one')));
  await tester.pumpAndSettle();
  await _tap(tester, '全选');
  expect(find.text('已选 2 项'), findsOneWidget);
}

void main() {
  testWidgets(
    'batch rescheduling and clearing deadlines offer undo with the original rules',
    (tester) async {
      final repo = await _open(tester);
      await _select(tester);
      await _tap(tester, '改截止');
      await _tap(tester, '明天 09:00');
      expect(repo.byId('one')!.dueAt, DateTime(2026, 11, 1, 9));
      expect(repo.byId('two')!.dueAt, DateTime(2026, 11, 1, 9));
      await _tap(tester, '撤销');
      expect(repo.byId('one')!.dueAt, _one);
      expect(repo.byId('two')!.dueAt, _two);

      await _select(tester);
      await _tap(tester, '改截止');
      expect(find.textContaining('固定时间提醒'), findsOneWidget);
      await _tap(tester, '清除截止');
      expect(repo.byId('one')!.dueAt, isNull);
      expect(repo.byId('two')!.dueAt, isNull);
      expect(repo.byId('one')!.remindRules.single.absoluteAt, _fixed);
      await tester.pump(const Duration(seconds: 5));
      await _tap(tester, '撤销');
      expect(repo.byId('one')!.dueAt, _one);
      expect(repo.byId('two')!.dueAt, _two);
      expect(repo.byId('one')!.remindRules, hasLength(2));
    },
  );

  testWidgets('batch category undo restores different original categories', (
    tester,
  ) async {
    final repo = await _open(tester);
    await _select(tester);
    await _tap(tester, '改分类');
    await _tap(tester, '未分类');
    expect(repo.snapshot.map((t) => t.categoryId), [null, null]);
    await _tap(tester, '撤销');
    expect(repo.byId('one')!.categoryId, 'a');
    expect(repo.byId('two')!.categoryId, 'b');
  });

  testWidgets(
    'editing a selected item in another view invalidates the entire batch',
    (tester) async {
      final repo = await _open(tester);
      await _select(tester);
      await _tap(tester, '改截止');
      final later = DateTime(2026, 11, 20, 14);
      repo.updateTodo(repo.byId('one')!.copyWith(dueAt: later));
      await tester.pumpAndSettle();
      await _tap(tester, '清除截止');
      expect(repo.byId('one')!.dueAt, later);
      expect(repo.byId('two')!.dueAt, _two);
      expect(find.textContaining('记录已变化'), findsOneWidget);
      expect(find.text('已选 2 项'), findsOneWidget);
    },
  );

  testWidgets(
    'mixed series need explicit confirmation and never edit unselected occurrences',
    (tester) async {
      final repo = await _open(tester, recurring: true);
      for (final choice in [('改分类', '未分类'), ('改截止', '清除截止')]) {
        await _select(tester);
        await _tap(tester, choice.$1);
        await _tap(tester, choice.$2);
        expect(find.text('仅修改选中项'), findsOneWidget);
        expect(repo.byId('one')!.dueAt, _one);
        expect(repo.byId('one')!.categoryId, 'a');
        await _tap(tester, '取消');
        expect(find.text('已选 2 项'), findsOneWidget);
        await _tap(tester, choice.$1);
        await _tap(tester, choice.$2);
        await _tap(tester, '仅修改选中项');
        expect(repo.byId('one')!.seriesId, 'series');
        if (choice.$1 == '改分类') {
          expect(repo.byId('one')!.categoryId, isNull);
        } else {
          expect(repo.byId('one')!.dueAt, isNull);
        }
        await _tap(tester, '撤销');
      }
    },
  );

  testWidgets(
    'back closes the menu first and then exits selection, as does Escape',
    (tester) async {
      final repo = await _open(tester);
      await _select(tester);
      await _tap(tester, '改截止');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('已选 2 项'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('已选 2 项'), findsNothing);
      expect(find.byKey(const ValueKey('one')), findsOneWidget);
      await _select(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('已选 2 项'), findsNothing);
      expect(repo.byId('one')!.dueAt, _one);
    },
  );

  testWidgets(
    'empty selections cannot trigger a write or open editing sheets',
    (tester) async {
      final repo = await _open(tester);
      await _select(tester);
      await _tap(tester, '取消全选');
      for (final label in ['改分类', '改截止', '删除', '完成']) {
        await _tap(tester, label);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.text('已选 0 项'), findsOneWidget);
      }
      expect(repo.byId('one')!.isActive, isTrue);
      expect(repo.byId('two')!.dueAt, _two);
    },
  );

  for (final locale in ['en', 'ja']) {
    testWidgets('selection controls remain readable at 2x in $locale', (
      tester,
    ) async {
      await _open(
        tester,
        scale: 2,
        size: const Size(320, 640),
        language: locale,
      );
      await tester.longPress(find.byKey(const ValueKey('one')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final l = tester.element(find.byType(TodoListPage)).strings;
      await _tap(tester, l.selectAll);
      expect(tester.takeException(), isNull);
      for (final label in [
        l.cancel,
        l.deselectAll,
        l.complete,
        l.changeCategory,
        l.changeDueDate,
        l.deleteLabel,
      ]) {
        final action = find.bySemanticsLabel(
          RegExp('^${RegExp.escape(label)}'),
        );
        expect(action.hitTestable(), findsWidgets, reason: label);
        expect(tester.getSize(action.first).height, greaterThanOrEqualTo(44));
      }
      await _tap(tester, l.changeDueDate);
      await _tap(tester, l.tomorrowAt);
      expect(tester.takeException(), isNull);
      await _tap(tester, l.undo);
      expect(tester.takeException(), isNull);
    });
  }
  for (final size in [const Size(320, 640), const Size(740, 360)]) {
    testWidgets(
      'batch actions fit large text at $size and keep the selection reachable',
      (tester) async {
        final repo = await _open(tester, scale: 2, size: size);
        await _select(tester);
        expect(tester.takeException(), isNull);
        for (final action in ['完成', '改分类', '改截止', '删除']) {
          expect(
            find.text(action).last.hitTestable(),
            findsOneWidget,
            reason: action,
          );
        }
        await _tap(tester, '改截止');
        await _tap(tester, '明天 09:00');
        expect(repo.byId('one')!.dueAt, DateTime(2026, 11, 1, 9));
        expect(tester.takeException(), isNull);
        await _tap(tester, '撤销');
        expect(repo.byId('one')!.dueAt, _one);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
