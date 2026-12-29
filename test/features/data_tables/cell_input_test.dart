import 'package:flutter/cupertino.dart' show CupertinoDatePicker;
import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/core/widgets/workspace_nav_bar.dart';
import 'package:towork/data/repositories/data_table_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/features/data_tables/widgets/add_row_sheet.dart';
import 'package:towork/features/data_tables/widgets/field_editors.dart';
import 'package:towork/features/data_tables/widgets/row_detail_page.dart';
import 'package:towork/theme/app_theme.dart';

Future<void> _editor(
  WidgetTester tester,
  DataColumnDef column,
  List<String> writes, {
  String? current,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showFieldEditor(
              context,
              column: column,
              current: current,
              onSave: writes.add,
            ),
            child: const Text('编辑单元格'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('编辑单元格'));
  await tester.pumpAndSettle();
}

Future<void> _withTable(
  WidgetTester tester,
  DataTableRepository repo,
  Widget child,
) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(AppToast.dismiss);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [dataTableProvider.overrideWith((ref) => repo)],
      child: MaterialApp(theme: AppTheme.light, home: child),
    ),
  );
  await tester.pumpAndSettle();
}

DataTableRepository _repo() => DataTableRepository(
  initial: DataTableBundle(
    tables: [
      DataTableDef(
        id: 't',
        name: '明细',
        createdAt: DateTime(2026),
        columns: [
          DataColumnDef(name: '金额', type: 'money'),
          DataColumnDef(name: '审核', type: 'bool'),
          DataColumnDef(name: '必选', type: 'bool', isRequired: true),
        ],
      ),
    ],
    rows: [],
    logs: [],
  ),
);

void main() {
  testWidgets('日期快捷键同步滚轮及写入值，必填项不允许清空', (tester) async {
    final writes = <String>[];
    await _editor(
      tester,
      DataColumnDef(name: '日期', type: 'date', isRequired: true),
      writes,
      current: '2001-01-01',
    );
    final picker = find.byType(CupertinoDatePicker);
    final before = tester.state(picker);
    expect(find.text('清除'), findsNothing);
    await tester.tap(find.text('明天'));
    await tester.pumpAndSettle();
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day + 1);
    final initial = tester.widget<CupertinoDatePicker>(picker).initialDateTime;
    expect(tester.state(picker), isNot(same(before)));
    expect(DateUtils.isSameDay(initial, day), isTrue);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(writes.single, day.toIso8601String().split('T').first);
  });

  testWidgets(
    'rejects imprecise and malformed amounts without changing pasted text',
    (tester) async {
      final writes = <String>[];
      await _editor(tester, DataColumnDef(name: '金额', type: 'money'), writes);
      final input = find.byType(TextField);
      for (final text in [
        '12.345',
        '.5',
        '007',
        '1e3',
        '1,20',
        '1x2',
        '1' * 39,
      ]) {
        await tester.enterText(input, text);
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(writes, isEmpty, reason: text);
        expect(tester.widget<TextField>(input).controller!.text, text);
        expect(find.text('金额需为数字，且不超过 2 位小数'), findsOneWidget);
      }
      await tester.enterText(input, ' -12345678901234567890.1 ');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(writes, ['-12345678901234567890.10']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('numbers keep decimal precision and drop insignificant zeroes', (
    tester,
  ) async {
    final writes = <String>[];
    await _editor(tester, DataColumnDef(name: '重量', type: 'number'), writes);
    await tester.enterText(find.byType(TextField), '-1.2300');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(writes, ['-1.23']);
  });

  for (final length in [2, 8]) {
    testWidgets('optional selection can be unset among $length options', (
      tester,
    ) async {
      final options = List.generate(length, (i) => '项目$i');
      final writes = <String>[];
      await _editor(
        tester,
        DataColumnDef(name: '状态', type: 'enum', enumOptions: options),
        writes,
        current: options.first,
      );
      await tester.tap(find.text('清除'));
      await tester.pumpAndSettle();
      expect(writes, ['']);
    });
  }
  testWidgets('required selection never offers to clear', (tester) async {
    final writes = <String>[];
    await _editor(
      tester,
      DataColumnDef(
        name: '状态',
        type: 'enum',
        isRequired: true,
        enumOptions: ['待办', '完成'],
      ),
      writes,
      current: '待办',
    );
    expect(find.text('清除'), findsNothing);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(writes, ['完成']);
  });

  testWidgets('a drafted row distinguishes an explicit no from unset', (
    tester,
  ) async {
    final repo = _repo();
    await _withTable(
      tester,
      repo,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAddRowSheet(context, repo.tableById('t')!),
            child: const Text('新增'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('新增'));
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsOneWidget);
    final options = find.byType(WorkspaceSegmentedControl);
    expect(tester.widget<WorkspaceSegmentedControl>(options).selectedIndex, 0);
    await tester.tap(find.descendant(of: options, matching: find.text('否')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('未填写').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '12.345');
    await tester.tap(find.text('保存').last);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '3');
    await tester.tap(find.text('保存').last);
    await tester.pumpAndSettle();
    expect(find.text('¥3.00'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(repo.rowsOf('t').single.values, {
      '金额': '3.00',
      '审核': 'false',
      '必选': 'false',
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'an existing optional boolean can be cleared without editing other fields',
    (tester) async {
      final repo = _repo();
      final row = repo.addRow('t', {'金额': '3.00', '审核': 'false', '必选': 'true'});
      await _withTable(
        tester,
        repo,
        RowDetailPage(tableId: 't', rowId: row.id),
      );
      final options = find.byType(WorkspaceSegmentedControl);
      await tester.tap(find.descendant(of: options, matching: find.text('是')));
      await tester.pumpAndSettle();
      expect(repo.rowsOf('t').single.values['审核'], 'true');
      await tester.tap(
        find.descendant(of: options, matching: find.text('未填写')),
      );
      await tester.pumpAndSettle();
      final saved = repo.rowsOf('t').single;
      expect(saved.values['审核'] ?? '', isEmpty);
      expect(saved.values['金额'], '3.00');
      expect(saved.values['必选'], 'true');
      expect(tester.takeException(), isNull);
    },
  );
}
