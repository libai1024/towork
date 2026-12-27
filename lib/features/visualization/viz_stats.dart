import 'package:towork/l10n/strings.dart';

import '../../domain/local_calendar.dart';
import '../../domain/models/models.dart';
import '../../domain/reports/report_documents.dart';
import '../../domain/reports/todo_period.dart';

export '../../domain/local_calendar.dart' show dayOnly;

/// 日程可视化派生统计（05-visualization.md §8）。
/// 纯函数：输入 mock 仓库的原始列表，输出各图表可直接消费的结构。

bool sameDay(DateTime a, DateTime b) => isSameDay(a, b);
DateTime mondayOf(DateTime day) => weekStart(day);

/// Group once per projection instead of rescanning the full repository in
/// each of the 42 day cells. Preserve the agenda's local date and status rules.
Map<DateTime, List<Todo>> calendarEntries(Iterable<Todo> todos) {
  final days = <DateTime, List<Todo>>{};
  for (final todo in todos) {
    final due = todo.dueAt;
    if (due == null || todo.status == TodoStatus.cancelled) continue;
    (days[dayOnly(due)] ??= []).add(todo);
  }
  for (final entries in days.values) {
    entries.sort((a, b) {
      if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
      final time = a.dueAt!.compareTo(b.dueAt!);
      return time != 0 ? time : a.sortOrder.compareTo(b.sortOrder);
    });
  }
  return days;
}

/// 热力图统计口径。
enum HeatMetric {
  completed('完成 Todo 数', '件', ['0', '1', '2–3', '4–6', '7+']),
  created('新增 Todo 数', '件', ['0', '1', '2–3', '4–6', '7+']),
  dataRows('新增数据条数', '条', ['0', '1–2', '3–5', '6–9', '10+']);

  const HeatMetric(this._label, this._unit, this.thresholdLabels);

  final String _label;
  String get label => localizedBuiltin(_label);
  final String _unit;
  String unitFor(int count) {
    if (count == 1) {
      return this == dataRows
          ? strings.activityRowUnit
          : strings.activityItemUnit;
    }
    return localizedBuiltin(_unit);
  }

  /// 5 档色阶对应的数值区间文字（图例与无障碍朗读用）。
  final List<String> thresholdLabels;

  DateTime? todoTime(Todo todo) => switch (this) {
    completed => todo.status == TodoStatus.done ? todo.completedAt : null,
    created => todo.createdAt,
    dataRows => null,
  };
}

/// 勾选的一级分类展开为「自身 + 全部子分类」id 集合。
Set<String> expandCategoryIds(
  Set<String> selectedRoots,
  List<Category> categories,
) {
  final ids = <String>{};
  for (final rootId in selectedRoots) {
    ids.add(rootId);
    for (final cat in categories) {
      if (cat.parentId == rootId) ids.add(cat.id);
    }
  }
  return ids;
}

/// 全局分类过滤：空集合 = 全部；否则只保留勾选分类树内的 Todo。
List<Todo> filterTodosByRoots(
  List<Todo> todos,
  Set<String> selectedRoots,
  List<Category> categories,
) {
  if (selectedRoots.isEmpty) return todos;
  final ids = expandCategoryIds(selectedRoots, categories);
  return todos
      .where((t) => t.categoryId != null && ids.contains(t.categoryId))
      .toList();
}

/// 向上找到一级分类 id；未分类返回 null。
String? rootIdOf(String? categoryId, List<Category> categories) {
  if (categoryId == null) return null;
  Category? current;
  for (final c in categories) {
    if (c.id == categoryId) {
      current = c;
      break;
    }
  }
  var guard = 0;
  while (current?.parentId != null && guard++ < 8) {
    final parentId = current!.parentId;
    Category? parent;
    for (final c in categories) {
      if (c.id == parentId) {
        parent = c;
        break;
      }
    }
    current = parent;
  }
  return current?.id;
}

/// 热力图日粒度计数：key 为当日零点。
Map<DateTime, int> heatmapCounts({
  required List<Todo> todos,
  required HeatMetric metric,
  required List<DataRow> dataRows,
  DateTime? through,
}) {
  final map = <DateTime, int>{};
  void bump(DateTime? t) {
    if (t == null || (through != null && t.isAfter(through))) return;
    final d = dayOnly(t);
    map[d] = (map[d] ?? 0) + 1;
  }

  switch (metric) {
    case HeatMetric.completed:
    case HeatMetric.created:
      for (final todo in todos) {
        bump(metric.todoTime(todo));
      }
    case HeatMetric.dataRows:
      for (final r in dataRows) {
        bump(r.createdAt);
      }
  }
  return map;
}

/// 52 Monday-first weeks ending in the current week. Keep one set of local
/// dates for the counters, grid, hit testing and accessible history.
class HeatmapWindow {
  HeatmapWindow({
    required this.now,
    required this.metric,
    required List<Todo> todos,
    required List<DataRow> dataRows,
  }) : today = dayOnly(now) {
    final first = dayOnly(mondayOf(now), offset: -7 * (weeks - 1));
    dates = List.generate(
      weeks * 7,
      (i) => dayOnly(first, offset: i),
      growable: false,
    );
    final byDay = heatmapCounts(
      todos: todos,
      metric: metric,
      dataRows: dataRows,
      through: now,
    );
    activity = {for (final date in dates.reversed) date: ?byDay[date]};
    total = activity.values.fold(0, (sum, count) => sum + count);
  }

  static const weeks = 52;
  final DateTime now;
  final DateTime today;
  final HeatMetric metric;
  late final List<DateTime> dates;
  late final Map<DateTime, int> activity;
  late final int total;

  bool includes(DateTime? time, DateTime day) =>
      time != null && !time.isAfter(now) && sameDay(time, day);
}

/// 5 档色阶（05 文档 §3.2）：0 / 1 / 2–3 / 4–6 / 7+，
/// 数据条数口径缩放为 0 / 1–2 / 3–5 / 6–9 / 10+。
int heatLevel(int count, HeatMetric metric) {
  if (count <= 0) return 0;
  final steps = metric == HeatMetric.dataRows
      ? const [1, 3, 6, 10]
      : const [1, 2, 4, 7];
  var level = 0;
  for (final s in steps) {
    if (count >= s) level++;
  }
  return level;
}

/// 分类分布饼图/柱状图的一片（按一级分类聚合）。
class CategorySlice {
  const CategorySlice({
    required this.rootId,
    required this.category,
    required this.total,
    required this.done,
  });

  /// 一级分类 id；null = 未分类。
  final String? rootId;

  /// 一级分类实体；未分类为 null（UI 层用 fill4 兜底色）。
  final Category? category;
  final int total;
  final int done;

  double get rate => total == 0 ? 0 : done / total;
}

/// 分类分布：统计近 [days] 天内创建的 Todo，按一级分类聚合，数量降序。
List<CategorySlice> distributionSlices(
  List<Todo> todos,
  List<Category> categories, {
  int days = 90,
  required DateTime now,
}) {
  final cutoff = dayOnly(now, offset: 1 - days);
  final byRoot = <String?, _Agg>{};
  for (final t in todos) {
    if (t.createdAt.isBefore(cutoff) || t.createdAt.isAfter(now)) continue;
    final agg = byRoot.putIfAbsent(
      rootIdOf(t.categoryId, categories),
      _Agg.new,
    );
    agg.total++;
    if (t.status == TodoStatus.done) agg.done++;
  }
  Category? byId(String? id) {
    if (id == null) return null;
    for (final c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  final slices = [
    for (final e in byRoot.entries)
      CategorySlice(
        rootId: e.key,
        category: byId(e.key),
        total: e.value.total,
        done: e.value.done,
      ),
  ]..sort((a, b) => b.total.compareTo(a.total));
  return slices;
}

class _Agg {
  int total = 0;
  int done = 0;
}

/// 趋势图一周的数据点。
class WeekPoint {
  const WeekPoint({
    required this.monday,
    required this.created,
    required this.completed,
  });

  final DateTime monday;
  final int created;
  final int completed;

  int get weekNumber => isoWeekNumber(monday);
}

/// Consecutive calendar weeks with one adjacent, non-overlapping comparison
/// window. Bin both event streams in a single pass, even at a DST boundary.
class WeeklyTrend {
  WeeklyTrend._({
    required this.points,
    required this.current,
    required this.previous,
    required this.rate,
    required this.previousRate,
    required this.spanDays,
  });

  final List<WeekPoint> points;
  final WeekPoint current, previous;
  final ReportRate rate, previousRate;
  final int spanDays;

  int? get changePoints {
    final value = rate.value, prior = previousRate.value;
    return value == null || prior == null ? null : (value - prior).round();
  }

  factory WeeklyTrend.from(
    Iterable<Todo> tasks,
    int weeks, {
    required DateTime now,
  }) {
    if (weeks < 1) throw ArgumentError.value(weeks, 'weeks');
    final start = dayOnly(weekStart(now), offset: -7 * (weeks - 1));
    final prior = dayOnly(start, offset: -7 * weeks);
    final current = TodoPeriod(
      startAt: start.microsecondsSinceEpoch,
      endAt: now.microsecondsSinceEpoch + 1,
    );
    final previous = TodoPeriod(
      startAt: prior.microsecondsSinceEpoch,
      endAt: current.startAt,
    );
    final created = List.filled(weeks, 0), done = List.filled(weeks, 0);
    var first = now;
    int index(DateTime time) => calendarDaysBetween(start, time) ~/ 7;
    for (final todo in tasks) {
      if (todo.createdAt.isAfter(now)) continue;
      if (todo.createdAt.isBefore(first)) first = todo.createdAt;
      final item = current.add(
        createdAt: todo.createdAt,
        status: todo.status,
        completedAt: todo.completedAt,
      );
      previous.add(
        createdAt: todo.createdAt,
        status: todo.status,
        completedAt: todo.completedAt,
      );
      if (item.created) created[index(todo.createdAt)]++;
      if (item.completed) done[index(todo.completedAt!)]++;
    }
    return WeeklyTrend._(
      points: List.unmodifiable([
        for (var i = 0; i < weeks; i++)
          WeekPoint(
            monday: dayOnly(start, offset: i * 7),
            created: created[i],
            completed: done[i],
          ),
      ]),
      current: WeekPoint(
        monday: start,
        created: current.created,
        completed: current.completed,
      ),
      previous: WeekPoint(
        monday: prior,
        created: previous.created,
        completed: previous.completed,
      ),
      rate: current.rate,
      previousRate: previous.rate,
      spanDays: calendarDaysBetween(first, now),
    );
  }
}

List<String> get weekdayLabels => [
  strings.mon,
  strings.tue,
  strings.wed,
  strings.thu,
  strings.fri,
  strings.sat,
  strings.weekdaySunday,
];

String weekdayLabel(DateTime day) => weekdayLabels[day.weekday - 1];
