import 'dart:async';

import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/core/widgets/app_pressable.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/repositories/data_table_repository.dart';
import 'package:towork/domain/models/data_table.dart';
import 'package:towork/features/data_tables/widgets/add_row_sheet.dart';
import 'package:towork/features/data_tables/widgets/field_editors.dart';
import 'package:towork/features/data_tables/widgets/new_table_sheet.dart';
import 'package:towork/theme/app_theme.dart';

Finder _button(String label) => find.byWidgetPredicate(
  (w) => w is AppPressable && w.semanticLabel == label,
);
DataTableRepository _repo() => DataTableRepository(
  initial: DataTableBundle(
    tables: [
      DataTableDef(
        id: 't',
        name: '采购单',
        createdAt: DateTime(2026),
        columns: [
          DataColumnDef(name: '名称', type: 'text'),
          DataColumnDef(name: '签收', type: 'bool', isRequired: true),
        ],
      ),
    ],
    rows: [],
    logs: [],
  ),
);

Future<DataTableRepository> _open(
  WidgetTester tester, {
  void Function(BuildContext)? launch,
  Size size = const Size(390, 844),
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(AppToast.dismiss);
  final repo = _repo();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [dataTableProvider.overrideWith((ref) => repo)],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                if (launch != null) {
                  launch(context);
                } else {
                  showAddRowSheet(context, repo.tableById('t')!);
                }
              },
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

Future<void> _dismiss(WidgetTester tester, String via) async {
  switch (via) {
    case 'close':
      await tester.tap(_button('关闭').last);
    case 'back':
      await tester.binding.handlePopRoute();
    case 'outside':
      await tester.tapAt(const Offset(4, 4));
    case 'escape':
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    case 'drag':
      await tester.drag(find.text('新增一行'), const Offset(0, 320));
    default:
      fail('Unknown dismissal');
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'a back event in the same frame as save does not open a discard dialog',
    (tester) async {
      final pending = Completer<void>();
      final stored = <String>[];
      await _open(
        tester,
        launch: (context) => showFieldEditor(
          context,
          column: DataColumnDef(name: '名称', type: 'text'),
          onSave: (text) async {
            await pending.future;
            stored.add(text);
          },
        ),
      );
      await tester.enterText(find.byType(TextField), '保留');
      await tester.tap(find.text('保存'));
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 360));
      expect(find.text('放弃编辑'), findsNothing);
      expect(tester.testTextInput.isVisible, isFalse);
      pending.complete();
      await tester.pumpAndSettle();
      expect(stored, ['保留']);
      expect(find.text('打开'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final via in ['back', 'outside', 'close', 'drag', 'escape']) {
    testWidgets('$via offers to keep or discard a partly entered row', (
      tester,
    ) async {
      final repo = await _open(tester);
      await tester.tap(find.text('未填写'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '书桌');
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      await _dismiss(tester, via);
      expect(find.text('继续编辑'), findsOneWidget);
      await tester.tap(find.text('继续编辑'));
      await tester.pumpAndSettle();
      expect(find.text('书桌'), findsOneWidget);
      await _dismiss(tester, via);
      await tester.tap(find.text('放弃编辑'));
      await tester.pumpAndSettle();
      expect(find.text('新增一行'), findsNothing);
      expect(repo.rowsOf('t'), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a clean or reverted boolean default closes immediately', (
    tester,
  ) async {
    await _open(tester);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
    }
    await _dismiss(tester, 'back');
    expect(find.text('新增一行'), findsNothing);
    expect(find.text('继续编辑'), findsNothing);
    expect(find.text('打开'), findsOneWidget);
  });

  testWidgets('closing and system back cannot interrupt a pending cell write', (
    tester,
  ) async {
    final pending = Completer<void>();
    String? result;
    await _open(
      tester,
      launch: (context) async {
        result = await showFieldEditor(
          context,
          column: DataColumnDef(name: '商品', type: 'text'),
          onSave: (_) => pending.future,
        );
      },
    );
    await tester.enterText(find.byType(TextField), '不丢失');
    await tester.tap(find.text('保存'));
    await tester.pump();
    await tester.tap(_button('关闭'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('放弃编辑'), findsNothing);
    pending.complete();
    await tester.pumpAndSettle();
    expect(result, '不丢失');
    expect(tester.takeException(), isNull);
  });

  testWidgets('back out of a nested field then keep and submit its parent', (
    tester,
  ) async {
    final repo = await _open(
      tester,
      launch: (context) => showNewTableSheet(context),
    );
    await tester.enterText(find.byType(TextField), '工单');
    await tester.tap(_button('添加字段'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '附注');
    await _dismiss(tester, 'back');
    await tester.tap(find.text('放弃编辑'));
    await tester.pumpAndSettle();
    expect(find.text('工单'), findsOneWidget);
    expect(find.text('附注'), findsNothing);
    await _dismiss(tester, 'outside');
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    final table = repo.snapshot.tables.firstWhere(
      (table) => table.name == '工单',
    );
    expect(table.columns, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(320, 540), const Size(1024, 768)]) {
    testWidgets(
      'unsubmitted text survives dismissal on ${size.width} with large labels',
      (tester) async {
        await _open(
          tester,
          size: size,
          scale: 2,
          launch: (context) => showFieldEditor(
            context,
            column: DataColumnDef(name: '多行编辑', type: 'text'),
          ),
        );
        await tester.enterText(find.byType(TextField), '第一行\n第二行');
        await _dismiss(tester, 'outside');
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.text('继续编辑'));
        await tester.tap(find.text('继续编辑'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          '第一行\n第二行',
        );
        await _dismiss(tester, 'back');
        await tester.ensureVisible(find.text('放弃编辑'));
        await tester.tap(find.text('放弃编辑'));
        await tester.pumpAndSettle();
        expect(find.text('多行编辑'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
