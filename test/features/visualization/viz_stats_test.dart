import 'package:flutter_test/flutter_test.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/features/visualization/viz_stats.dart';

Todo _todo(
  String id,
  DateTime created, {
  DateTime? done,
  bool cancelled = false,
}) => Todo(
  id: id,
  title: id,
  createdAt: created.toUtc(),
  status: cancelled
      ? TodoStatus.cancelled
      : done == null
      ? TodoStatus.pending
      : TodoStatus.done,
  completedAt: done?.toUtc(),
);

void main() {
  test('the heatmap can stop at the same instant as the trend', () {
    final now = DateTime(2027, 3, 15, 8);
    final later = now.add(const Duration(minutes: 1));
    final atCutoff = _todo('closed', now, done: now);
    final future = _todo('upcoming', later, done: later);
    for (final metric in [HeatMetric.created, HeatMetric.completed]) {
      expect(
        heatmapCounts(
          todos: [atCutoff, future],
          metric: metric,
          dataRows: const [],
          through: now,
        ),
        {dayOnly(now): 1},
      );
    }
  });

  test('row activity reflects creation, including across later edits', () {
    final before = DateTime(2027, 3, 13, 23, 59);
    final edited = DataRow(
      id: 'r',
      tableId: 't',
      values: const {},
      updatedAt: before.toUtc(),
    ).copyWith(updatedAt: DateTime(2027, 3, 15).toUtc());
    expect(
      heatmapCounts(
        todos: const [],
        metric: HeatMetric.dataRows,
        dataRows: [edited],
      ),
      {dayOnly(before): 1},
    );
  });

  test('a cancelled item with an old completion is not a completed item', () {
    final now = DateTime(2027, 3, 14, 9, 30);
    expect(
      heatmapCounts(
        todos: [
          _todo('cancelled', now, done: now, cancelled: true),
          _todo('done', now, done: now),
        ],
        metric: HeatMetric.completed,
        dataRows: const [],
      ),
      {dayOnly(now): 1},
    );
  });
  for (final (now, weeks) in [
    (DateTime(2027, 1, 4, 8), 4),
    (DateTime(2027, 3, 15, 0, 30), 8),
    (DateTime(2027, 11, 8, 0, 30), 12),
  ]) {
    test('weekly buckets preserve local midnight around $now', () {
      final start = dayOnly(mondayOf(now), offset: -7 * (weeks - 1));
      final data = WeeklyTrend.from(
        [
          for (var i = 0; i < weeks; i++)
            _todo(
              'item$i',
              dayOnly(start, offset: i * 7),
              done: i == weeks - 1
                  ? now
                  : dayOnly(
                      start,
                      offset: (i + 1) * 7,
                    ).subtract(const Duration(microseconds: 1)),
            ),
          _todo('not yet', now.add(const Duration(microseconds: 1))),
        ],
        weeks,
        now: now.toUtc(),
      );
      expect(data.spanDays, (weeks - 1) * 7);
      for (final (index, week) in data.points.indexed) {
        expect(week.monday, dayOnly(start, offset: 7 * index));
        expect((week.created, week.completed), (1, 1));
      }
      expect((data.current.created, data.current.completed), (weeks, weeks));
      expect(data.rate.value, 100);
      expect(data.previousRate.value, isNull);
      expect(data.changePoints, isNull);
    });
  }

  test('clearing old work cannot yield a rate over 100 percent', () {
    final today = DateTime(2027, 1, 4, 15, 40);
    final start = dayOnly(today, offset: -21);
    final prior = dayOnly(start, offset: -28);
    final stats = WeeklyTrend.from(
      [
        _todo('closed this period', prior, done: start),
        _todo('closed previously', prior, done: dayOnly(start, offset: -1)),
        _todo('carried open', prior),
        _todo('completed today', start, done: today),
        _todo('cancelled', prior, cancelled: true, done: start),
      ],
      4,
      now: today,
    );
    expect(stats.current.created, 1);
    expect(stats.current.completed, 2);
    expect(stats.rate.numerator, 2);
    expect(stats.rate.denominator, 3);
    expect(stats.rate.value, closeTo(66.666, 0.001));
    expect(stats.previousRate.value, 50);
    expect(stats.changePoints, 17);
  });

  test('absent denominators stay unknown and real zero remains measurable', () {
    final now = DateTime(2027, 4, 5, 12);
    final empty = WeeklyTrend.from([], 4, now: now);
    expect(empty.rate.value, isNull);
    expect(empty.changePoints, isNull);
    final open = WeeklyTrend.from([_todo('new', now)], 4, now: now);
    expect(open.rate.value, 0);
    expect(open.previousRate.value, isNull);
    expect(open.changePoints, isNull);
    expect(() => WeeklyTrend.from([], 0, now: now), throwsArgumentError);
  });

  test(
    'the preceding eight weeks do not contain seven of the current weeks',
    () {
      final now = DateTime(2026, 12, 21, 10);
      final monday = mondayOf(now);
      final current = dayOnly(monday, offset: -7 * 7);
      final previous = dayOnly(current, offset: -7 * 8);
      final records = [
        _todo('older', previous.subtract(const Duration(microseconds: 1))),
        _todo(
          'prior',
          previous,
          done: current.subtract(const Duration(microseconds: 1)),
        ),
        _todo('current', current),
        _todo('current2', dayOnly(current, offset: 6)),
      ];
      final series = WeeklyTrend.from(records, 8, now: now);
      final prior = series.previous;
      expect(series.points, hasLength(8));
      expect(series.current.monday, current);
      expect(series.current.created, 2);
      expect(series.current.completed, 0);
      expect(prior.monday, previous);
      expect(prior.created, 1);
      expect(prior.completed, 1);
    },
  );

  test(
    'ninety days includes today once, excluding tomorrow and day minus ninety',
    () {
      final now = DateTime(2027, 3, 16, 15);
      final slices = distributionSlices(
        [
          _todo('too early', dayOnly(now, offset: -90)),
          _todo('oldest included', dayOnly(now, offset: -89)),
          _todo('latest', now),
          _todo('tomorrow', dayOnly(now, offset: 1)),
        ],
        const [],
        now: now,
      );
      expect(slices.single.total, 2);
    },
  );
}
