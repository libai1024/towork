import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/appearance_skin_provider.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/app/todo/daily_overview.dart';
import 'package:towork/app/todo/today_count_snapshot_provider.dart';
import 'package:towork/core/todo/daily_overview_panel.dart';
import 'package:towork/core/todo/daily_overview_timed_row.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/appearance_skin.dart';
import 'package:towork/main.dart';

final now = DateTime(2026, 9, 23, 12);
Todo task(
  String id,
  int? day, {
  String category = 'cat_stock_position',
  TodoStatus status = TodoStatus.pending,
}) => Todo(
  id: id,
  title: id,
  createdAt: now,
  categoryId: category,
  status: status,
  dueAt: day == null ? null : DateTime(2026, 9, day, 18),
);
final fixtures = [
  task('旧待办', 22),
  task('今天持仓', 23),
  task('今天交易', 23, category: 'cat_stock_plan'),
  task('明天持仓', 24),
  task('今天已完成', 23, status: TodoStatus.done),
  task('取消任务', 23, status: TodoStatus.cancelled),
  task('无截止', null),
];

Future<ProviderContainer> mount(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  List<Todo>? todos,
  bool winter = false,
  bool dark = true,
  DateTime Function()? clock,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (winter) ...[
          appPreferencesSnapshotProvider.overrideWith(
            (ref) =>
                AppPreferences(theme: dark ? 'dark' : 'light', language: 'zh'),
          ),
          appearanceSkinStoreProvider.overrideWithValue(const _WinterStore()),
        ],
        workspaceNowProvider.overrideWithValue(clock ?? () => now),
        todoListProvider.overrideWith(
          (ref) => TodoRepository(initial: todos ?? fixtures, clock: () => now),
        ),
      ],
      child: const ToWorkApp(),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(ToWorkApp)));
}

class _WinterStore implements AppearanceSkinStore {
  const _WinterStore();
  @override
  Future<AppearanceSkin> load() async => AppearanceSkin.winterPlush;
  @override
  Future<void> save(AppearanceSkin skin) async {}
}

void main() {
  test(
    'timed preview keeps explicit midnight and leaves undated tasks outside',
    () {
      final input = [
        task('零点待办', 23).copyWith(dueAt: DateTime(2026, 9, 23)),
        task('无时刻', null),
        task('第一条', 23),
        task('第二条', 23),
        task('第三条', 23),
      ];
      final result = splitDailyTimedPreview(input);
      expect(result.timed.map((t) => t.id), ['零点待办', '第一条']);
      expect(result.remaining.map((t) => t.id), ['无时刻', '第二条', '第三条']);
    },
  );

  testWidgets(
    'winter desktop timelines show real due times once and use the usual completion',
    (tester) async {
      final container = await mount(
        tester,
        size: const Size(1536, 1024),
        winter: true,
        todos: [
          task('零点待办', 23).copyWith(dueAt: DateTime(2026, 9, 23)),
          task('上午已逾期', 23).copyWith(dueAt: DateTime(2026, 9, 23, 10)),
          for (var i = 0; i < 3; i++)
            task('任务 $i', 23).copyWith(dueAt: DateTime(2026, 9, 23, 13 + i)),
          task('已完成', 23, status: TodoStatus.done),
          task('明天不显示', 24),
        ],
      );
      await tester.tap(find.byTooltip('打开今日总览'));
      await tester.pumpAndSettle();
      final timed = find.byType(DailyOverviewTimedRow);
      expect(timed, findsNWidgets(2));
      expect(find.textContaining('截止日期'), findsNWidgets(2));
      for (final title in ['零点待办', '上午已逾期', '任务 0', '任务 1', '任务 2']) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('明天不显示'), findsNothing);
      expect(find.text('00:00'), findsOneWidget);
      for (final heading in ['待处理', '已完成']) {
        expect(
          find.descendant(
            of: find.widgetWithText(SliverToBoxAdapter, heading),
            matching: find.text('1'),
          ),
          findsOneWidget,
          reason: heading,
        );
      }
      await tester.tap(find.bySemanticsLabel('完成待办：任务 0'));
      await tester.pumpAndSettle();
      expect(
        container.read(todoListProvider.notifier).byId('任务 0')!.status,
        TodoStatus.done,
      );
      expect(find.text('任务 0'), findsNothing);
      expect(timed, findsNWidgets(2)); // next real deadline fills the preview
      expect(find.bySemanticsLabel('已完成 2 项'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('day projection separates carryover, scopes children and excludes cancelled or undated', () {
    final today = DailyOverview.from(todos: fixtures, day: now, now: now);
    expect(today.overdue.map((t) => t.id), ['旧待办']);
    expect(today.pending.map((t) => t.id), ['今天持仓', '今天交易']);
    expect(today.total, 3);
    expect(today.progress, closeTo(1 / 3, .001));
    final tomorrow = DailyOverview.from(
      todos: fixtures,
      day: DateTime(2026, 9, 24),
      now: now,
    );
    expect(tomorrow.overdue, isEmpty);
    expect(tomorrow.pending.single.id, '明天持仓');
    final past = DailyOverview.from(
      todos: fixtures,
      day: DateTime(2026, 9, 22),
      now: now,
    );
    expect(past.overdue.single.id, '旧待办');
    expect(past.pending, isEmpty);
    final child = DailyOverview.from(
      todos: fixtures,
      day: now,
      now: now,
      categoryIds: {'cat_stock_plan'},
    );
    expect(child.overdue, isEmpty);
    expect(child.total, 1);
    expect(child.pending.single.id, '今天交易');
  });

  test('a deadline earlier today moves to overdue exactly once and still counts for the day', () {
    final morning = task('上午', 23).copyWith(dueAt: DateTime(2026, 9, 23, 9));
    final view = DailyOverview.from(
      todos: [...fixtures, morning],
      day: now,
      now: now,
    );
    expect(view.overdue.map((t) => t.id), ['旧待办', '上午']);
    expect(view.pending.map((t) => t.id), ['今天持仓', '今天交易']);
    expect(view.total, 4);
  });

  testWidgets('午夜当天任务发生更改，今日与统计始终来自同一次读取', (tester) async {
    var current = DateTime(2026, 9, 23, 23, 59, 59, 999);
    final scope = ProviderContainer(
      overrides: [
        workspaceNowProvider.overrideWithValue(() => current),
        todoListProvider.overrideWith((_) => TodoRepository(initial: fixtures)),
      ],
    );
    final daily = dailyOverviewProvider((day: null, categoryId: null));
    final subscription = scope.listen(daily, (_, _) {});
    expect(scope.read(daily).day, DateTime(2026, 9, 23));
    current = DateTime(2026, 9, 24, 0, 0, 0, 1);
    scope.invalidate(todoListProvider);
    expect(scope.read(daily).isToday, isTrue);
    expect(scope.read(daily).day, DateTime(2026, 9, 24));
    expect(scope.read(todayCountSnapshotProvider).remainingDueToday, 1);
    subscription.close();
    scope.dispose();
    await tester.pump(Duration.zero);
  });

  testWidgets('收起总览会释放所选日期，跨日重开回到当天', (tester) async {
    var current = now;
    final scope = await mount(tester, clock: () => current);
    Future<void> open() async {
      await tester.tap(find.byTooltip('打开今日总览'));
      await tester.pumpAndSettle();
    }

    await open();
    await tester.tap(find.byKey(const ValueKey('overview-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('24'));
    await tester.pumpAndSettle();
    expect(find.text('明天持仓'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DailyOverviewPanel, skipOffstage: false), findsNothing);
    expect(
      scope.exists(
        dailyOverviewProvider((day: DateTime(2026, 9, 24), categoryId: null)),
      ),
      isFalse,
    );
    final lifecycle = tester.binding.handleAppLifecycleStateChanged;
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.hidden);
    lifecycle(AppLifecycleState.paused);
    current = DateTime(2026, 9, 25, 8);
    lifecycle(AppLifecycleState.hidden);
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await open();
    expect(find.text('旧待办'), findsOneWidget);
    expect(find.text('明天持仓'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('right quarter mirrors reveal and back restores conversation', (
    tester,
  ) async {
    await mount(tester);
    await tester.dragFrom(const Offset(275, 350), const Offset(-260, 0));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const ValueKey('mobile-reveal-surface'))).left,
      0,
    );
    await tester.dragFrom(const Offset(310, 350), const Offset(-270, 0));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const ValueKey('mobile-reveal-surface'))).left,
      closeTo(-331.5, .1),
    );
    expect(find.byType(DailyOverviewPanel), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const ValueKey('mobile-reveal-surface'))).left,
      0,
    );
    await tester.tap(find.byTooltip('打开菜单'));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const ValueKey('mobile-reveal-surface'))).left,
      closeTo(331.5, .1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('category, date, completion and capture share repository state', (
    tester,
  ) async {
    final container = await mount(tester);
    await tester.tap(find.byTooltip('打开今日总览'));
    await tester.pumpAndSettle();
    final filter = find.byKey(const ValueKey('overview-filter'));
    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('overview-category-cat_stock_position')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('overview-category-cat_stock')));
    await tester.pumpAndSettle();
    expect(find.text('今天交易'), findsOneWidget);
    expect(find.bySemanticsLabel('已完成 1 项'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('完成待办：今天持仓'));
    await tester.pumpAndSettle();
    expect(
      container.read(todoListProvider.notifier).byId('今天持仓')!.status,
      TodoStatus.done,
    );
    expect(find.bySemanticsLabel('已完成 2 项'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('toast-action')));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('已完成 1 项'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('overview-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('24'));
    await tester.pumpAndSettle();
    expect(find.text('明天持仓'), findsOneWidget);
    expect(find.text('今天持仓'), findsNothing);
    expect(find.text('旧待办'), findsNothing);
    await tester.tap(find.byTooltip('新建待办'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('todo-create-title')),
      '日期分类继承',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('创建'));
    await tester.pumpAndSettle();
    final created = container
        .read(todoListProvider)
        .singleWhere((t) => t.title == '日期分类继承');
    expect(created.categoryId, 'cat_stock');
    expect(created.dueAt, DateTime(2026, 9, 24, 18));
    expect(find.text('日期分类继承'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('corner add stays reachable while the last task clears it', (
    tester,
  ) async {
    await mount(
      tester,
      size: const Size(320, 740),
      todos: [for (var i = 0; i < 40; i++) task('待办 $i', 23)],
    );
    tester.view.padding = const FakeViewPadding(bottom: 20);
    await tester.tap(find.byTooltip('打开今日总览'));
    await tester.pumpAndSettle();
    final add = find.byTooltip('新建待办');
    final panel = find.byType(DailyOverviewPanel);
    final button = tester.getRect(add);
    expect(button.size, const Size.square(52));
    expect(tester.getRect(panel).right - button.right, 12);
    expect(tester.getRect(panel).bottom - button.bottom, 30);
    expect(find.descendant(of: add, matching: find.byType(Text)), findsNothing);
    final list = find.byKey(
      ValueKey('overview-list-${DateUtils.dateOnly(now)}-null'),
    );
    final last = find.descendant(of: list, matching: find.text('待办 39'));
    await tester.dragUntilVisible(last, list, const Offset(0, -260));
    await tester.pumpAndSettle();
    expect(last.hitTestable(), findsOneWidget);
    expect(tester.getRect(last).bottom, lessThan(button.top));
    expect(tester.getRect(add), button);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('todo-create-title')), findsOneWidget);
  });

  testWidgets(
    'quick capture keeps the draft while choosing a calendar day above the keyboard',
    (tester) async {
      final container = await mount(tester, size: const Size(320, 740));
      await tester.tap(find.byTooltip('打开今日总览'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('新建待办'));
      await tester.pumpAndSettle();
      final draft = find.byKey(const ValueKey('todo-create-title'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.enterText(draft, '跟进预算');
      await tester.pumpAndSettle();
      final commit = find.byTooltip('创建');
      final dates = find.byTooltip('截止日期');
      expect(tester.getCenter(commit).dy, lessThan(tester.getCenter(draft).dy));
      expect(tester.getBottomLeft(dates).dy, lessThanOrEqualTo(740 - 280));
      await tester.tap(dates);
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择日期').hitTestable());
      await tester.pumpAndSettle();
      final day = find.bySemanticsLabel(RegExp('2026年9月26日')).last;
      await tester.ensureVisible(day);
      await tester.tap(day);
      await tester.pumpAndSettle();
      expect(find.text('9月26日 18:00'), findsOneWidget);
      expect(tester.widget<TextField>(draft).controller!.text, '跟进预算');
      await tester.tap(commit.hitTestable());
      await tester.pumpAndSettle();
      final saved = container
          .read(todoListProvider)
          .singleWhere((t) => t.title == '跟进预算');
      expect(saved.dueAt, DateTime(2026, 9, 26, 18));
      expect(draft, findsNothing);
    },
  );

  testWidgets('empty scope has one empty state and no empty sections', (
    tester,
  ) async {
    await mount(tester, todos: []);
    await tester.tap(find.byTooltip('打开今日总览'));
    await tester.pumpAndSettle();
    final panel = find.byType(DailyOverviewPanel);
    expect(
      find.descendant(of: panel, matching: find.text('暂无待办')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: panel, matching: find.text('待处理')),
      findsNothing,
    );
    expect(
      find.descendant(of: panel, matching: find.text('已完成')),
      findsNothing,
    );
  });

  testWidgets(
    'large type wraps the deadline and keeps completed tasks reachable',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(tester, size: const Size(320, 740));
      await tester.tap(find.byTooltip('打开今日总览'));
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('overview-task-今天持仓'));
      final time = find.descendant(of: row, matching: find.text('18:00'));
      expect(
        tester.getTopLeft(time).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('今天持仓')).dy),
      );
      await tester.ensureVisible(find.bySemanticsLabel('已完成 1 项'));
      await tester.tap(find.bySemanticsLabel('已完成 1 项'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('今天已完成'));
      expect(find.text('今天已完成').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'light Winter shares the desktop agenda and stays usable with large text',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(
        tester,
        size: const Size(1040, 720),
        winter: true,
        dark: false,
      );
      await tester.tap(find.byTooltip('打开今日总览'));
      await tester.pumpAndSettle();
      expect(find.byType(DailyOverviewTimedRow), findsNWidgets(2));
      final panel = find.byType(DailyOverviewPanel);
      expect(tester.getRect(panel).right, lessThanOrEqualTo(1040));
      expect(find.byTooltip('新建待办').hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.bySemanticsLabel('已完成 1 项'));
      expect(find.bySemanticsLabel('已完成 1 项').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('narrow phone calendar and constrained desktop fit', (
    tester,
  ) async {
    await mount(tester, size: const Size(320, 740));
    await tester.tap(find.byTooltip('打开今日总览'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('overview-date')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('回到今天'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(920, 800);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('打开今日总览'));
    await tester.pumpAndSettle();
    expect(find.byType(DailyOverviewPanel), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
