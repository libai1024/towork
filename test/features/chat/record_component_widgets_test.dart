import 'package:intl/intl.dart' show DateFormat;
import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/chat/business_panel_page.dart';
import 'package:towork/app/navigation_requests.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/core/agent/agent_table_results.dart';
import 'package:towork/data/repositories/category_repository.dart';
import 'package:towork/l10n/strings.dart';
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
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationDelegates,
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
      expect(find.text('B  物业费'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('record-choice-property')),
        findsNothing,
      );
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'persisted record selection survives removal and can be replaced with none',
    (t) async {
      const snapshot = '物业  十一月物业服务费  11/18 18:00';
      await mount(
        t,
        AiRecordChoices(
          question: ChatQuestion(
            question: '要改哪条？',
            records: true,
            options: ['gone', 'also_gone'],
          ),
          enabled: true,
          answered: true,
          answer: snapshot,
          onChoose: (_, id) async => id == null,
        ),
        [todoListProvider.overrideWith((_) => TodoRepository(initial: []))],
      );
      expect(find.text(snapshot), findsOneWidget);
      await t.tap(find.text('重选'));
      await t.pumpAndSettle();
      await t.tap(find.text('都不是'));
      await t.pumpAndSettle();
      expect(find.text(snapshot), findsNothing);
      expect(find.text('都不是'), findsOneWidget);
      expect(find.text('重选'), findsOneWidget);
    },
  );

  testWidgets('record picker matches the reference rows and footer alignment', (
    t,
  ) async {
    final categories = CategoryRepository(
      initial: [
        Category(
          id: 'property',
          name: '物业',
          colorValue: Colors.blue.toARGB32(),
        ),
        Category(id: 'office', name: '行政', colorValue: Colors.green.toARGB32()),
      ],
    );
    await mount(
      t,
      AiRecordChoices(
        question: ChatQuestion(
          question: '要改哪条「核对发票」？',
          records: true,
          options: ['a', 'b'],
        ),
        enabled: true,
        answered: false,
        onChoose: (_, _) async => true,
      ),
      [
        categoryListProvider.overrideWith((_) => categories),
        todoListProvider.overrideWith(
          (_) => TodoRepository(
            initial: [
              Todo(
                id: 'a',
                title: '核对发票',
                categoryId: 'property',
                note: '十一月物业服务费',
                createdAt: now,
                dueAt: DateTime(2026, 11, 18, 18),
              ),
              Todo(
                id: 'b',
                title: '核对发票',
                categoryId: 'office',
                note: '办公耗材报销',
                createdAt: now,
                dueAt: DateTime(2026, 11, 19, 14),
              ),
            ],
          ),
        ),
      ],
    );
    t.view.physicalSize = const Size(390, 780);
    await t.pumpAndSettle();
    final row = find.byKey(const ValueKey('record-choice-a'));
    final badge = find.ancestor(
      of: find.text('A'),
      matching: find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration! as BoxDecoration).shape == BoxShape.circle,
      ),
    );
    expect(t.getSize(badge), const Size(23, 23));
    expect(t.getSize(row).height, 50);
    expect(t.getTopLeft(find.text('物业')).dx - t.getTopRight(badge).dx, 9);
    expect(
      t.getTopLeft(find.text('物业')).dx,
      t.getTopLeft(find.text('十一月物业服务费')).dx,
    );
    expect(t.getCenter(badge).dy, t.getCenter(find.text('11/18 18:00')).dy);
    final footer = find.bySemanticsLabel('都不是');
    expect(t.getCenter(find.text('都不是')).dy, t.getCenter(footer).dy);
    expect(t.getSize(footer).height, greaterThanOrEqualTo(44));
  });

  testWidgets(
    'PCB tasks without category or notes distinguish dates and keep their IDs',
    (t) async {
      String? chosen;
      await mount(
        t,
        AiRecordChoices(
          question: ChatQuestion(
            question: '这两条「整理 PCB 打板资料」要操作哪一条？',
            records: true,
            options: ['first', 'second'],
          ),
          enabled: true,
          answered: false,
          onChoose: (text, id) async {
            chosen = id;
            return true;
          },
        ),
        [
          todoListProvider.overrideWith(
            (_) => TodoRepository(
              initial: [
                for (final (i, id) in ['first', 'second'].indexed)
                  Todo(
                    id: id,
                    title: '整理 PCB 打板资料',
                    createdAt: now,
                    dueAt: DateTime(2026, 11, 21 + i, 18),
                  ),
              ],
            ),
          ),
        ],
      );
      expect(find.textContaining('整理 PCB 打板资料'), findsOneWidget);
      final row = find.byKey(const ValueKey('record-choice-second'));
      final date = find.descendant(
        of: row,
        matching: find.textContaining('22'),
      );
      expect(date, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('18:00')),
        findsOneWidget,
      );
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final label = t.widget<Text>(date).data!;
      await t.tap(date);
      await t.pumpAndSettle();
      expect(chosen, 'second');
      expect(find.text('B  $label  18:00'), findsOneWidget);
    },
  );

  testWidgets('写入卡只展示已提交的行，读取当前值并交接精确的表与行', (t) async {
    final destinations = <String>[];
    final navigation = AppNavigationRequests()..attach(destinations.add);
    final table = DataTableDef(
      id: 'ledger',
      name: '支出',
      createdAt: now,
      columns: [DataColumnDef(id: 'amount', name: '金额', type: 'money')],
    );
    final rows = [
      for (var i = 0; i < 7; i++)
        DataRow(
          id: 'row_$i',
          tableId: table.id,
          values: {'金额': '$i.00'},
          updatedAt: now,
        ),
    ];
    final data = DataTableRepository(
      initial: DataTableBundle(tables: [table], rows: rows, logs: []),
    );
    await mount(
      t,
      AgentTableResults(
        changes: [
          (tableId: table.id, rowId: null, created: false, deleted: false),
          for (final row in rows.skip(1))
            (tableId: table.id, rowId: row.id, created: true, deleted: false),
        ],
      ),
      [
        dataTableProvider.overrideWith((_) => data),
        appNavigationRequestsProvider.overrideWithValue(navigation),
      ],
    );
    expect(find.text('支出'), findsOneWidget);
    expect(find.textContaining('¥0.00'), findsNothing);
    expect(find.textContaining('¥1.00'), findsOneWidget);
    expect(find.textContaining('¥6.00'), findsNothing);
    data.renameTable('ledger', '出行费用');
    data.updateCell('row_1', '金额', '12345.61');
    await t.pumpAndSettle();
    expect(find.text('出行费用'), findsOneWidget);
    expect(find.textContaining('¥12,345.61'), findsOneWidget);
    final first = find.byKey(const ValueKey('result-row-row_1'));
    await t.tap(find.byKey(const ValueKey('result-table-ledger')));
    await t.tap(first);
    await t.pumpAndSettle();
    expect(destinations, [
      AppRoutes.dataTable('ledger'),
      AppRoutes.dataRow('ledger', 'row_1'),
    ]);
    data.deleteRow('row_1');
    await t.pumpAndSettle();
    expect(first, findsNothing);
    expect(find.text('这条记录已删除'), findsOneWidget);
    data.insertRowRaw(rows[1]);
    await t.pumpAndSettle();
    expect(first, findsOneWidget);
    expect(find.textContaining('¥1.00'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('下一页'));
    await t.pumpAndSettle();
    expect(find.textContaining('¥6.00'), findsOneWidget);
    data.archiveTable('ledger');
    await t.pumpAndSettle();
    expect(find.text('数据表不存在或已归档'), findsOneWidget);
    expect(find.byKey(const ValueKey('result-table-ledger')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'five rows per page, opens the precise row and requests approval',
    (t) async {
      final panel = BusinessPanel.decode({
        'version': 1,
        'type': 'business_rows',
        'query': <String, Object?>{
          'table_id': 'book',
          'field_ids': ['sku', 'status', 'instant'],
        },
        'action': {'field_id': 'status', 'value': '已付款'},
      })!;
      final table = DataTableDef(
        id: 'book',
        name: '采购',
        createdAt: now,
        columns: [
          DataColumnDef(id: 'sku', name: '项目', type: 'text'),
          DataColumnDef(id: 'instant', name: '登记时间', type: 'datetime'),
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
            values: {
              '项目': '物品 $i',
              '状态': '未付款',
              if (i == 4 || i == 6) '登记时间': '2026-01-01T16:00:00.000Z',
            },
            updatedAt: now,
          ),
      ];
      (String, String)? selected;
      final paths = <String>[];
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
          appNavigationRequestsProvider.overrideWithValue(
            AppNavigationRequests()..attach(paths.add),
          ),
          businessPanelPageProvider.overrideWith(
            (_, key) async => (
              total: 7,
              ids: rows.skip(key.page * 5).take(5).map((r) => r.id).toList(),
            ),
          ),
        ],
      );
      final local = DateFormat('yyyy-MM-dd HH:mm')
          .format(DateTime.utc(2026, 1, 1, 16).toLocal());
      expect(find.text(local), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('open-business-table-book')));
      expect(paths, [AppRoutes.dataTable('book')]);
      expect(find.text('物品 4'), findsOneWidget);
      expect(find.text('物品 5'), findsNothing);
      await t.tap(find.bySemanticsLabel('下一页'));
      await t.pumpAndSettle();
      await t.tap(find.text('物品 6'));
      await t.pumpAndSettle();
      expect(selected, isNull);
      await t.tap(find.byKey(const ValueKey('open-business-row-r6')));
      expect(paths.last, AppRoutes.dataRow('book', 'r6'));
      expect(find.text(local), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('business-propose')));
      await t.pumpAndSettle();
      expect(selected, ('将「物品 6」的状态改为已付款。', 'r6'));
      expect(find.text(selected!.$1), findsOneWidget);
      expect(rows.last.values['状态'], '未付款');
      expect(t.takeException(), isNull);
    },
  );
}
