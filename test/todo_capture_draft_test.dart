import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/core/todo/create_todo_sheet.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/features/todo/todo_list_page.dart';
import 'package:towork/theme/app_theme.dart';

final _title = find.byKey(const ValueKey('todo-create-title'));
final _note = find.byKey(const ValueKey('todo-create-note'));
final _step = find.byKey(const ValueKey('step-input'));
final _confirm = find.text('放弃这次编辑？');
final _save = find.byTooltip('创建');
final _sheet = find.byType(CreateTodoSheet);

Future<TodoRepository> _open(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(AppToast.dismiss);
  final repo = TodoRepository(initial: []);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [todoListProvider.overrideWith((ref) => repo)],
      child: MaterialApp(theme: AppTheme.light, home: const TodoListPage()),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('新建待办'));
  await tester.pumpAndSettle();
  expect(_title, findsOneWidget);
  return repo;
}

Future<void> _leave(WidgetTester tester, String via) async {
  switch (via) {
    case 'outside':
      await tester.tapAt(const Offset(4, 4));
    case 'drag':
      await tester.drag(
        find.descendant(of: _sheet, matching: find.text('新建待办')),
        const Offset(0, 220),
      );
    case 'close':
      await tester.tap(
        find.descendant(of: _sheet, matching: find.byTooltip('关闭')),
      );
    case 'back':
      await tester.binding.handlePopRoute();
    case 'escape':
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  }
  await tester.pumpAndSettle();
}

void main() {
  for (final via in ['outside', 'close', 'back', 'escape', 'drag']) {
    testWidgets(
      'capture keeps the title and note on $via until explicit discard',
      (tester) async {
        final repo = await _open(tester);
        await tester.enterText(_title, '核对明细');
        await tester.enterText(_note, '保留这一行');
        await _leave(tester, via);
        expect(_confirm, findsOneWidget);
        await tester.tap(find.text('继续编辑'));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(_title).controller!.text, '核对明细');
        expect(tester.widget<TextField>(_note).controller!.text, '保留这一行');
        await _leave(tester, 'back');
        await tester.tap(find.text('放弃编辑'));
        await tester.pumpAndSettle();
        expect(_sheet, findsNothing);
        expect(repo.snapshot, isEmpty);
      },
    );
  }

  testWidgets(
    'unfinished step alone is a draft, and choosing keep allows one commit',
    (tester) async {
      final repo = await _open(tester);
      await tester.ensureVisible(find.text('添加步骤'));
      await tester.tap(find.text('添加步骤'));
      await tester.pumpAndSettle();
      await tester.enterText(_step, '核对单号');
      await _leave(tester, 'back');
      expect(_confirm, findsOneWidget);
      await tester.tap(find.text('继续编辑'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_step).controller!.text, '核对单号');
      await tester.enterText(_title, '出货记录');
      await tester.pump();
      await tester.tap(_save);
      await tester.pumpAndSettle();
      expect(repo.snapshot.single.steps.single.title, '核对单号');
      expect(_confirm, findsNothing);
    },
  );

  testWidgets('the initial form and reverted text close without a prompt', (
    tester,
  ) async {
    await _open(tester);
    await tester.enterText(_title, '一个想法');
    await tester.enterText(_title, '');
    await _leave(tester, 'close');
    expect(_sheet, findsNothing);
    expect(_confirm, findsNothing);
  });

  for (final (size, inset) in [
    (const Size(740, 360), 230.0),
    (const Size(320, 548), 346.0),
  ]) {
    testWidgets(
      'twofold text and keyboard keep capture input and action reachable at $size',
      (tester) async {
        final repo = await _open(tester, size: size, scale: 2);
        final before = tester.state<EditableTextState>(
          find.descendant(of: _title, matching: find.byType(EditableText)),
        );
        await tester.enterText(_title, '初稿');
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.state<EditableTextState>(
            find.descendant(of: _title, matching: find.byType(EditableText)),
          ),
          same(before),
        );
        final viewport = tester.getRect(
          find
              .descendant(
                of: _sheet,
                matching: find.byType(SingleChildScrollView),
              )
              .first,
        );
        expect(viewport.height, greaterThanOrEqualTo(54));
        expect(viewport.bottom, lessThanOrEqualTo(size.height - inset));
        expect(_title.hitTestable(), findsOneWidget);
        expect(_save.hitTestable(), findsOneWidget);
        await tester.enterText(_title, '核对附件');
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(_note).focusNode!.hasFocus, isTrue);
        expect(_note.hitTestable(), findsOneWidget);
        await tester.enterText(_note, '有备注');
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(_title).controller!.text, '核对附件');
        expect(tester.widget<TextField>(_note).controller!.text, '有备注');
        await tester.tap(_save);
        await tester.pumpAndSettle();
        expect(repo.snapshot.single.note, '有备注');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
