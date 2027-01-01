import 'package:flutter/cupertino.dart' show CupertinoDatePicker;
import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/core/widgets/app_pressable.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/repositories/data_table_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/features/data_tables/data_table_detail_page.dart';
import 'package:towork/features/data_tables/widgets/field_management_sheet.dart';
import 'package:towork/theme/app_theme.dart';
import 'package:towork/features/data_tables/widgets/table_field_form.dart';

final _now = DateTime(2026, 9, 24);

/// 演示模式（无 session）：内存 DataTableRepository 直接作为 dataTableProvider。
DataTableRepository _seededRepo() {
  final repo = DataTableRepository(
    initial: DataTableBundle(
      tables: [
        DataTableDef(
          id: 'table',
          name: '持仓',
          columns: [
            DataColumnDef(name: '名称', type: 'text', isRequired: true),
            DataColumnDef(name: '数量', type: 'number', unit: '股'),
          ],
          createdAt: _now,
        ),
      ],
      rows: [],
      logs: [],
    ),
  );
  repo.addRow('table', {'名称': '贵州茅台', '数量': '100'});
  repo.addRow('table', {'名称': '比亚迪', '数量': '200'});
  return repo;
}

Future<void> _mount(
  WidgetTester tester,
  DataTableRepository repo,
  Widget home,
) async {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(AppToast.dismiss);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [dataTableProvider.overrideWith((ref) => repo)],
      child: MaterialApp(theme: AppTheme.light, home: home),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _launcher(void Function(BuildContext, WidgetRef) open) => Scaffold(
  body: Consumer(
    builder: (context, ref, _) => TextButton(
      onPressed: () => open(context, ref),
      child: const Text('打开'),
    ),
  ),
);

Finder _pressable(String semanticLabel) => find.byWidgetPredicate(
  (widget) => widget is AppPressable && widget.semanticLabel == semanticLabel,
);

Future<void> _addField(WidgetTester tester, DataTableRepository repo) async {
  await _mount(
    tester,
    repo,
    _launcher(
      (context, ref) =>
          showFieldManagementSheet(context, ref, repo.tableById('table')!),
    ),
  );
  await tester.tap(find.text('打开'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('添加字段'));
  await tester.pumpAndSettle();
}

void main() {
  Future<void> requiredField(
    WidgetTester tester,
    DataTableRepository repo,
    String type,
  ) async {
    await _addField(tester, repo);
    await tester.enterText(find.byType(TextField), '新增列');
    await tester.tap(find.text(type));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('field-required'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
  }

  for (final type in ['日期', '日期时间']) {
    testWidgets('必填$type 用滚轮选择，提交时写入日历值或 UTC 时刻', (tester) async {
      final repo = _seededRepo();
      await requiredField(tester, repo, type);
      expect(find.byType(TextField), findsOneWidget);
      final picker = find.byKey(const ValueKey('field-default-picker'));
      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      expect(find.text('清除'), findsNothing);
      final wheel = tester.widget<CupertinoDatePicker>(
        find.byType(CupertinoDatePicker),
      );
      expect(wheel.initialDateTime.second, 0);
      final chosen = DateTime(2028, 2, 29, 16, 40);
      wheel.onDateTimeChanged(chosen);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(
        find.text(type == '日期' ? '2028-02-29' : '2028-02-29 16:40'),
        findsOneWidget,
      );
      expect(repo.tableById('table')!.columns, hasLength(2));
      await tester.tap(find.text('添加'));
      await tester.pumpAndSettle();
      final raw = type == '日期'
          ? '2028-02-29'
          : chosen.toUtc().toIso8601String();
      expect(rowValues(repo, '新增列'), [raw, raw]);
    });
  }

  testWidgets('批量布尔值必须明确选择，切换类型不带入其他类型的草稿', (tester) async {
    final repo = _seededRepo();
    await requiredField(tester, repo, '布尔');
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(find.text('必填字段需要为现有记录补一个值'), findsOneWidget);
    expect(repo.tableById('table')!.columns, hasLength(2));
    expect(find.bySemanticsLabel('否'), findsOneWidget);
    await tester.tap(find.text('否'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('文本'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      isEmpty,
    );
    await tester.enterText(find.byType(TextField).last, '无关草稿');
    await tester.tap(find.text('布尔'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(rowValues(repo, '新增列'), ['false', 'false']);
  });

  testWidgets('单选回填的选项被改名后须重选，长列表选中最后一项', (tester) async {
    final repo = _seededRepo();
    await requiredField(tester, repo, '单选');
    final options = find.byType(TextField).last;
    await tester.enterText(options, '甲，甲');
    await tester.pumpAndSettle();
    expect(find.text('「新增列」的选项不能重复'), findsOneWidget);
    expect(find.byKey(const ValueKey('field-default-picker')), findsNothing);
    await tester.enterText(options, '甲，乙');
    await tester.pumpAndSettle();
    await tester.tap(find.text('乙'));
    await tester.pumpAndSettle();
    await tester.enterText(options, '甲，丙，丁，戊，己，庚');
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(repo.tableById('table')!.columns, hasLength(2));
    final picker = find.byKey(const ValueKey('field-default-picker'));
    await tester.ensureVisible(picker);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('庚'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(rowValues(repo, '新增列'), ['庚', '庚']);
  });

  testWidgets('超过原子写入上限时直接提示，取消必填后可以继续添加', (tester) async {
    var submitted = false;
    await _mount(
      tester,
      _seededRepo(),
      Scaffold(
        body: TableFieldForm(
          columns: const [],
          rowCount: 500,
          onCancel: () {},
          onSubmit: (field, value) async {
            expect(value, isNull);
            submitted = true;
          },
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '备注');
    await tester.tap(find.text('必填'));
    await tester.pumpAndSettle();
    expect(find.textContaining('499 行'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(submitted, isFalse);
    await tester.tap(find.text('必填'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(submitted, isTrue);
  });

  testWidgets('取消必填时不会把已隐藏的默认值写入旧记录', (tester) async {
    final repo = _seededRepo();
    await _addField(tester, repo);
    await tester.enterText(find.byType(TextField), '新列');
    await tester.tap(find.byKey(const ValueKey('field-required')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '不应写入');
    await tester.tap(find.byKey(const ValueKey('field-required')));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(repo.tableById('table')!.columns.last.isRequired, isFalse);
    for (final row in repo.rowsOf('table')) {
      expect(row.values, isNot(contains('新列')));
    }
  });

  testWidgets('新字段切回文本后，不带入数字单位或单选项', (tester) async {
    final repo = _seededRepo();
    await _addField(tester, repo);
    await tester.enterText(find.byType(TextField), '新列');
    await tester.tap(find.text('数字'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '分钟');
    await tester.tap(find.text('单选'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '甲，乙');
    await tester.tap(find.text('文本'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    final column = repo.tableById('table')!.columns.last;
    expect(column.name, '新列');
    expect(column.enumOptions, isEmpty);
    expect(column.unit, isNull);
  });

  testWidgets('必填金额补值先按所选精度校验，通过后才批量写入', (tester) async {
    final repo = _seededRepo();
    await _addField(tester, repo);
    await tester.enterText(find.byType(TextField), '补充金额');
    await tester.tap(find.text('金额'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('field-required')));
    await tester.tap(find.byKey(const ValueKey('field-required')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '12.345');
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(find.text('金额需为数字，且不超过 2 位小数'), findsOneWidget);
    expect(repo.tableById('table')!.columns, hasLength(2));
    await tester.enterText(find.byType(TextField).last, '-2.1');
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(rowValues(repo, '补充金额'), ['-2.10', '-2.10']);
  });

  testWidgets('打开面板列出字段名、类型与必填标记', (tester) async {
    final repo = _seededRepo();
    await _mount(
      tester,
      repo,
      _launcher(
        (context, ref) =>
            showFieldManagementSheet(context, ref, repo.tableById('table')!),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('管理字段'), findsOneWidget);
    expect(find.text('名称'), findsOneWidget);
    expect(find.text('数量'), findsOneWidget);
    expect(find.text('文本'), findsOneWidget);
    expect(find.text('数字（股）'), findsOneWidget);
    expect(find.text('必填'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('重命名后字段列表与页面列头同步更新', (tester) async {
    final repo = _seededRepo();
    await _mount(tester, repo, DataTableDetailPage(tableId: 'table'));
    // 记录卡片的摘要列头来自字段名。
    expect(find.text('数量'), findsNWidgets(2));

    await tester.tap(_pressable('表设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('管理字段'));
    await tester.pumpAndSettle();
    await tester.tap(_pressable('重命名「数量」'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      ),
      '持仓',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    // 面板列表更新（页面标题本身也叫「持仓」，此处只看字段行与旧名消失）。
    expect(find.text('数字（股）'), findsOneWidget);
    expect(find.text('数量'), findsNothing);
    // 演示仓库同步：字段重命名且行的值键跟随。
    final table = repo.tableById('table')!;
    expect(table.columns[1].name, '持仓');
    for (final row in repo.rowsOf('table')) {
      expect(row.values.containsKey('持仓'), isTrue);
      expect(row.values.containsKey('数量'), isFalse);
    }
    expect(rowValues(repo, '持仓'), unorderedEquals(['100', '200']));

    // 关闭面板后页面列头更新：标题 1 处 + 两张记录卡的列头。
    await tester.tap(_pressable('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('持仓'), findsNWidgets(3));
    expect(find.text('数量'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('添加可选字段成功并出现在列表中', (tester) async {
    final repo = _seededRepo();
    await _mount(
      tester,
      repo,
      _launcher(
        (context, ref) =>
            showFieldManagementSheet(context, ref, repo.tableById('table')!),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('添加字段'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '备注');
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();

    final table = repo.tableById('table')!;
    expect(table.columns, hasLength(3));
    expect(table.columns.last.name, '备注');
    expect(table.columns.last.isRequired, isFalse);
    // 可选字段不给现有行写值。
    for (final row in repo.rowsOf('table')) {
      expect(row.values.containsKey('备注'), isFalse);
    }
    expect(find.text('备注'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('必填字段缺补默认值时界面阻止提交；补值后原子写入全部行', (tester) async {
    final repo = _seededRepo();
    await _mount(
      tester,
      repo,
      _launcher(
        (context, ref) =>
            showFieldManagementSheet(context, ref, repo.tableById('table')!),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('添加字段'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '状态');
    await tester.tap(find.text('单选'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), '待办，完成');
    await tester.tap(find.byKey(const ValueKey('field-required')));
    await tester.pumpAndSettle();
    expect(find.text('将写入全部 2 行现有记录'), findsOneWidget);

    // 缺补默认值：界面报错、不发命令。
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(find.text('必填字段需要为现有记录补一个值'), findsOneWidget);
    expect(repo.tableById('table')!.columns, hasLength(2));

    // 补值后提交成功，全部行拿到同一个默认值。
    expect(find.byType(TextField), findsNWidgets(2));
    await tester.tap(find.text('待办'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();

    final table = repo.tableById('table')!;
    expect(table.columns, hasLength(3));
    final status = table.columns.last;
    expect(status.name, '状态');
    expect(status.isRequired, isTrue);
    expect(status.enumOptions, equals(['待办', '完成']));
    expect(rowValues(repo, '状态'), unorderedEquals(['待办', '待办']));
    expect(tester.takeException(), isNull);
  });

  testWidgets('删除字段确认影响后同步清除行数据', (tester) async {
    final repo = _seededRepo();
    await _mount(
      tester,
      repo,
      _launcher(
        (context, ref) =>
            showFieldManagementSheet(context, ref, repo.tableById('table')!),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    await tester.tap(_pressable('删除「数量」'));
    await tester.pumpAndSettle();
    expect(find.text('同时清除 2 行记录中的字段值。'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();

    final table = repo.tableById('table')!;
    expect(table.columns.map((c) => c.name), equals(['名称']));
    expect(rowValues(repo, '名称'), unorderedEquals(['贵州茅台', '比亚迪']));
    for (final row in repo.rowsOf('table')) {
      expect(row.values.containsKey('数量'), isFalse);
    }
    expect(find.text('数量'), findsNothing);
    expect(find.text('共 1 个字段'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

List<String> rowValues(DataTableRepository repo, String field) => [
  for (final row in repo.rowsOf('table')) row.values[field] ?? '',
];
