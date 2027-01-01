import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/todo.dart';
import '../domain/recurrence/recurrence_rule.dart';
import '../domain/recurrence/recurrence_schedule.dart';
import '../domain/recurrence/routine_plans.dart';
import '../domain/recurrence/routine_policy.dart';
import '../domain/workspace/workspace_commands.dart';
import 'local_workspace_session.dart';
import 'providers.dart';
import 'workspace_clock.dart';

export 'routine_commands.dart' show RoutineCommands, routineCommandsProvider;

export '../domain/recurrence/routine_plans.dart' show keepRoutineField;
export '../domain/recurrence/routine_policy.dart'
    show
        MonthlyRoutineSummary,
        RoutineCatchUp,
        RoutineConfig,
        RoutinePauseInterval,
        RoutineSkipRecord,
        countMonthlyRoutinesForMonth,
        isMonthlyRule;

/// Fast immutable lookup consumed by todo list, daily overview and calendar
/// projections to hide paused slots and apply per-series advance lead windows.
class RoutineVisibility {
  const RoutineVisibility({
    this.pausedTodoIds = const {},
    this.leadDaysBySeriesId = const {},
  });

  static const empty = RoutineVisibility();

  final Set<String> pausedTodoIds;
  final Map<String, int> leadDaysBySeriesId;

  bool isPaused(Todo todo) => pausedTodoIds.contains(todo.id);

  factory RoutineVisibility.fromSnapshot(WorkspaceSnapshot snapshot) {
    final leadDays = <String, int>{};
    for (final series in snapshot.series) {
      if (isMonthlyRule(series.data['rule'] as String?)) {
        leadDays[series.id] = RoutineConfig.fromSeries(series.data).leadDays;
      }
    }
    final paused = <String>{};
    for (final todo in snapshot.todos) {
      if (isPausedTodoEntity(snapshot, todo)) paused.add(todo.id);
    }
    if (leadDays.isEmpty && paused.isEmpty) return empty;
    return RoutineVisibility(
      pausedTodoIds: Set.unmodifiable(paused),
      leadDaysBySeriesId: Map.unmodifiable(leadDays),
    );
  }
}

/// Emits an increasing counter whenever [LocalWorkspaceSession.events] fires,
/// including series-only mutations that do not touch `work_todos`.
final workspaceEventsTickProvider = StreamProvider.autoDispose<int>((
  ref,
) async* {
  final session = ref.watch(localWorkspaceSessionProvider);
  if (session == null) {
    yield 0;
    return;
  }
  var tick = 0;
  yield tick;
  await for (final _ in session.events) {
    yield ++tick;
  }
});

final routineVisibilityProvider = Provider.autoDispose<RoutineVisibility>((
  ref,
) {
  final session = ref.watch(localWorkspaceSessionProvider);
  ref.watch(workspaceEventsTickProvider);
  if (session == null) return RoutineVisibility.empty;
  return RoutineVisibility.fromSnapshot(session.snapshot);
});

/// Reusable monthly routine count for the current local month (ready for M4's
///月初回顾 card as well as M3's todo entry).
final monthlyRoutineSummaryProvider =
    Provider.autoDispose<MonthlyRoutineSummary>((ref) {
      final now = ref.watch(workspaceClockProvider).now.toLocal();
      return ref.watch(
        monthlyRoutineMonthSummaryProvider((year: now.year, month: now.month)),
      );
    });

/// Reusable monthly routine count for any `(year, month)`.
final monthlyRoutineMonthSummaryProvider = Provider.autoDispose
    .family<MonthlyRoutineSummary, ({int year, int month})>((ref, period) {
      final session = ref.watch(localWorkspaceSessionProvider);
      ref.watch(workspaceEventsTickProvider);
      final snapshot = session?.snapshot ?? WorkspaceSnapshot(const []);
      return countMonthlyRoutinesForMonth(
        snapshot,
        year: period.year,
        month: period.month,
      );
    });

enum RoutinePeriodStatus {
  done,
  paused,
  skippedManual,
  skippedCatchUp,
  cancelled,
  overdue,
  upcoming,
}

class RoutinePeriodEntry {
  const RoutinePeriodEntry({
    required this.seriesId,
    required this.occurrenceIndex,
    required this.nominal,
    required this.dueAt,
    required this.timezone,
    required this.status,
    this.todoId,
    this.skipReason,
  });

  final String seriesId;
  final int occurrenceIndex;
  final DateTime nominal;
  final DateTime dueAt;
  final String timezone;
  final RoutinePeriodStatus status;
  final String? todoId;
  final String? skipReason;
}

class RoutineSeriesItem {
  RoutineSeriesItem({
    required this.seriesId,
    required this.seriesVersion,
    required this.title,
    this.note,
    required this.rule,
    required this.timezone,
    this.categoryId,
    this.categoryName,
    required this.config,
    required this.isPaused,
    this.pausedUntilDate,
    this.nextDueAt,
    required this.actionIndex,
    this.actionTodoId,
    required List<RoutinePeriodEntry> recentPeriods,
  }) : recentPeriods = List.unmodifiable(recentPeriods);

  final String seriesId;
  final int seriesVersion;
  final String title;
  final String? note;
  final String rule;
  final String timezone;
  final String? categoryId;
  final String? categoryName;
  final RoutineConfig config;
  final bool isPaused;
  final DateTime? pausedUntilDate;
  final DateTime? nextDueAt;
  final int actionIndex;
  final String? actionTodoId;
  final List<RoutinePeriodEntry> recentPeriods;
}

class RoutineGroupSection {
  RoutineGroupSection({
    required this.group,
    required List<RoutineSeriesItem> items,
  }) : items = List.unmodifiable(items);

  /// Null represents the ungrouped bucket.
  final String? group;
  final List<RoutineSeriesItem> items;
}

class RoutinesOverview {
  RoutinesOverview({
    required List<RoutineSeriesItem> items,
    required List<RoutineGroupSection> groups,
    required List<String> groupNames,
  }) : items = List.unmodifiable(items),
       groups = List.unmodifiable(groups),
       groupNames = List.unmodifiable(groupNames);

  static final empty = RoutinesOverview(
    items: const [],
    groups: const [],
    groupNames: const [],
  );

  final List<RoutineSeriesItem> items;
  final List<RoutineGroupSection> groups;
  final List<String> groupNames;
  int get totalCount => items.length;
  int get pausedCount => items.where((i) => i.isPaused).length;
}

/// The list banner only needs live monthly series, never closed todo history.
final monthlyRoutineCountProvider = Provider.autoDispose<int>((ref) {
  final session = ref.watch(localWorkspaceSessionProvider);
  ref.watch(workspaceEventsTickProvider);
  if (session == null) return 0;
  final series = session.snapshot.series;
  final superseded = {
    for (final s in series)
      if (s.data['stop_before'] != 0) s.data['parent_id'],
  };
  return series
      .where(
        (s) =>
            s.data['stop_before'] == null &&
            !superseded.contains(s.id) &&
            isMonthlyRule(s.data['rule'] as String?),
      )
      .length;
});

/// Streams full snapshots so 6-month routine history stays complete even when
/// [LocalWorkspaceSession.activeOnly] trims old closed todos from memory.
final _fullRoutineSnapshotProvider =
    StreamProvider.autoDispose<WorkspaceSnapshot>((ref) async* {
      final session = ref.watch(localWorkspaceSessionProvider);
      if (session == null) {
        yield WorkspaceSnapshot(const []);
        return;
      }
      yield session.snapshot;
      if (session.activeOnly) yield await session.store.load();
      await for (final _ in session.events) {
        yield session.activeOnly
            ? await session.store.load()
            : session.snapshot;
      }
    });

final routinesOverviewProvider = Provider.autoDispose<RoutinesOverview>((ref) {
  final session = ref.watch(localWorkspaceSessionProvider);
  if (session == null) return RoutinesOverview.empty;
  ref.watch(workspaceEventsTickProvider);
  final fullAsync = ref.watch(_fullRoutineSnapshotProvider);
  final snapshot = fullAsync.valueOrNull ?? session.snapshot;
  final categories = ref.watch(categoryListProvider.notifier);
  final now = ref.watch(workspaceClockProvider).now.toUtc();
  return buildRoutinesOverview(
    snapshot,
    now: now,
    categoryNameOf: (id) {
      final direct = categories.byId(id);
      if (direct == null) return null;
      final parent = categories.byId(direct.parentId);
      return parent == null ? direct.name : '${parent.name}/${direct.name}';
    },
  );
});

RoutinesOverview buildRoutinesOverview(
  WorkspaceSnapshot snapshot, {
  required DateTime now,
  String? Function(String? categoryId)? categoryNameOf,
}) {
  final seriesById = {for (final s in snapshot.series) s.id: s};
  // Identify series superseded by an active forked child segment.
  final supersededIds = <String>{
    for (final s in snapshot.series)
      if (s.data['parent_id'] is String && s.data['stop_before'] != 0)
        s.data['parent_id']! as String,
  };
  final todosBySlot = <String, WorkspaceEntity>{};
  for (final e in snapshot.entities.values) {
    if (e.kind == WorkspaceEntityKind.todo && e.data['series_id'] is String) {
      todosBySlot['${e.data['series_id']}:${e.data['occurrence_index']}'] = e;
    }
  }

  final items = <RoutineSeriesItem>[];
  for (final head in snapshot.series) {
    if (supersededIds.contains(head.id)) continue;
    final stop = head.data['stop_before'] as int?;
    if (stop != null) continue;
    final ruleStr = head.data['rule'] as String?;
    if (!isMonthlyRule(ruleStr)) continue;
    final parsedRule = RecurrenceRule.tryParse(ruleStr!);
    if (parsedRule == null) continue;

    // Reconstruct lineage from earliest ancestor up to [head].
    final chain = <(WorkspaceEntity series, int? cutoff)>[];
    WorkspaceEntity? cursor = head;
    int? childFork;
    final visited = <String>{};
    while (cursor != null && visited.add(cursor.id)) {
      chain.add((cursor, childFork));
      childFork = cursor.data['fork_index'] as int?;
      final parentId = cursor.data['parent_id'] as String?;
      cursor = parentId == null ? null : seriesById[parentId];
    }
    final orderedChain = chain.reversed.toList();

    final allEntries = <RoutinePeriodEntry>[];
    for (final (segment, cutoff) in orderedChain) {
      final segRule = RecurrenceRule.tryParse(segment.data['rule']! as String);
      if (segRule == null) continue;
      final segZone = segment.data['timezone']! as String;
      final segConfig = RoutineConfig.fromSeries(segment.data);
      final segExcluded = (segment.data['excluded_indices']! as List)
          .cast<int>()
          .toSet();
      late List<RecurrenceOccurrence> occs;
      try {
        occs =
            RecurrenceSchedule(
              rule: segRule,
              anchor: DateTime.parse(segment.data['anchor_at']! as String),
              timezone: segZone,
            ).occurrences(
              before: cutoff == null
                  ? now.add(const Duration(days: 240))
                  : null,
              limit: cutoff == null ? 64 : (cutoff + 4).clamp(1, 400),
            );
      } on Object {
        continue;
      }
      for (final occ in occs) {
        if (cutoff != null && occ.index >= cutoff) break;
        final entity = todosBySlot['${segment.id}:${occ.index}'];
        final activeTodo = entity != null && !entity.isDeleted ? entity : null;
        final statusStr = activeTodo?.data['status'] as String?;
        final due = activeTodo?.data['due_at'] != null
            ? DateTime.parse(activeTodo!.data['due_at']! as String)
            : occ.dueAt;
        final RoutinePeriodStatus status;
        String? skipReason;
        if (statusStr == 'done') {
          status = RoutinePeriodStatus.done;
        } else if (segConfig.isPausedIndex(occ.index)) {
          status = RoutinePeriodStatus.paused;
        } else if (segExcluded.contains(occ.index) ||
            (entity != null && entity.isDeleted)) {
          skipReason = segConfig.skipReasonFor(occ.index) ?? 'manual';
          status = skipReason == 'catch_up'
              ? RoutinePeriodStatus.skippedCatchUp
              : RoutinePeriodStatus.skippedManual;
        } else if (statusStr == 'cancelled') {
          status = RoutinePeriodStatus.cancelled;
        } else if (due.isBefore(now)) {
          status = RoutinePeriodStatus.overdue;
        } else {
          status = RoutinePeriodStatus.upcoming;
        }
        allEntries.add(
          RoutinePeriodEntry(
            seriesId: segment.id,
            occurrenceIndex: occ.index,
            nominal: occ.nominal,
            dueAt: due,
            timezone: segZone,
            status: status,
            todoId: activeTodo?.id,
            skipReason: skipReason,
          ),
        );
        if (cutoff == null &&
            allEntries.length >= 6 &&
            allEntries.where((e) => !e.dueAt.isBefore(now)).length >= 2) {
          break;
        }
      }
    }

    // Pick recent 6 periods ending with up to 2 upcoming slots when history exists.
    final pastCount = allEntries.where((e) => e.dueAt.isBefore(now)).length;
    final windowEnd = (pastCount + 2).clamp(
      allEntries.length < 6 ? allEntries.length : 6,
      allEntries.length,
    );
    final windowStart = windowEnd > 6 ? windowEnd - 6 : 0;
    final recentSix = allEntries.sublist(windowStart, windowEnd);

    // Determine current/next actionable slot on [head].
    final headConfig = RoutineConfig.fromSeries(head.data);
    final headEntries = allEntries.where((e) => e.seriesId == head.id).toList();
    RoutinePeriodEntry? actionable;
    for (final e in headEntries) {
      if (e.status == RoutinePeriodStatus.overdue ||
          e.status == RoutinePeriodStatus.upcoming) {
        actionable = e;
        break;
      }
    }
    final firstUnfinishedHead = headEntries
        .where(
          (e) =>
              e.status != RoutinePeriodStatus.done &&
              e.status != RoutinePeriodStatus.skippedManual &&
              e.status != RoutinePeriodStatus.skippedCatchUp &&
              e.status != RoutinePeriodStatus.cancelled,
        )
        .firstOrNull;
    final probeIndex =
        firstUnfinishedHead?.occurrenceIndex ??
        ((head.data['cursor_index']! as int) + 1);
    final activePause =
        headConfig.pauseContaining(probeIndex) ?? headConfig.openPause;
    DateTime? pausedUntilDate;
    if (activePause?.untilIndex != null) {
      pausedUntilDate = RoutinePlanOps.occurrenceAt(
        head.data,
        activePause!.untilIndex!,
      )?.dueAt;
    }

    // Keep old paused slots in history, but retire the badge when the next
    // unpaused due date arrives even if that slot is already overdue.
    final isPaused =
        activePause != null &&
        (activePause.untilIndex == null ||
            (pausedUntilDate?.isAfter(now) ?? false));
    final template = head.data['template']! as Map<String, Object?>;
    final catId = template['category_id'] as String?;
    items.add(
      RoutineSeriesItem(
        seriesId: head.id,
        seriesVersion: head.version,
        title: template['title']! as String,
        note: template['note'] as String?,
        rule: ruleStr,
        timezone: head.data['timezone']! as String,
        categoryId: catId,
        categoryName: categoryNameOf?.call(catId),
        config: headConfig,
        isPaused: isPaused,
        pausedUntilDate: pausedUntilDate,
        nextDueAt: isPaused ? pausedUntilDate : actionable?.dueAt,
        actionIndex: actionable?.occurrenceIndex ?? probeIndex,
        actionTodoId: actionable?.todoId,
        recentPeriods: recentSix,
      ),
    );
  }

  items.sort((a, b) {
    final aDue = a.nextDueAt;
    final bDue = b.nextDueAt;
    if (aDue != null && bDue != null) {
      final cmp = aDue.compareTo(bDue);
      if (cmp != 0) return cmp;
    } else if (aDue != null) {
      return -1;
    } else if (bDue != null) {
      return 1;
    }
    return a.title.compareTo(b.title);
  });

  final byGroup = <String?, List<RoutineSeriesItem>>{};
  for (final item in items) {
    (byGroup[item.config.group] ??= []).add(item);
  }
  final namedGroups = byGroup.keys.whereType<String>().toList()..sort();
  final sections = <RoutineGroupSection>[
    for (final g in namedGroups)
      RoutineGroupSection(group: g, items: byGroup[g]!),
    if (byGroup[null] case final ungrouped?)
      RoutineGroupSection(group: null, items: ungrouped),
  ];

  return RoutinesOverview(
    items: items,
    groups: sections,
    groupNames: namedGroups,
  );
}
