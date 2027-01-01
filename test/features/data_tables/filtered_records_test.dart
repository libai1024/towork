import 'dart:async';

import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/business_row_search_provider.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/core/widgets/app_pressable.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/repositories/data_table_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/features/data_tables/data_table_detail_page.dart';
import 'package:towork/theme/app_theme.dart';

class _Session extends Fake implements LocalWorkspaceSession {}

typedef _Json = Map<String, Object?>;

class _Search extends Fake implements BusinessRowSearch {
  final calls = <_Json>[];
  final pending = <Completer<_Json>>[];

  @override
  Future<_Json> rows(_Json args, {int? displayPage, bool recentFirst = false}) {
    calls.add({...args, 'recent': recentFirst});
    final response = Completer<_Json>();
    pending.add(response);
    return response.future;
  }

  void result(String? title, {String? next, String? rowId}) {
    pending.last.complete({
      'items': [
        if (title != null)
          {
            'id': rowId ?? 'id_$title',
            'values': {'name': title},
          },
      ],
      'total': title == null ? 0 : 1,
      'next_page_token': next,
    });
  }

  void fail() => pending.last.completeError(
    const WorkspaceFailure(WorkspaceFailureCode.storageUnavailable),
  );
}

Finder _action(String label) => find.byWidgetPredicate(
  (w) => w is AppPressable && w.semanticLabel == label,
);

Future<DataTableRepository> _open(WidgetTester tester, _Search? search) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(AppToast.dismiss);

  final now = DateTime(2026, 12, 28);
  final repo = DataTableRepository(
    initial: DataTableBundle(
      tables: [
        DataTableDef(
          id: 'table',
          name: '项目',
          createdAt: now,
          columns: [DataColumnDef(id: 'name', name: '名称', type: 'text')],
        ),
      ],
      rows: [
        DataRow(
          id: 'entry',
          tableId: 'table',
          updatedAt: now,
          values: const {'名称': '示例记录'},
        ),
      ],
      logs: [],
    ),
    clock: () => now,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dataTableProvider.overrideWith((ref) => repo),
        if (search != null) ...[
          localWorkspaceSessionProvider.overrideWith((ref) => _Session()),
          businessRowSearchProvider.overrideWith((ref) async => search),
        ],
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const DataTableDetailPage(tableId: 'table'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

Future<void> _transition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 360));
  await tester.pump();
}

Future<void> _filter(WidgetTester tester) async {
  await tester.tap(_action('筛选'));
  await _transition(tester);
  await tester.tap(find.text('添加条件'));
  await _transition(tester);
  await tester.enterText(find.byType(TextField).last, '示例');
  await tester.pump();
  await tester.tap(find.text('应用筛选'));
  await _transition(tester);
}

void main() {
  testWidgets('筛选结果按记录 ID 找到当前行，长按仍可查看变更历史', (tester) async {
    final search = _Search();
    await _open(tester, search);
    await _filter(tester);
    search.result('示例记录', rowId: 'entry');
    await tester.pumpAndSettle();
    await tester.longPress(find.text('示例记录'));
    await tester.pumpAndSettle();
    expect(find.text('复制此行'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    await tester.tap(find.text('变更历史'));
    await tester.pumpAndSettle();
    expect(find.text('变更历史'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('示例记录'), findsOneWidget);
  });

  testWidgets(
    'a pasted query over the SQL limit can be cleared while loading',
    (tester) async {
      final search = _Search();
      await _open(tester, search);
      await _filter(tester);
      await tester.enterText(find.byType(TextField), '文' * 201);
      await tester.pump();
      search.result('旧记录');
      await tester.pumpAndSettle();
      expect(search.calls, hasLength(1));
      expect(find.text('请缩短搜索关键词'), findsOneWidget);
      expect(find.text('旧记录'), findsNothing);
      await tester.tap(_action('清除搜索').first);
      await tester.pump();
      expect(search.calls.last, isNot(contains('query')));
      expect(search.calls, hasLength(2));
      search.result('新记录');
      await tester.pumpAndSettle();
      expect(find.text('新记录'), findsOneWidget);
    },
  );

  testWidgets('empty source and search states clear one constraint at a time', (
    tester,
  ) async {
    await _open(tester, null);
    await tester.tap(_action('来源'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 写入的'));
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的记录'), findsOneWidget);
    expect(find.text('没有找到「」'), findsNothing);

    await tester.enterText(find.byType(TextField), 'NoMatch');
    await tester.pumpAndSettle();
    expect(find.text('没有找到「NoMatch」'), findsOneWidget);
    await tester.tap(find.text('清除搜索'));
    await tester.pumpAndSettle();
    expect(find.text('示例记录'), findsNothing);
    await tester.tap(find.text('清除筛选'));
    await tester.pumpAndSettle();
    expect(find.text('示例记录'), findsOneWidget);
  });

  testWidgets(
    'rapid queries coalesce and clearing a word keeps SQL constraints',
    (tester) async {
      final search = _Search();
      await _open(tester, search);
      await _filter(tester);
      expect(search.calls, hasLength(1));
      expect(search.calls.single['recent'], isTrue);
      for (final word in ['A', 'AB', 'ABcd']) {
        await tester.enterText(find.byType(TextField), word);
        await tester.pump();
      }
      expect(search.calls, hasLength(1));
      search.result('过期结果');
      await tester.pump();
      expect(search.calls, hasLength(2));
      expect(search.calls.last['query'], 'ABcd');
      expect(find.text('过期结果'), findsNothing);
      search.result(null);
      await tester.pumpAndSettle();
      expect(find.text('没有找到「ABcd」'), findsOneWidget);
      await tester.tap(find.text('清除搜索'));
      await tester.pump();
      expect(search.calls, hasLength(3));
      expect(search.calls.last, isNot(contains('query')));
      expect(search.calls.last['filters'], search.calls.first['filters']);
      search.result('最新结果');
      await tester.pumpAndSettle();
      expect(find.text('最新结果'), findsOneWidget);
    },
  );

  testWidgets('sort and same-size data edits supersede an in-flight page', (
    tester,
  ) async {
    final search = _Search();
    final repo = await _open(tester, search);
    await _filter(tester);
    search.result('第一项', next: 'more');
    await tester.pumpAndSettle();
    await tester.tap(find.text('加载更多'));
    await tester.pump();
    expect(search.calls.last['page_token'], 'more');
    await tester.tap(_action('排序'));
    await _transition(tester);
    await tester.tap(find.text('首字段 Z → A'));
    await _transition(tester);
    expect(find.text('第一项'), findsNothing);
    search.pending.last.complete({'error': 'cursor_stale'});
    await tester.pump();
    expect(search.calls, hasLength(3));
    expect(search.calls.last, containsPair('sort_field_id', 'name'));
    expect(search.calls.last, containsPair('sort_desc', true));
    expect(search.calls.last['recent'], isFalse);
    expect(search.calls.last, isNot(contains('page_token')));
    // Same row count, version and timestamp. Only the cell changes.
    repo.updateCell('entry', '名称', '修改');
    await tester.pump();
    search.fail();
    await tester.pump();
    expect(search.calls, hasLength(4));
    expect(find.text('重试'), findsNothing);
    search.result('新数据');
    await tester.pumpAndSettle();
    expect(find.text('新数据'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stale cursor restarts once, retry keeps the requested page', (
    tester,
  ) async {
    final search = _Search();
    await _open(tester, search);
    await _filter(tester);
    search.result('旧记录', next: 'more');
    await tester.pumpAndSettle();
    await tester.tap(find.text('加载更多'));
    await tester.pump();
    search.fail();
    await tester.pumpAndSettle();
    expect(find.text('旧记录'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(search.calls.last['page_token'], 'more');
    search.pending.last.complete({'error': 'cursor_stale'});
    await tester.pump();
    expect(search.calls.last, isNot(contains('page_token')));
    expect(search.calls, hasLength(4));
    search.result('新记录');
    await tester.pumpAndSettle();
    expect(find.text('旧记录'), findsNothing);
    expect(find.text('新记录'), findsOneWidget);
  });

  testWidgets('clear in flight, reapply, retry and dispose ignore old errors', (
    tester,
  ) async {
    final search = _Search();
    await _open(tester, search);
    await _filter(tester);
    await tester.tap(_action('筛选'));
    await _transition(tester);
    await tester.tap(find.text('清除筛选'));
    await _transition(tester);
    expect(find.text('示例记录'), findsOneWidget);
    await _filter(tester);
    expect(search.calls, hasLength(2));
    search.pending.first.completeError(
      const WorkspaceFailure(WorkspaceFailureCode.validation),
    );
    await tester.pump();
    expect(find.textContaining('格式'), findsNothing);
    search.fail();
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的记录'), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(search.calls, hasLength(3));
    await tester.pumpWidget(const SizedBox.shrink());
    search.fail();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
