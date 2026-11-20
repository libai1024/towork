import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/chat/business_panel_page.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/data/repositories/data_table_repository.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/chat/business_panel.dart';
import 'package:towork/domain/chat/chat_question.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/features/chat/widgets/ai_record_choices.dart';
import 'package:towork/features/chat/widgets/ai_business_panel.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  final now = DateTime(2026, 11, 20);
  Future<void> mount(
    WidgetTester t,
    Widget widget,
    List<Override> overrides,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 680);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: SingleChildScrollView(child: widget)),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    'same-title candidates dispatch the tapped ID and remove disappeared options',
    (t) async {
      String? selected;
      await mount(
        t,
        AiRecordChoices(
          question: ChatQuestion(
            question: '哪条核对发票？',
            records: true,
            options: ['office', 'property', 'gone'],
          ),
          enabled: true,
          answered: false,
          onChoose: (text, id) async {
            selected = id;
            return true;
          },
        ),
        [
          todoListProvider.overrideWith(
            (_) => TodoRepository(
              initial: [
                for (final id in ['office', 'property'])
                  Todo(
                    id: id,
                    title: '核对发票',
                    createdAt: now,
                    note: id == 'office' ? '办公用品' : '物业费',
                  ),
              ],
            ),
          ),
        ],
      );
      expect(find.text('物业费'), findsOneWidget);
      expect(find.byKey(const ValueKey('record-choice-gone')), findsNothing);
      await t.tap(find.text('物业费'));
      await t.pumpAndSettle();
      expect(selected, 'property');
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'five rows per page, opens the precise row and requests approval',
    (t) async {
      final panel = BusinessPanel.decode({
        'version': 1,
        'type': 'business_rows',
        'query': <String, Object?>{
          'table_id': 'book',
          'field_ids': ['sku', 'status'],
        },
        'action': {'field_id': 'status', 'value': '已付款'},
      })!;
      final table = DataTableDef(
        id: 'book',
        name: '采购',
        createdAt: now,
        columns: [
          DataColumnDef(id: 'sku', name: '项目', type: 'text'),
          DataColumnDef(
            id: 'status',
            name: '状态',
            type: 'enum',
            enumOptions: ['未付款', '已付款'],
          ),
        ],
      );
      final rows = [
        for (int i = 0; i < 7; i++)
          DataRow(
            id: 'r$i',
            tableId: 'book',
            values: {'项目': '物品 $i', '状态': '未付款'},
            updatedAt: now,
          ),
      ];
      (String, String)? selected;
      await mount(
        t,
        AiBusinessPanel(
          panel: panel,
          enabled: true,
          onRequest: (s, id) async {
            selected = (s, id);
            return true;
          },
        ),
        [
          dataTableProvider.overrideWith(
            (_) => DataTableRepository(
              initial: DataTableBundle(tables: [table], rows: rows, logs: []),
            ),
          ),
          businessPanelPageProvider.overrideWith(
            (_, key) async => (
              total: 7,
              ids: rows.skip(key.page * 5).take(5).map((r) => r.id).toList(),
            ),
          ),
        ],
      );
      expect(find.text('物品 4'), findsOneWidget);
      expect(find.text('物品 5'), findsNothing);
      await t.tap(find.bySemanticsLabel('下一页'));
      await t.pumpAndSettle();
      await t.tap(find.text('物品 6'));
      await t.pumpAndSettle();
      expect(selected, isNull);
      await t.tap(find.byKey(const ValueKey('business-propose')));
      await t.pumpAndSettle();
      expect(selected, ('将「物品 6」的状态改为已付款。', 'r6'));
      expect(rows.last.values['状态'], '未付款');
      expect(t.takeException(), isNull);
    },
  );
}
