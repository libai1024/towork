import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/data/repositories/data_table_repository.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/features/data_tables/widgets/row_detail_page.dart';
import 'package:towork/features/visualization/viz_stats.dart';
import 'package:towork/features/visualization/widgets/heatmap_card.dart';
import 'package:towork/features/visualization/widgets/viz_day_sheet.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

final _now = DateTime(2030, 11, 4, 13, 30);
Todo _task(String id, DateTime done) => Todo(
  id: id,
  title: id,
  createdAt: dayOnly(done, offset: -2),
  status: TodoStatus.done,
  completedAt: done.toUtc(),
);

Future<BuildContext> _mount(
  WidgetTester tester, {
  List<Todo> tasks = const [],
  List<DataRow> rows = const [],
  DateTime Function()? now,
  String lang = 'zh',
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 660);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final tables = DataTableBundle(
    tables: [
      DataTableDef(
        id: 't',
        name: '项目支出记录表',
        createdAt: _now,
        columns: [
          DataColumnDef(name: '名称', type: 'text'),
          DataColumnDef(name: '金额', type: 'text'),
        ],
      ),
    ],
    rows: rows,
    logs: const [],
  );
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Consumer(
                builder: (_, ref, _) => HeatmapCard(
                  todos: ref
                      .watch(todoListProvider)
                      .where((t) => t.id != 'hidden')
                      .toList(),
                  dataRows: ref
                      .watch(dataTableProvider)
                      .rows
                      .where((r) => r.id != 'hidden')
                      .toList(),
                ),
              ),
            ],
          ),
        ),
      ),
      GoRoute(
        path: '/data-tables/:tableId/rows/:rowId',
        builder: (_, state) => RowDetailPage(
          tableId: state.pathParameters['tableId']!,
          rowId: state.pathParameters['rowId']!,
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        workspaceNowProvider.overrideWithValue(now ?? () => _now),
        todoListProvider.overrideWith((ref) => TodoRepository(initial: tasks)),
        dataTableProvider.overrideWith(
          (ref) => DataTableRepository(initial: tables),
        ),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        localizationsDelegates: appLocalizationDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale(lang),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.element(find.byType(HeatmapCard));
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('heatmap, trend and day details use the same clock and filter', (
    tester,
  ) async {
    final first = dayOnly(mondayOf(_now), offset: -51 * 7);
    final tasks = [
      _task('before', dayOnly(first, offset: -1)),
      _task('first', first),
      _task('now', _now),
      _task('later', _now.add(const Duration(minutes: 3))),
      _task('hidden', _now),
    ];
    final context = await _mount(tester, tasks: tasks);
    final l = context.strings;
    expect(
      find.text(l.yearBuild(2, HeatMetric.completed.unitFor(2))),
      findsOneWidget,
    );
    final grid = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.size.width > 500,
    );
    final rect = tester.getRect(grid);
    await tester.tapAt(Offset(rect.right - 6, rect.bottom - 6));
    await tester.pumpAndSettle();
    expect(find.byType(VizDaySheet), findsNothing);
    await tester.tapAt(Offset(rect.right - 6, rect.bottom - 6 - 6 * 12));
    await tester.pumpAndSettle();
    expect(find.byType(VizDaySheet), findsOneWidget);
    expect(find.text('now'), findsOneWidget);
    for (final id in ['before', 'first', 'later', 'hidden']) {
      expect(find.text(id), findsNothing);
    }
  });

  testWidgets(
    'scrolling from newest to oldest keeps weekday labels fixed and selects the correct day',
    (tester) async {
      final first = dayOnly(mondayOf(_now), offset: -7 * 51);
      final sunday = dayOnly(_now, offset: -1);
      await _mount(
        tester,
        tasks: [_task('oldest', first), _task('DST Sunday', sunday)],
      );
      final grid = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.size.width > 500,
      );
      final rect = tester.getRect(grid);
      final label = find.text('一');
      final initialLabel = tester.getTopLeft(label);
      await tester.tapAt(Offset(rect.right - 18, rect.bottom - 7));
      await tester.pumpAndSettle();
      expect(find.text('DST Sunday'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.dragFrom(
        Offset(rect.right - 180, rect.bottom - 42),
        const Offset(660, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(label), initialLabel);
      final start = tester.getRect(grid);
      expect(start.left, greaterThan(0));
      await tester.tapAt(Offset(start.left + 6, start.bottom - 7 - 6 * 12));
      await tester.pumpAndSettle();
      expect(find.text('oldest'), findsOneWidget);
      expect(find.text('DST Sunday'), findsNothing);
    },
  );

  testWidgets('clock rolls the 52 week window over at local Monday midnight', (
    tester,
  ) async {
    var instant = dayOnly(_now).subtract(const Duration(seconds: 1));
    final sunday = instant;
    final tasks = [
      _task('drops', dayOnly(mondayOf(instant), offset: -51 * 7)),
      _task('Sunday', sunday),
      _task('Monday', dayOnly(_now)),
      _task('Monday2', dayOnly(_now)),
    ];
    final context = await _mount(tester, tasks: tasks, now: () => instant);
    final l = context.strings;
    expect(
      find.text(l.yearBuild(2, HeatMetric.completed.unitFor(2))),
      findsOneWidget,
    );
    instant = dayOnly(_now);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(
      find.text(l.yearBuild(3, HeatMetric.completed.unitFor(3))),
      findsOneWidget,
    );
  });

  for (final lang in ['zh', 'en', 'ja']) {
    testWidgets(
      'daily activity list at 2x preserves filters and row creation in $lang',
      (tester) async {
        final created = DateTime(2030, 11, 3, 23, 57);
        final rows = [
          for (final id in ['visible', 'hidden'])
            DataRow(
              id: id,
              tableId: 't',
              values: {'金额': '99', '名称': id},
              createdAt: created.toUtc(),
              updatedAt: _now.toUtc(),
            ),
        ];
        final context = await _mount(tester, lang: lang, scale: 2, rows: rows);
        final l = context.strings;
        await _tap(tester, find.text(l.method(l.complete)));
        await _tap(tester, find.text(l.recordsAdded));
        final total = find.text(l.yearBuild(1, HeatMetric.dataRows.unitFor(1)));
        expect(total, findsOneWidget);
        await _tap(tester, total);
        final date = MaterialLocalizations.of(context)
            .formatMediumDate(created);
        expect(find.text(date), findsOneWidget);
        await _tap(tester, find.text(date));
        expect(find.text('visible'), findsOneWidget);
        expect(find.text('hidden'), findsNothing);
        expect(
          find.textContaining(TimeOfDay.fromDateTime(created).format(context)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await _tap(tester, find.text('visible'));
        final page = tester.widget<RowDetailPage>(find.byType(RowDetailPage));
        expect((page.tableId, page.rowId), ('t', 'visible'));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text(l.method(l.data)), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
