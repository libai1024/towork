import 'dart:math' as math;

import '../workspace/workspace_commands.dart';
import 'recurrence_draft.dart';
import 'recurrence_rule.dart';
import 'recurrence_schedule.dart';
import 'routine_policy.dart';

const Object keepRoutineField = Object();

/// Pure helper calculations for series pause, resume, skip, catch-up and split
/// inheritance. Keeps [RecurrencePlans] concise while sharing one draft & CAS.
class RoutinePlanOps {
  const RoutinePlanOps._();

  static Never _invalid() =>
      throw const WorkspaceFailure(WorkspaceFailureCode.validation);

  static RecurrenceSchedule scheduleOf(Map<String, Object?> series) {
    try {
      return RecurrenceSchedule(
        rule: RecurrenceRule.parse(series['rule']! as String),
        anchor: DateTime.parse(series['anchor_at']! as String),
        timezone: series['timezone']! as String,
      );
    } on FormatException {
      _invalid();
    }
  }

  /// Merges [added] into [existing] pauses, coalescing contiguous intervals and
  /// rejecting invalid overlaps.
  static List<RoutinePauseInterval> mergePause(
    List<RoutinePauseInterval> existing,
    RoutinePauseInterval added,
  ) {
    if (added.fromIndex < 0 ||
        (added.untilIndex != null && added.untilIndex! <= added.fromIndex)) {
      _invalid();
    }
    final next = <RoutinePauseInterval>[];
    for (final p in existing) {
      if (p.untilIndex != null && p.untilIndex! < added.fromIndex) {
        next.add(p);
      } else if (added.untilIndex != null && p.fromIndex > added.untilIndex!) {
        next.add(p);
      } else {
        // Overlap or adjacent: combine into one continuous pause interval.
        final start = math.min(p.fromIndex, added.fromIndex);
        final int? end;
        if (p.untilIndex == null || added.untilIndex == null) {
          end = null;
        } else {
          end = math.max(p.untilIndex!, added.untilIndex!);
        }
        added = RoutinePauseInterval(fromIndex: start, untilIndex: end);
      }
    }
    // Remove any trailing intervals superseded by an open-ended pause.
    final filtered = added.untilIndex == null
        ? next.where((p) => p.fromIndex < added.fromIndex).toList()
        : next;
    filtered.add(added);
    filtered.sort((a, b) => a.fromIndex.compareTo(b.fromIndex));
    return filtered;
  }

  /// Closes or drops pause intervals at [resumeFromIndex], preserving any
  /// historical pause slices strictly before [resumeFromIndex].
  static List<RoutinePauseInterval> resumePausesAt(
    List<RoutinePauseInterval> existing,
    int resumeFromIndex,
  ) {
    if (resumeFromIndex < 0) _invalid();
    final updated = <RoutinePauseInterval>[];
    for (final p in existing) {
      if (p.fromIndex >= resumeFromIndex) {
        continue;
      }
      if (p.untilIndex == null || p.untilIndex! > resumeFromIndex) {
        updated.add(
          RoutinePauseInterval(
            fromIndex: p.fromIndex,
            untilIndex: resumeFromIndex,
          ),
        );
      } else {
        updated.add(p);
      }
    }
    return updated;
  }

  /// Default resume boundary: the first non-excluded slot whose scheduled due
  /// time is at or after [now] (or the earliest active pause start if still in
  /// the future).
  static int defaultResumeIndex(Map<String, Object?> seriesData, DateTime now) {
    final stop = seriesData['stop_before'] as int?;
    final excluded = (seriesData['excluded_indices']! as List)
        .cast<int>()
        .toSet();
    final schedule = scheduleOf(seriesData);
    DateTime? after;
    for (var page = 0; page < 50; page++) {
      final batch = schedule.occurrences(after: after, limit: 64);
      if (batch.isEmpty) break;
      for (final occ in batch) {
        if (stop != null && occ.index >= stop) return stop;
        if (excluded.contains(occ.index)) continue;
        if (!occ.dueAt.isBefore(now)) return occ.index;
      }
      after = batch.last.dueAt;
    }
    return (seriesData['cursor_index']! as int) + 1;
  }

  /// Resolves the `occurrenceIndex`-th nominal occurrence of [seriesData].
  static RecurrenceOccurrence? occurrenceAt(
    Map<String, Object?> seriesData,
    int targetIndex,
  ) {
    if (targetIndex < 0) return null;
    final schedule = scheduleOf(seriesData);
    DateTime? after;
    for (var page = 0; page < 200; page++) {
      final batch = schedule.occurrences(after: after, limit: 64);
      if (batch.isEmpty) return null;
      for (final occ in batch) {
        if (occ.index == targetIndex) return occ;
        if (occ.index > targetIndex) return null;
      }
      after = batch.last.dueAt;
    }
    return null;
  }

  /// Splits [oldRoutine] at [splitIndex]: clamps historical pauses/skips onto
  /// the truncated parent and returns the child series' inherited routine JSON
  /// (or null when the parent had no routine metadata).
  static ({
    Map<String, Object?>? parentRoutine,
    Map<String, Object?>? childRoutine,
  })
  splitRoutine(
    Map<String, Object?> oldSeriesData,
    int splitIndex,
    Set<int> childExcluded,
  ) {
    if (!oldSeriesData.containsKey('routine') ||
        oldSeriesData['routine'] == null) {
      return (parentRoutine: null, childRoutine: null);
    }
    final config = RoutineConfig.fromSeries(oldSeriesData);
    final parentPauses = <RoutinePauseInterval>[];
    final childPauses = <RoutinePauseInterval>[];
    for (final p in config.pauses) {
      if (p.fromIndex < splitIndex) {
        parentPauses.add(
          RoutinePauseInterval(
            fromIndex: p.fromIndex,
            untilIndex: p.untilIndex == null || p.untilIndex! > splitIndex
                ? splitIndex
                : p.untilIndex,
          ),
        );
      }
      if (p.untilIndex == null || p.untilIndex! > splitIndex) {
        final childFrom = math.max(0, p.fromIndex - splitIndex);
        final childUntil = p.untilIndex == null
            ? null
            : p.untilIndex! - splitIndex;
        if (childUntil == null || childUntil > childFrom) {
          childPauses.add(
            RoutinePauseInterval(fromIndex: childFrom, untilIndex: childUntil),
          );
        }
      }
    }
    final parentSkips = [
      for (final s in config.skips)
        if (s.index < splitIndex) s,
    ];
    final childSkips = [
      for (final s in config.skips)
        if (s.index > splitIndex &&
            childExcluded.contains(s.index - splitIndex))
          RoutineSkipRecord(index: s.index - splitIndex, reason: s.reason),
    ];
    return (
      parentRoutine: config
          .copyWith(pauses: parentPauses, skips: parentSkips)
          .toJson(),
      childRoutine: config
          .copyWith(pauses: childPauses, skips: childSkips)
          .toJson(),
    );
  }

  /// Applies `RoutineCatchUp.latest` to overdue uncompleted slots before [now]:
  /// keeps only the single most recent overdue slot and marks older overdue
  /// slots as skipped (`reason: 'catch_up'`), preserving completed facts.
  static void applyCatchUpLatest({
    required RecurrenceDraft draft,
    required WorkspaceEntity series,
    required RoutineConfig routine,
    required List<RecurrenceOccurrence> batchDates,
    required Set<int> excludedSet,
    required Map<int, String> skipsByIndex,
    required DateTime now,
  }) {
    if (routine.catchUp != RoutineCatchUp.latest) return;
    final stop = series.data['stop_before'] as int?;
    final openPause = routine.openPause;
    var hasMoreOverdueAfterBatch = false;
    if (batchDates.isNotEmpty && batchDates.last.dueAt.isBefore(now)) {
      final probe = scheduleOf(series.data).occurrences(
        after: batchDates.last.dueAt,
        before: now.subtract(const Duration(microseconds: 1)),
        limit: 32,
      );
      hasMoreOverdueAfterBatch = probe.any(
        (o) =>
            (stop == null || o.index < stop) &&
            (openPause == null || o.index < openPause.fromIndex) &&
            !excludedSet.contains(o.index) &&
            !routine.isPausedIndex(o.index),
      );
    }

    final existingPendingOverdue = <int, WorkspaceEntity>{};
    for (final e in draft.entities.values) {
      if (e.kind != WorkspaceEntityKind.todo ||
          e.isDeleted ||
          e.data['series_id'] != series.id) {
        continue;
      }
      final idx = e.data['occurrence_index']! as int;
      if (stop != null && idx >= stop) continue;
      if (openPause != null && idx >= openPause.fromIndex) continue;
      if (excludedSet.contains(idx) || routine.isPausedIndex(idx)) continue;
      if (e.data['status'] != 'pending') continue;
      final dueRaw = (e.data['occurrence_at'] ?? e.data['due_at']) as String?;
      if (dueRaw == null) continue;
      if (DateTime.parse(dueRaw).isBefore(now)) {
        existingPendingOverdue[idx] = e;
      }
    }

    final allEntitiesBySlot = {
      for (final e in draft.entities.values)
        if (e.kind == WorkspaceEntityKind.todo &&
            e.data['series_id'] == series.id)
          e.data['occurrence_index']! as int: e,
    };

    final candidateIndices = <int>{...existingPendingOverdue.keys};
    for (final occ in batchDates) {
      if (!occ.dueAt.isBefore(now)) continue;
      if (excludedSet.contains(occ.index) || routine.isPausedIndex(occ.index)) {
        continue;
      }
      final prev = allEntitiesBySlot[occ.index];
      if (prev != null &&
          (prev.isDeleted || prev.data['status'] != 'pending')) {
        continue;
      }
      candidateIndices.add(occ.index);
    }
    if (candidateIndices.isEmpty) return;

    final sorted = candidateIndices.toList()..sort();
    final toSkip = hasMoreOverdueAfterBatch
        ? sorted
        : sorted.sublist(0, sorted.length - 1);
    for (final idx in toSkip) {
      if (existingPendingOverdue[idx] case final todo?) {
        draft.delete(todo);
      }
      excludedSet.add(idx);
      skipsByIndex.putIfAbsent(idx, () => 'catch_up');
    }
  }

  /// Resolves the effective ordinal end through previous splits.
  static ({int? count, String? until}) effectiveEnd(
    WorkspaceSnapshot snapshot,
    WorkspaceEntity series,
  ) {
    final stop = series.data['stop_before'] as int?;
    if (stop == null) {
      final rule = series.data['rule']! as String;
      final until = rule.split(';').where((p) => p.startsWith('UNTIL='));
      return (
        count: RecurrenceRule.parse(rule).count,
        until: until.isEmpty ? null : until.single,
      );
    }
    final next = snapshot.series
        .where(
          (s) =>
              s.data['parent_id'] == series.id &&
              s.data['fork_index'] == stop &&
              s.data['stop_before'] != 0,
        )
        .toList();
    if (next.length > 1) _invalid();
    if (next.isEmpty) return (count: stop, until: null);
    final tail = effectiveEnd(snapshot, next.single);
    return (
      count: tail.count == null ? null : stop + tail.count!,
      until: tail.until,
    );
  }

  /// Truncates [series] and any descendant segments at [index], carrying
  /// tombstones and finished future occurrences into the returned exclusions.
  static Set<int> truncate(
    WorkspaceSnapshot snapshot,
    RecurrenceDraft draft,
    WorkspaceEntity series,
    int index, {
    required String except,
  }) {
    final cutoffs = <String, int>{series.id: index};
    final offsets = <String, int>{series.id: 0};
    var changed = true;
    while (changed) {
      changed = false;
      for (final child in snapshot.series) {
        final parentCut = cutoffs[child.data['parent_id']];
        if (!cutoffs.containsKey(child.id) &&
            parentCut != null &&
            (child.data['fork_index']! as int) >= parentCut) {
          cutoffs[child.id] = 0;
          offsets[child.id] =
              offsets[child.data['parent_id']]! +
              (child.data['fork_index']! as int);
          changed = true;
        }
      }
    }
    final excluded = <int>{};
    for (final entry in cutoffs.entries) {
      final item = draft.get(WorkspaceEntityKind.series, entry.key);
      final oldStop = item.data['stop_before'] as int?;
      final localExcluded = (item.data['excluded_indices']! as List)
          .cast<int>()
          .toSet();
      for (final record in snapshot.entities.values) {
        if (record.kind == WorkspaceEntityKind.todo &&
            record.isDeleted &&
            record.data['series_id'] == item.id) {
          final n = record.data['occurrence_index']! as int;
          if (oldStop == null || n < oldStop) localExcluded.add(n);
        }
      }
      for (final n in localExcluded) {
        final relative = offsets[entry.key]! + n - index;
        if (relative > 0) excluded.add(relative);
      }
      draft.patch(item, {
        'stop_before': oldStop == null || entry.value < oldStop
            ? entry.value
            : oldStop,
        'excluded_indices': localExcluded.toList()..sort(),
      });
    }
    for (final item in snapshot.todos) {
      final cutoff = cutoffs[item.data['series_id']];
      if (cutoff != null &&
          item.id != except &&
          (item.data['occurrence_index']! as int) >= cutoff &&
          {'done', 'cancelled'}.contains(item.data['status'])) {
        final relative =
            offsets[item.data['series_id']]! +
            (item.data['occurrence_index']! as int) -
            index;
        if (relative > 0) excluded.add(relative);
      }
      if (cutoff != null &&
          item.id != except &&
          (item.data['occurrence_index']! as int) >= cutoff &&
          {'pending', 'inProgress'}.contains(item.data['status'])) {
        draft.delete(item);
      }
    }
    return excluded;
  }
}
