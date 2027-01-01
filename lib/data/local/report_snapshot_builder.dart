import 'package:timezone/timezone.dart' as tz;

import '../../domain/recurrence/recurrence_schedule.dart';
import '../../domain/recurrence/routine_policy.dart';
import '../../domain/models/todo.dart';
import '../../domain/reports/todo_period.dart';
import '../../domain/reports/report_documents.dart';
import '../../domain/workspace/workspace_commands.dart';

/// Builds the frozen metrics of one report period from a committed workspace
/// snapshot. Window checks are UTC instant comparisons on [startAt, endAt).
///
/// Each category receives exactly the events counted by the period totals.
class ReportSnapshotBuilder {
  const ReportSnapshotBuilder._();

  static DateTime? _parse(Object? value) =>
      value == null ? null : DateTime.parse(value as String);

  static ReportMetrics build({
    required WorkspaceSnapshot snapshot,
    required String nickname,
    required int startAt,
    required int endAt,
    required int previousStartAt,
    required Iterable<String> categoryIds,
    String timezone = 'UTC',
    int dataRowsTotal = 0,
    int dataRowsCreated = 0,
  }) {
    final core = TodoPeriod(startAt: startAt, endAt: endAt);
    final previous = TodoPeriod(startAt: previousStartAt, endAt: startAt);
    final byCategoryRaw = <String, (int created, int completed)>{};
    final location = RecurrenceTimeZones.location(timezone);
    DateTime local(int at) =>
        tz.TZDateTime.fromMicrosecondsSinceEpoch(location, at);
    final weeks = <(String, int)>[];
    for (var at = startAt; at < endAt;) {
      final day = local(at);
      final next = tz.TZDateTime(
        location,
        day.year,
        day.month,
        day.day + 8 - day.weekday,
      ).microsecondsSinceEpoch;
      final until = next < endAt ? next : endAt;
      if (until <= at) throw const FormatException('Invalid calendar boundary');
      final last = local(until - 1);
      weeks.add(('${day.month}/${day.day}–${last.month}/${last.day}', until));
      at = until;
    }
    // Allocate only events already accepted by the period. A backfilled
    // completion may predate the week in which the task was actually entered.
    final createdByWeek = List.filled(weeks.length, 0);
    final completedByWeek = List.filled(weeks.length, 0);
    int bucket(DateTime event) =>
        weeks.indexWhere((w) => event.microsecondsSinceEpoch < w.$2);
    final monthly = <String, (String, TodoPeriod)>{};
    final carry = <ReportCarry>[];
    final scope = categoryIds.toSet();
    for (final todo in snapshot.todos) {
      if (isExcludedOrPausedTodoEntity(snapshot, todo)) continue;
      final data = todo.data;
      final events = TodoEvents(
        createdAt: todo.createdAt,
        status: TodoStatus.values.byName(data['status']! as String),
        completedAt: _parse(data['completed_at']),
        cancelledAt: _parse(data['cancelled_at']),
        dueAt: _parse(data['due_at']),
        recurring: data['series_id'] != null,
      );
      final carried = core.carried;
      final item = core.add(events);
      if (core.carried > carried) {
        carry.add(
          ReportCarry(todo.id, data['title'] as String? ?? '', todo.version),
        );
      }
      if (item.created) createdByWeek[bucket(events.newAt)]++;
      if (item.completed) completedByWeek[bucket(events.completedAt!)]++;
      final series = data['series_id'];
      if (series is String &&
          isMonthlyRule(
            data['repeat_rule'] as String? ??
                snapshot.find(WorkspaceEntityKind.series, series)?.data['rule']
                    as String?,
          )) {
        final row = monthly.putIfAbsent(
          series,
          () => (
            data['title'] as String? ?? '',
            TodoPeriod(startAt: startAt, endAt: endAt),
          ),
        );
        row.$2.add(events);
      }
      previous.add(events);
      if (item.created || item.completed) {
        final key = todo.data['category_id'] as String? ?? '';
        final entry = byCategoryRaw[key] ?? (0, 0);
        byCategoryRaw[key] = (
          entry.$1 + (item.created ? 1 : 0),
          entry.$2 + (item.completed ? 1 : 0),
        );
      }
    }

    final categories = {
      for (final entity in snapshot.categories)
        entity.id: (
          entity.data['name']! as String,
          entity.data['color_value']! as int,
        ),
    };
    final byCategory =
        <ReportCategoryMetric>[
          for (final id in scope)
            if (categories.containsKey(id))
              ReportCategoryMetric(
                id: id,
                name: categories[id]!.$1,
                colorValue: categories[id]!.$2,
                created: byCategoryRaw[id]?.$1 ?? 0,
                completed: byCategoryRaw[id]?.$2 ?? 0,
              ),
          if (scope.contains('') || byCategoryRaw.containsKey(''))
            ReportCategoryMetric(
              id: '',
              name: '未分类',
              colorValue: 0xff808080,
              created: byCategoryRaw['']?.$1 ?? 0,
              completed: byCategoryRaw['']?.$2 ?? 0,
            ),
        ]..sort(
          (a, b) => a.completed == b.completed
              ? a.id.compareTo(b.id)
              : b.completed.compareTo(a.completed),
        );
    carry.sort((a, b) => a.id.compareTo(b.id));
    final seriesIds = monthly.keys.toList()..sort();

    return ReportMetrics(
      weeks: List.unmodifiable([
        for (final (i, week) in weeks.indexed)
          ReportWeek(week.$1, createdByWeek[i], completedByWeek[i]),
      ]),
      carryItems: List.unmodifiable(carry),
      routines: List.unmodifiable([
        for (final id in seriesIds)
          if (monthly[id]!.$2.rate.denominator > 0)
            ReportRoutine(
              monthly[id]!.$1,
              monthly[id]!.$2.rate.numerator,
              monthly[id]!.$2.rate.denominator,
            ),
      ]),
      metricsVersion: 2,
      previousMetricsVersion: 2,
      unknownCancellations: core.unknownCancellations,
      previousUnknownCancellations: previous.unknownCancellations,
      created: core.created,
      completed: core.completed,
      cancelledInWindow: core.cancelled,
      openAtEnd: core.openAtEnd,
      overdueAtEnd: core.carried,
      completion: core.rate,
      byCategory: byCategory,
      previousCompleted: previous.completed,
      previousCompletion: previous.rate,
      dataRowsTotal: dataRowsTotal,
      dataRowsCreated: dataRowsCreated,
      nickname: nickname,
    );
  }
}
