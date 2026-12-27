import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/core/widgets/app_pressable.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/repositories/data_table_repository.dart';
import 'package:towork/features/data_tables/widgets/new_table_sheet.dart';
import 'package:towork/features/data_tables/widgets/table_field_form.dart';
import 'package:towork/theme/app_theme.dart';

Future<DataTableRepository> _open(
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
  final repo = DataTableRepository(
    initial: DataTableBundle(tables: [], rows: [], logs: []),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [dataTableProvider.overrideWith((ref) => repo)],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showNewTableSheet(context),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开'));
  await tester.pumpAndSettle();
  return repo;
}

Finder _action(String label) => find.byWidgetPredicate(
  (w) => w is AppPressable && w.semanticLabel == label,
);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder get _inputs => find.descendant(
  of: find.byType(TableFieldForm),
  matching: find.byType(TextField),
);
void main() {
  testWidgets(
    'empty columns and oversized names can be corrected without losing other inputs',
    (tester) async {
      final repo = await _open(tester);
      final input = find.byType(TextField);
      await tester.enterText(input, '表' * 201);
      await _tap(tester, find.text('创建'));
      expect(find.text('最多可输入 200 个字符'), findsOneWidget);
      await tester.enterText(input, '账本');
      await _tap(tester, _action('删除字段名称'));
      await _tap(tester, _action('删除字段备注'));
      expect(find.text('至少添加一个字段'), findsOneWidget);
      await _tap(tester, find.text('创建'));
      expect(repo.snapshot.tables, isEmpty);
      await _tap(tester, _action('添加字段'));
      await tester.enterText(_inputs, '备注');
      await _tap(tester, find.text('添加'));
      await _tap(tester, find.text('创建'));
      expect(repo.snapshot.tables.single.name, '账本');
      expect(repo.snapshot.tables.single.columns.single.name, '备注');
    },
  );

  testWidgets(
    'new fields validate names and share the same unit, scale and option editor',
    (tester) async {
      final repo = await _open(tester);
      await tester.enterText(find.byType(TextField), '采购单');
      await _tap(tester, _action('添加字段'));
      await _tap(tester, find.text('添加'));
      expect(find.text('字段名不能为空'), findsOneWidget);
      await tester.enterText(_inputs, '名称');
      await _tap(tester, find.text('添加'));
      expect(find.text('字段名不能重复'), findsOneWidget);

      await tester.enterText(_inputs, '单价');
      await _tap(tester, find.text('金额'));
      await tester.enterText(_inputs.last, '元');
      await _tap(tester, find.text('4'));
      await _tap(tester, find.text('添加'));
      expect(find.text('单价'), findsOneWidget);
      await _tap(tester, _action('添加字段'));
      await tester.enterText(_inputs, '阶段');
      await _tap(tester, find.text('单选'));
      await tester.enterText(_inputs.last, '审查，完成\n审查');
      await _tap(tester, find.text('添加'));
      expect(find.text('「阶段」的选项不能重复'), findsOneWidget);
      await tester.enterText(_inputs.last, '审查，完成\n存档');
      await _tap(tester, find.text('添加'));
      await _tap(tester, find.text('创建'));
      final table = repo.snapshot.tables.single;
      expect(table.name, '采购单');
      expect(table.columns[2].unit, '元');
      expect(table.columns[2].scale, 4);
      expect(table.columns.last.enumOptions, ['审查', '完成', '存档']);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(844, 390), const Size(320, 540)]) {
    testWidgets(
      'new table and field form remain editable at 2x with keyboard ${size.width}',
      (tester) async {
        final repo = await _open(tester, size: size, scale: 2);
        final input = find.byType(TextField);
        await tester.enterText(input, '记事');
        tester.view.viewInsets = FakeViewPadding(bottom: size.height - 154);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.testTextInput.isVisible, isTrue);
        await tester.ensureVisible(input);
        await tester.pumpAndSettle();
        expect(input.hitTestable(), findsOneWidget);
        expect(find.text('创建').hitTestable(), findsOneWidget);
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        await _tap(tester, _action('添加字段'));
        await tester.enterText(_inputs, '描述');
        tester.view.viewInsets = FakeViewPadding(bottom: size.height - 154);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.testTextInput.isVisible, isTrue);
        await tester.ensureVisible(_inputs);
        await tester.pumpAndSettle();
        expect(_inputs.hitTestable(), findsOneWidget);
        expect(find.text('添加').hitTestable(), findsOneWidget);
        await tester.tap(find.text('添加'));
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        await tester.tap(find.text('创建'));
        await tester.pumpAndSettle();
        expect(repo.snapshot.tables.single.columns.last.name, '描述');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
