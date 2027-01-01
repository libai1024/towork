import 'package:timezone/timezone.dart' as tz;

import '../workspace/workspace_commands.dart';
import 'recurrence_rule.dart';
import 'recurrence_schedule.dart';

enum RoutineCatchUp { all, latest }

class RoutinePauseInterval {
  const RoutinePauseInterval({required this.fromIndex, this.untilIndex});

  final int fromIndex;
  final int? untilIndex;

  bool contains(int occurrenceIndex) =>
      occurrenceIndex >= fromIndex &&
      (untilIndex == null || occurrenceIndex < untilIndex!);

  Map<String, Object?> toJson() => {
    'from_index': fromIndex,
    'until_index': untilIndex,
  };

  @override
  bool operator ==(Object other) =>
      other is RoutinePauseInterval &&
      other.fromIndex == fromIndex &&
      other.untilIndex == untilIndex;

  @override
  int get hashCode => Object.hash(fromIndex, untilIndex);
}

class RoutineSkipRecord {
  const RoutineSkipRecord({required this.index, this.reason = 'manual'});

  final int index;
  final String reason;

  Map<String, Object?> toJson() => {'index': index, 'reason': reason};

  @override
  bool operator ==(Object other) =>
      other is RoutineSkipRecord &&
      other.index == index &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(index, reason);
}

class RoutineConfig {
  RoutineConfig({
    this.group,
    this.catchUp = RoutineCatchUp.all,
    this.leadDays = defaultMonthlyLeadDays,
    List<RoutinePauseInterval> pauses = const [],
    List<RoutineSkipRecord> skips = const [],
  }) : pauses = List.unmodifiable(pauses),
       skips = List.unmodifiable(skips);

  static const int defaultMonthlyLeadDays = 7;
  static const int maxLeadDays = 90;
  static final RoutineConfig defaults = RoutineConfig();

  final String? group;
  final RoutineCatchUp catchUp;
  final int leadDays;
  final List<RoutinePauseInterval> pauses;
  final List<RoutineSkipRecord> skips;

  bool get isDefault =>
      group == null &&
      catchUp == RoutineCatchUp.all &&
      leadDays == defaultMonthlyLeadDays &&
      pauses.isEmpty &&
      skips.isEmpty;

  bool isPausedIndex(int index) => pauses.any((p) => p.contains(index));

  RoutinePauseInterval? pauseContaining(int index) {
    for (final pause in pauses) {
      if (pause.contains(index)) return pause;
    }
    return null;
  }

  RoutinePauseInterval? get openPause {
    for (final pause in pauses) {
      if (pause.untilIndex == null) return pause;
    }
    return null;
  }

  String? skipReasonFor(int index) {
    for (final skip in skips) {
      if (skip.index == index) return skip.reason;
    }
    return null;
  }

  RoutineConfig copyWith({
    Object? group = _keep,
    RoutineCatchUp? catchUp,
    int? leadDays,
    List<RoutinePauseInterval>? pauses,
    List<RoutineSkipRecord>? skips,
  }) => RoutineConfig(
    group: identical(group, _keep) ? this.group : group as String?,
    catchUp: catchUp ?? this.catchUp,
    leadDays: leadDays ?? this.leadDays,
    pauses: pauses ?? this.pauses,
    skips: skips ?? this.skips,
  );

  Map<String, Object?> toJson() => {
    'group': group,
    'catch_up': catchUp.name,
    'lead_days': leadDays,
    'pauses': [for (final p in pauses) p.toJson()],
    'skips': [for (final s in skips) s.toJson()],
  };

  static RoutineConfig fromSeries(Map<String, Object?> seriesData) {
    final raw = seriesData['routine'];
    if (raw == null) return defaults;
    final map = (raw as Map).cast<String, Object?>();
    return RoutineConfig(
      group: map['group'] as String?,
      catchUp: RoutineCatchUp.values.byName(
        (map['catch_up'] as String?) ?? 'all',
      ),
      leadDays: (map['lead_days'] as int?) ?? defaultMonthlyLeadDays,
      pauses: [
        for (final item in (map['pauses'] as List? ?? const []))
          RoutinePauseInterval(
            fromIndex: (item as Map)['from_index']! as int,
            untilIndex: item['until_index'] as int?,
          ),
      ],
      skips: [
        for (final item in (map['skips'] as List? ?? const []))
          RoutineSkipRecord(
            index: (item as Map)['index']! as int,
            reason: (item['reason'] as String?) ?? 'manual',
          ),
      ],
    );
  }
}

const Object _keep = Object();

const _routineDefaults = <String, Object?>{
  'group': null,
  'catch_up': 'all',
  'lead_days': RoutineConfig.defaultMonthlyLeadDays,
  'pauses': <Object?>[],
  'skips': <Object?>[],
};

/// Validates and canonicalizes a series `routine` object. Throws
/// [WorkspaceFailure] on unknown fields, invalid enums, out-of-range lead days,
/// invalid or overlapping pause intervals, or unexcluded skip indices.
Map<String, Object?>? validateRoutineData(
  Object? raw, {
  Object? beforeRaw,
  required Set<int> excludedIndices,
}) {
  Never invalid() =>
      throw const WorkspaceFailure(WorkspaceFailureCode.validation);
  if (raw == null) return null;
  if (raw is! Map<String, Object?>) invalid();
  if (raw.keys.any((k) => !_routineDefaults.containsKey(k))) invalid();
  final beforeMap = beforeRaw is Map<String, Object?> ? beforeRaw : null;
  final merged = <String, Object?>{..._routineDefaults, ...?beforeMap, ...raw};

  String? group;
  if (merged['group'] != null) {
    final g = merged['group'];
    if (g is! String ||
        g.trim().isEmpty ||
        g.length > 80 ||
        g.contains('\u0000')) {
      invalid();
    }
    group = g.trim();
  }

  final catchUp = merged['catch_up'];
  if (catchUp != 'all' && catchUp != 'latest') invalid();

  final leadDays = merged['lead_days'];
  if (leadDays is! int ||
      leadDays < 0 ||
      leadDays > RoutineConfig.maxLeadDays) {
    invalid();
  }

  final rawPauses = merged['pauses'];
  if (rawPauses is! List || rawPauses.length > 1000) invalid();
  final pauses = <RoutinePauseInterval>[];
  for (final item in rawPauses) {
    if (item is! Map<String, Object?> ||
        !item.containsKey('from_index') ||
        item.keys.any((k) => k != 'from_index' && k != 'until_index')) {
      invalid();
    }
    final from = item['from_index'];
    final until = item['until_index'];
    if (from is! int || from < 0 || from > 100000) invalid();
    if (until != null && (until is! int || until <= from || until > 100000)) {
      invalid();
    }
    pauses.add(
      RoutinePauseInterval(fromIndex: from, untilIndex: until as int?),
    );
  }
  pauses.sort((a, b) => a.fromIndex.compareTo(b.fromIndex));
  for (var i = 1; i < pauses.length; i++) {
    final prev = pauses[i - 1];
    final curr = pauses[i];
    if (prev.untilIndex == null || curr.fromIndex < prev.untilIndex!) {
      invalid();
    }
  }

  final rawSkips = merged['skips'];
  if (rawSkips is! List || rawSkips.length > 100000) invalid();
  final seenSkips = <int>{};
  final skips = <RoutineSkipRecord>[];
  for (final item in rawSkips) {
    if (item is! Map<String, Object?> ||
        !item.containsKey('index') ||
        item.keys.any((k) => k != 'index' && k != 'reason')) {
      invalid();
    }
    final idx = item['index'];
    if (idx is! int ||
        idx < 0 ||
        idx > 100000 ||
        !seenSkips.add(idx) ||
        !excludedIndices.contains(idx)) {
      invalid();
    }
    final reasonRaw = item['reason'] ?? 'manual';
    if (reasonRaw is! String ||
        reasonRaw.trim().isEmpty ||
        reasonRaw.length > 200 ||
        reasonRaw.contains('\u0000')) {
      invalid();
    }
    skips.add(RoutineSkipRecord(index: idx, reason: reasonRaw.trim()));
  }
  skips.sort((a, b) => a.index.compareTo(b.index));

  return {
    'group': group,
    'catch_up': catchUp,
    'lead_days': leadDays,
    'pauses': [for (final p in pauses) p.toJson()],
    'skips': [for (final s in skips) s.toJson()],
  };
}

bool isMonthlyRule(String? rule) {
  if (rule == null || rule.isEmpty) return false;
  final parsed = RecurrenceRule.tryParse(rule);
  if (parsed != null) return parsed.frequency == RecurrenceFrequency.monthly;
  return rule.split(';').contains('FREQ=MONTHLY');
}

/// Resolves a host timezone name and offset to a bundled IANA identifier,
/// falling back to `Asia/Shanghai` when the host reports an ambiguous abbreviation.
String resolveRepeatTimezone(String zoneName, Duration offset) {
  final name = zoneName.trim();
  final candidate = name.contains('/')
      ? name
      : switch ((name.toUpperCase(), offset.inMinutes)) {
          ('CST' || '中国标准时间' || 'CHINA STANDARD TIME', 480) => 'Asia/Shanghai',
          ('HKT' || '香港标准时间' || 'HONG KONG STANDARD TIME', 480) =>
            'Asia/Hong_Kong',
          ('JST', 540) => 'Asia/Tokyo',
          ('SGT', 480) => 'Asia/Singapore',
          ('UTC' || 'GMT', 0) => 'Etc/UTC',
          _ => 'Asia/Shanghai',
        };
  try {
    RecurrenceTimeZones.location(candidate);
    return candidate;
  } on FormatException {
    return 'Asia/Shanghai';
  }
}

/// True when [todo] belongs to a series and its original occurrence slot falls
/// inside a recorded pause interval (completed historical facts are preserved).
bool isPausedTodoEntity(WorkspaceSnapshot snapshot, WorkspaceEntity todo) {
  if (todo.data['status'] == 'done') return false;
  final seriesId = todo.data['series_id'];
  final index = todo.data['occurrence_index'];
  if (seriesId is! String || index is! int) return false;
  final series = snapshot.find(WorkspaceEntityKind.series, seriesId);
  if (series == null || series.isDeleted) return false;
  return RoutineConfig.fromSeries(series.data).isPausedIndex(index);
}

/// True when [todo] is either paused or excluded by its owning series.
bool isExcludedOrPausedTodoEntity(
  WorkspaceSnapshot snapshot,
  WorkspaceEntity todo,
) {
  if (isPausedTodoEntity(snapshot, todo)) return true;
  if (todo.data['status'] == 'done') return false;
  final seriesId = todo.data['series_id'];
  final index = todo.data['occurrence_index'];
  if (seriesId is! String || index is! int) return false;
  final series = snapshot.find(WorkspaceEntityKind.series, seriesId);
  if (series == null || series.isDeleted) return false;
  return (series.data['excluded_indices']! as List).contains(index);
}

/// Reusable monthly routine count projection for M3 surfaces and M4's月初回顾
/// entry card. Computes counts from series schedules and committed instances
/// without requiring future months to be pre-materialized first.
class MonthlyRoutineSummary {
  const MonthlyRoutineSummary({
    required this.year,
    required this.month,
    required this.activeSeriesCount,
    required this.dueInMonthCount,
    required this.completedInMonthCount,
  });

  final int year;
  final int month;
  final int activeSeriesCount;
  final int dueInMonthCount;
  final int completedInMonthCount;
  int get remainingInMonthCount => dueInMonthCount > completedInMonthCount
      ? dueInMonthCount - completedInMonthCount
      : 0;
}

MonthlyRoutineSummary countMonthlyRoutinesForMonth(
  WorkspaceSnapshot snapshot, {
  required int year,
  required int month,
  String? timezone,
}) {
  var activeSeries = 0;
  var dueCount = 0;
  var completedCount = 0;
  final doneBySlot = <String, bool>{};
  for (final todo in snapshot.todos) {
    final sId = todo.data['series_id'];
    final idx = todo.data['occurrence_index'];
    if (sId is String && idx is int && todo.data['status'] == 'done') {
      doneBySlot['$sId:$idx'] = true;
    }
  }
  for (final series in snapshot.series) {
    final ruleStr = series.data['rule'] as String?;
    if (!isMonthlyRule(ruleStr)) continue;
    final stop = series.data['stop_before'] as int?;
    final config = RoutineConfig.fromSeries(series.data);
    if (stop == null && config.openPause == null) activeSeries++;
    if (stop == 0) continue;
    final rule = RecurrenceRule.tryParse(ruleStr!);
    final anchorRaw = series.data['anchor_at'] as String?;
    final seriesZone = series.data['timezone'] as String?;
    if (rule == null || anchorRaw == null || seriesZone == null) continue;
    final evalZone = timezone ?? seriesZone;
    late tz.Location loc;
    try {
      loc = RecurrenceTimeZones.location(evalZone);
    } on FormatException {
      continue;
    }
    final monthStart = tz.TZDateTime(loc, year, month).toUtc();
    final monthEnd = tz.TZDateTime(loc, year, month + 1).toUtc();
    final after = monthStart.subtract(const Duration(microseconds: 1));
    final before = monthEnd.subtract(const Duration(microseconds: 1));
    late List<RecurrenceOccurrence> occurrences;
    try {
      occurrences = RecurrenceSchedule(
        rule: rule,
        anchor: DateTime.parse(anchorRaw),
        timezone: seriesZone,
      ).occurrences(after: after, before: before, limit: 64);
    } on Object {
      continue;
    }
    final excluded = (series.data['excluded_indices']! as List)
        .cast<int>()
        .toSet();
    for (final occ in occurrences) {
      if (stop != null && occ.index >= stop) break;
      final done = doneBySlot['${series.id}:${occ.index}'] == true;
      if (!done &&
          (excluded.contains(occ.index) || config.isPausedIndex(occ.index))) {
        continue;
      }
      dueCount++;
      if (done) completedCount++;
    }
  }
  return MonthlyRoutineSummary(
    year: year,
    month: month,
    activeSeriesCount: activeSeries,
    dueInMonthCount: dueCount,
    completedInMonthCount: completedCount,
  );
}
