import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/core/widgets/app_pressable.dart';
import 'package:towork/features/categories/categories_page.dart';
import 'package:towork/features/categories/widgets/category_row.dart';
import 'package:towork/main.dart';
import 'package:towork/theme/app_theme.dart';

Future<CategoryStore> start(WidgetTester tester, {bool sidebar = false}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: sidebar
          ? const ToWorkApp()
          : MaterialApp(theme: AppTheme.light, home: const CategoriesPage()),
    ),
  );
  await tester.pumpAndSettle();
  if (sidebar) {
    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();
  }
  final sort = find.byTooltip(sidebar ? '分类排序' : '排序分类');
  final repo = ProviderScope.containerOf(
    tester.element(sort),
    listen: false,
  ).read(categoryListProvider.notifier);
  await tester.tap(sort);
  await tester.pumpAndSettle();
  return repo;
}

Finder handle(String name) => find.bySemanticsLabel('移动「$name」');
Finder button(String name) => find.byWidgetPredicate(
  (w) => w is AppPressable && w.semanticLabel == '移动「$name」',
);
Future<void> alt(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('窄屏双倍字号的子分类将统计换行，保留完整菜单触控区域', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          categoryStatsProvider.overrideWith(
            (ref, id) => const CategoryStats(open: 12000, done: 8000),
          ),
        ],
        child: MaterialApp(theme: AppTheme.light, home: const CategoriesPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('展开子分类').first);
    await tester.pumpAndSettle();
    final action = find.bySemanticsLabel('交易计划 更多操作');
    expect(tester.getSize(action).shortestSide, greaterThanOrEqualTo(44));
    expect(tester.getSize(find.text('交易计划')).width, greaterThan(80));
    expect(tester.takeException(), isNull);
  });
  for (final sidebar in [false, true]) {
    final surface = sidebar ? '侧栏' : '分类管理';
    testWidgets('$surface 排序时可展开子级，点按、键盘与读屏共用同一顺序', (tester) async {
      final repo = await start(tester, sidebar: sidebar);
      await tester.tap(
        sidebar
            ? find.byTooltip('展开炒股子分类')
            : find.bySemanticsLabel('展开子分类').first,
      );
      await tester.pumpAndSettle();
      final item = handle('持仓');
      expect(tester.getSize(item).shortestSide, greaterThanOrEqualTo(44));
      final node = tester.getSemantics(item);
      expect(node.value, '第 1 项，共 2 项');
      final actions = node.getSemanticsData().customSemanticsActionIds!;
      final commands = {
        for (final id in actions)
          CustomSemanticsAction.getAction(id)!.label: id,
      };
      expect(commands.keys, unorderedEquals(['下移', '提升为一级分类']));
      node.owner!.performAction(
        node.id,
        SemanticsAction.customAction,
        commands['下移'],
      );
      await tester.pumpAndSettle();
      expect(repo.childrenOf('cat_stock').last.name, '持仓');
      expect(tester.getSemantics(item).value, '第 2 项，共 2 项');
      final focus = tester.widget<AppPressable>(button('持仓')).focusNode!;
      expect(focus.hasPrimaryFocus, isTrue);
      await alt(tester, LogicalKeyboardKey.arrowUp);
      expect(repo.childrenOf('cat_stock').first.name, '持仓');
      expect(focus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('下移'), findsOneWidget);
      expect(find.text('归属到炒股'), findsNothing);
      await tester.tap(find.text('归属到档案馆'));
      await tester.pumpAndSettle();
      expect(repo.childrenOf('cat_archive').last.name, '持仓');
      expect(item, findsOneWidget);
      expect(focus.hasPrimaryFocus, isTrue);
      await tester.tap(item);
      await tester.pumpAndSettle();
      await tester.tap(find.text('提升为一级分类'));
      await tester.pumpAndSettle();
      expect(repo.roots.last.name, '持仓');
      expect(focus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(handle('持仓'), findsNothing);
      expect(find.byTooltip(sidebar ? '分类排序' : '排序分类'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('侧栏收起分类组时退出排序', (tester) async {
    await start(tester, sidebar: true);
    for (final label in ['收起分类', '展开分类']) {
      await tester.tap(find.bySemanticsLabel(label));
      await tester.pumpAndSettle();
    }
    expect(find.byTooltip('分类排序'), findsOneWidget);
    expect(handle('炒股'), findsNothing);
  });
  testWidgets('含子分类的一级分类不可降级，菜单打开时的过期选择不改顺序', (tester) async {
    final repo = await start(tester);
    await tester.tap(find.text('炒股'));
    await tester.pumpAndSettle();
    expect(find.text('归属到档案馆'), findsNothing);
    expect(find.text('提升为一级分类'), findsNothing);
    expect(repo.moveWithinSiblings('cat_stock', 1), isTrue);
    await tester.pump();
    await tester.tap(find.text('下移'));
    await tester.pumpAndSettle();
    expect(repo.roots[1].name, '炒股');
  });

  testWidgets('向下拖至第二项底部只移动一格', (tester) async {
    final repo = await start(tester);
    final from = tester.getCenter(handle('炒股'));
    final second = tester.getRect(find.byType(CategoryRow).at(1));
    final gesture = await tester.startGesture(from);
    await gesture.moveBy(const Offset(0, 23));
    await tester.pump();
    await gesture.moveTo(Offset(from.dx, second.bottom - 5));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(repo.roots.map((r) => r.name), ['档案馆', '炒股', '家庭', '工作']);
    expect(tester.takeException(), isNull);
  });
}
