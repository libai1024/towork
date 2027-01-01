import 'package:fl_chart/fl_chart.dart' show LineChart;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/domain/models/models.dart' hide DataRow;
import 'package:towork/features/visualization/viz_stats.dart';
import 'package:towork/features/visualization/widgets/distribution_card.dart';
import 'package:towork/features/visualization/widgets/heatmap_card.dart';
import 'package:towork/features/visualization/widgets/trend_card.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

final _now = DateTime(2027, 2, 12, 13, 30);
final _categories = [
  for (var i = 1; i <= 6; i++)
    Category(
      id: 'group$i',
      name: '研究课题与试验设计 $i',
      colorValue: Colors.primaries[i].toARGB32(),
    ),
];
final _todos = [
  for (var i = 1; i <= 65; i++)
    Todo(
      id: 'week$i',
      title: '任务 $i',
      categoryId: _categories[i % _categories.length].id,
      createdAt: dayOnly(_now, offset: -i),
      dueAt: dayOnly(_now, offset: -i + 1),
      status: i.isEven ? TodoStatus.done : TodoStatus.pending,
      completedAt: i.isEven ? dayOnly(_now, offset: -i + 1) : null,
    ),
];

Future<BuildContext> _mount(
  WidgetTester tester,
  String language,
  Widget card,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 620);
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [workspaceNowProvider.overrideWithValue(() => _now)],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: appLocalizationDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale(language),
        home: Scaffold(
          body: ListView(padding: const EdgeInsets.all(16), children: [card]),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.element(find.byType(card.runtimeType));
}

void main() {
  for (final lang in ['zh', 'en', 'ja']) {
    testWidgets('the week selector and rate fit a narrow $lang chart at 2x', (
      tester,
    ) async {
      final context = await _mount(
        tester,
        lang,
        TrendCard(todos: _todos, now: _now),
      );
      expect(tester.takeException(), isNull);
      for (final period in [4, 12, 8]) {
        await tester.tap(
          find
              .bySemanticsLabel(
                RegExp(RegExp.escape(context.strings.weeks(period))),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final chart = tester.getRect(find.byType(LineChart));
        final ticks = find.byWidgetPredicate(
          (w) => w is Text && RegExp(r'^W\d+$').hasMatch(w.data ?? ''),
        );
        expect(ticks.evaluate().length, greaterThanOrEqualTo(2));
        Rect? previous;
        for (var i = 0; i < ticks.evaluate().length; i++) {
          final rect = tester.getRect(ticks.at(i));
          expect(rect.bottom, lessThanOrEqualTo(chart.bottom + 1));
          expect(rect.right, lessThanOrEqualTo(chart.right + 1));
          if (previous != null) {
            expect(previous.right, lessThanOrEqualTo(rect.left));
          }
          previous = rect;
        }
        final expected = WeeklyTrend.from(_todos, period, now: _now);
        expect(
          find.text(
            context.strings.trendCompletion(
              expected.rate.value!.round(),
              expected.rate.numerator,
              expected.rate.denominator,
            ),
          ),
          findsOneWidget,
        );
      }
    });

    testWidgets('undated tasks show a dash without a delta in $lang', (
      tester,
    ) async {
      final context = await _mount(
        tester,
        lang,
        TrendCard(
          todos: [for (final todo in _todos) todo.copyWith(dueAt: null)],
          now: _now,
        ),
      );
      expect(find.text(context.strings.trendNoRate), findsOneWidget);
      expect(context.strings.trendNoRate, contains('—'));
      expect(find.text(context.strings.trendUnchanged), findsNothing);
      expect(tester.takeException(), isNull);
    });
    testWidgets('category distribution fits a narrow $lang chart at 2x', (
      tester,
    ) async {
      String? chosen;
      final context = await _mount(
        tester,
        lang,
        DistributionCard(
          slices: distributionSlices(_todos, _categories, now: _now),
          onIsolate: (id) => chosen = id,
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.bySemanticsLabel(context.strings.barChart));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final label = find.text(_categories.last.name).last;
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      await tester.tap(label);
      await tester.pumpAndSettle();
      expect(chosen, _categories.last.id);
      expect(tester.takeException(), isNull);
    });

    testWidgets('heatmap and metrics fit a narrow $lang chart at 2x', (
      tester,
    ) async {
      final context = await _mount(
        tester,
        lang,
        HeatmapCard(todos: _todos, dataRows: const []),
      );
      expect(tester.takeException(), isNull);
      final l = context.strings;
      await tester.tap(find.text(l.method(l.complete)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final rows = find.text(l.recordsAdded);
      await tester.ensureVisible(rows);
      await tester.pumpAndSettle();
      await tester.tap(rows);
      await tester.pumpAndSettle();
      expect(find.text(l.method(l.data)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
