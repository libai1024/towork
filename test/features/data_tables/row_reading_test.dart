import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/core/widgets/app_pressable.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/repositories/data_table_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/features/data_tables/data_table_detail_page.dart';
import 'package:towork/features/data_tables/widgets/row_detail_page.dart';
import 'package:towork/theme/app_theme.dart';

const _field = '客户反馈与交付内容补充说明';
const _other = '本次办理事项需要再次核对的详细时间';
final _body = '第一段\n\n${'中文与é和 👩🏽‍💻。' * 1500}\n最后一行';

Finder _action(String label) => find.byWidgetPredicate(
  (w) => w is AppPressable && w.semanticLabel == label,
);

Future<DataTableRepository> _mount(
  WidgetTester tester, {
  bool details = true,
  double scale = 1,
  String? text,
  int extra = 0,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 620);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
  addTearDown(AppToast.dismiss);
  final columns = [
    DataColumnDef(name: _field, type: 'text', isRequired: true),
    DataColumnDef(name: _other, type: 'text'),
    for (var i = 0; i < extra; i++) DataColumnDef(name: '备注$i', type: 'text'),
  ];
  final table = DataTableDef(
    id: 't',
    name: '样本',
    createdAt: DateTime(2026),
    columns: columns,
  );
  final repo = DataTableRepository(
    initial: DataTableBundle(tables: [table], rows: [], logs: []),
  );
  final row = repo.addRow('t', {
    _field: text ?? _body,
    _other: '第二项',
  }, source: DataChangeSource.ai);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [dataTableProvider.overrideWith((ref) => repo)],
      child: MaterialApp(
        theme: AppTheme.light,
        home: details
            ? RowDetailPage(tableId: 't', rowId: row.id)
            : const DataTableDetailPage(tableId: 't'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('an edited note preserves indentation and trailing line breaks', (
    tester,
  ) async {
    final repo = await _mount(tester, text: '短文');
    await tester.tap(_action('编辑$_field'));
    await tester.pumpAndSettle();
    const note = '  第一行\n    第二行  \n';
    await tester.enterText(find.byType(TextField), note);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(repo.snapshot.rows.single.values[_field], note);
    expect(tester.takeException(), isNull);
    AppToast.dismiss();
    await tester.pumpAndSettle();
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'long labels, many fields and oversized values stay readable at $scale',
      (tester) async {
        await _mount(tester, scale: scale, extra: 90);
        expect(tester.takeException(), isNull);
        expect(find.text(_field), findsOneWidget);
        expect(find.text('备注89'), findsNothing);
        expect(find.text(_body), findsNothing);
        expect(find.text('查看全文'), findsOneWidget);
        final view = find.text('查看全文');
        await tester.ensureVisible(view);
        await tester.pumpAndSettle();
        await tester.tap(view);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.testTextInput.isVisible, isFalse);
        expect(find.byType(TextField), findsNothing);
        expect(find.text(_body), findsOneWidget);
        expect(find.text('复制全文').hitTestable(), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('查看全文'), findsOneWidget);
      },
    );
  }
  testWidgets(
    'full copy preserves line breaks and graphemes without writing a row',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final repo = await _mount(tester);
      final before = repo.snapshot;
      await tester.tap(find.text('查看全文'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('复制全文'));
      await tester.pumpAndSettle();
      expect(copied, _body);
      expect(find.text('已复制'), findsOneWidget);
      expect(repo.snapshot, same(before));
      AppToast.dismiss();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('saving an unchanged cell does not create a change log', (
    tester,
  ) async {
    final repo = await _mount(tester, text: '  短文\n ');
    final before = repo.snapshot;
    await tester.tap(_action('编辑$_field'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(repo.snapshot, same(before));
    expect(find.byType(TextField), findsNothing);
    expect(find.text('已保存'), findsNothing);
  });

  testWidgets('record card previews bound long fields even with large fonts', (
    tester,
  ) async {
    await _mount(tester, details: false, scale: 2);
    expect(tester.takeException(), isNull);
    final label = tester.widget<Text>(find.text(_other));
    expect(label.maxLines, 1);
    expect(label.overflow, TextOverflow.ellipsis);
    expect(find.text(_body), findsNothing);
    expect(find.text('第二项'), findsOneWidget);
  });
}
