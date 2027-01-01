import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../workspace/workspace_commands.dart';
import '../workspace/workspace_validation.dart';
import 'recurrence_rule.dart';
import 'recurrence_schedule.dart';
import 'recurrence_draft.dart';
import 'routine_plans.dart';
import 'routine_policy.dart';

export 'routine_plans.dart' show keepRoutineField;
export 'routine_policy.dart'
    show RoutineCatchUp, RoutineConfig, RoutinePauseInterval, RoutineSkipRecord;
export 'routine_series_actions.dart' show RoutineRecurrencePlans;

enum RecurrenceScope { current, currentAndFuture }

/// Pure plans are prepared from the displayed snapshot. Keep the returned
/// command intact when retrying; the shared store owns CAS, atomicity and undo.
class RecurrencePlans {
  RecurrencePlans(this.snapshot, {required this.now});
  final WorkspaceSnapshot snapshot;
  final DateTime now;

  static String seriesIdFor(String operationId) =>
      'series_${sha256.convert(utf8.encode(operationId))}';
  static String _key(RecurrenceOccurrence occurrence) =>
      occurrence.nominal.toIso8601String().replaceFirst(RegExp(r'Z$'), '');
  static const _identity = {
    'series_id': null,
    'occurrence_key': null,
    'occurrence_index': null,
    'occurrence_at': null,
  };
  static const editableFields = _editable;
  static const _editable = {
    'steps',
    'title',
    'note',
    'priority',
    'due_at',
    'remind_at',
    'remind_rules',
    'category_id',
    'tags',
    'sort_order',
    'repeat_rule',
    'repeat_timezone',
  };

  WorkspaceEntity _todo(String id) => _entity(WorkspaceEntityKind.todo, id);
  WorkspaceEntity _entity(WorkspaceEntityKind kind, String id) {
    final item = snapshot.find(kind, id);
    if (item == null || item.isDeleted) {
      throw WorkspaceFailure(WorkspaceFailureCode.notFound, entityId: id);
    }
    return item;
  }

  Never _invalid() =>
      throw const WorkspaceFailure(WorkspaceFailureCode.validation);

  Map<String, Object?> templateFor(
    Map<String, Object?> data,
    String rule,
    String zone,
  ) => _template(data, rule, zone);

  Map<String, Object?> _template(
    Map<String, Object?> data,
    String rule,
    String zone,
  ) => {
    ...data,
    ..._identity,
    'status': 'pending',
    'completed_at': null,
    'cancelled_at': null,
    if (data['steps'] case final List<Object?> steps)
      'steps': [
        for (final step in steps)
          {...(step as Map<String, Object?>), 'done': false},
      ],
    'due_at': null,
    'remind_at': null,
    'repeat_rule': rule,
    'repeat_timezone': zone,
    // Absolute reminders refer to one instant; only relative reminders recur.
    'remind_rules': [
      for (final raw in data['remind_rules']! as List)
        if ((raw as Map)['offset_minutes'] != null) raw,
    ],
  };

  RecurrenceSchedule _schedule(Map<String, Object?> series) {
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

  WorkspaceCommand start(
    String todoId, {
    required String rule,
    required String timezone,
    required String operationId,
    required DateTime through,
    RoutineConfig? routine,
    int limit = 64,
  }) {
    final todo = _todo(todoId);
    if (todo.data['series_id'] != null || todo.data['due_at'] == null) {
      _invalid();
    }
    final draft = RecurrenceDraft(snapshot, now);
    final seriesId = seriesIdFor(operationId);
    final data = <String, Object?>{
      ...seriesDefaults,
      'rule': rule,
      'timezone': timezone,
      'anchor_at': todo.data['due_at'],
      'template': _template(todo.data, rule, timezone),
      if (routine != null && !routine.isDefault) 'routine': routine.toJson(),
    };
    final first = _schedule(data).occurrences(limit: 1);
    if (first.isEmpty) _invalid();
    data['cursor_at'] = first.single.dueAt.toIso8601String();
    data['cursor_index'] = 0;
    draft.create(WorkspaceEntityKind.series, seriesId, data);
    draft.patch(todo, {
      'repeat_rule': rule,
      'repeat_timezone': timezone,
      ..._instance(seriesId, first.single),
    });
    _generate(draft, seriesId, through, limit);
    return draft.command(operationId)!;
  }

  Map<String, Object?> instanceFor(
    String seriesId,
    RecurrenceOccurrence occurrence,
  ) => _instance(seriesId, occurrence);

  void generateInto(
    RecurrenceDraft draft,
    String id,
    DateTime through,
    int limit,
  ) => _generate(draft, id, through, limit);

  ({int? count, String? until}) effectiveEndOf(WorkspaceEntity series) =>
      RoutinePlanOps.effectiveEnd(snapshot, series);

  Set<int> truncateAt(
    RecurrenceDraft draft,
    WorkspaceEntity series,
    int index, {
    required String except,
  }) => RoutinePlanOps.truncate(snapshot, draft, series, index, except: except);

  Map<String, Object?> _instance(
    String seriesId,
    RecurrenceOccurrence occurrence,
  ) => {
    'series_id': seriesId,
    'occurrence_key': _key(occurrence),
    'occurrence_index': occurrence.index,
    'occurrence_at': occurrence.dueAt.toIso8601String(),
  };

  /// At most [limit] new slots per transaction. Call again from a fresh snapshot
  /// until no plan is returned; the cursor is advanced in the same transaction.
  WorkspaceCommand? materialize(
    String seriesId, {
    required DateTime through,
    required String operationId,
    int limit = 64,
  }) {
    _entity(WorkspaceEntityKind.series, seriesId);
    final draft = RecurrenceDraft(snapshot, now);
    _generate(draft, seriesId, through, limit);
    return draft.command(operationId, source: 'system');
  }

  void _generate(
    RecurrenceDraft draft,
    String id,
    DateTime through,
    int limit,
  ) {
    if (limit < 1 || limit > 400) _invalid();
    final series = draft.get(WorkspaceEntityKind.series, id);
    final cursor = series.data['cursor_index']! as int;
    final stop = series.data['stop_before'] as int?;
    final routine = RoutineConfig.fromSeries(series.data);
    final openPause = routine.openPause;
    final excludedSet = (series.data['excluded_indices']! as List)
        .cast<int>()
        .toSet();
    final skipsByIndex = {for (final s in routine.skips) s.index: s.reason};
    final beforeExcludedLen = excludedSet.length;
    final beforeSkipsLen = skipsByIndex.length;

    final rawDates = (stop != null && cursor >= stop - 1)
        ? const <RecurrenceOccurrence>[]
        : _schedule(series.data).occurrences(
            after: series.data['cursor_at'] == null
                ? null
                : DateTime.parse(series.data['cursor_at']! as String),
            before: through,
            limit: limit,
          );
    final dates = <RecurrenceOccurrence>[];
    for (final occurrence in rawDates) {
      if (stop != null && occurrence.index >= stop) break;
      if (openPause != null && occurrence.index >= openPause.fromIndex) break;
      dates.add(occurrence);
    }

    RoutinePlanOps.applyCatchUpLatest(
      draft: draft,
      series: series,
      routine: routine,
      batchDates: dates,
      excludedSet: excludedSet,
      skipsByIndex: skipsByIndex,
      now: now,
    );

    final known = {
      for (final e in draft.entities.values.where(
        (e) => e.kind == WorkspaceEntityKind.todo && e.data['series_id'] == id,
      ))
        e.data['occurrence_key']: e,
    };
    RecurrenceOccurrence? last;
    for (final occurrence in dates) {
      final previous = known[_key(occurrence)];
      // Tombstones and paused intervals preserve durable slot decisions.
      if (excludedSet.contains(occurrence.index) ||
          routine.isPausedIndex(occurrence.index)) {
        last = occurrence;
        continue;
      }
      if (previous == null) {
        draft.create(WorkspaceEntityKind.todo, occurrence.stableId(id), {
          ...(series.data['template']! as Map<String, Object?>),
          ..._instance(id, occurrence),
          'due_at': occurrence.dueAt.toIso8601String(),
        });
      } else if (previous.data['occurrence_index'] != occurrence.index) {
        _invalid();
      }
      last = occurrence;
    }
    final skipsChanged =
        excludedSet.length != beforeExcludedLen ||
        skipsByIndex.length != beforeSkipsLen;
    if (last != null || skipsChanged) {
      final hasRoutine =
          series.data.containsKey('routine') || skipsByIndex.isNotEmpty;
      draft.patch(series, {
        if (last != null) ...{
          'cursor_at': last.dueAt.toIso8601String(),
          'cursor_index': last.index,
        },
        if (skipsChanged) 'excluded_indices': excludedSet.toList()..sort(),
        if (skipsChanged && hasRoutine)
          'routine': routine
              .copyWith(
                skips: [
                  for (final k in (skipsByIndex.keys.toList()..sort()))
                    RoutineSkipRecord(index: k, reason: skipsByIndex[k]!),
                ],
              )
              .toJson(),
      });
    }
  }

  WorkspaceCommand complete(
    String todoId, {
    required String operationId,
    bool completed = true,
  }) {
    final draft = RecurrenceDraft(snapshot, now);
    draft.patch(_todo(todoId), {'status': completed ? 'done' : 'pending'});
    // Idempotent completion callers still receive a versioned receipt.
    return draft.command(operationId, keepNoop: true)!;
  }

  WorkspaceCommand edit(
    String todoId,
    Map<String, Object?> patch, {
    required RecurrenceScope scope,
    required String operationId,
    required DateTime through,
    int limit = 64,
  }) {
    if (patch.isEmpty || patch.keys.any((key) => !_editable.contains(key))) {
      _invalid();
    }
    final todo = _todo(todoId);
    final id = todo.data['series_id'] as String?;
    if (id == null) _invalid();
    final draft = RecurrenceDraft(snapshot, now);
    if (scope == RecurrenceScope.current) {
      for (final key in ['repeat_rule', 'repeat_timezone']) {
        if (patch.containsKey(key) && patch[key] != todo.data[key]) _invalid();
      }
      draft.patch(todo, patch);
      return draft.command(operationId, keepNoop: true)!;
    }
    final oldSeries = _entity(WorkspaceEntityKind.series, id);
    final split = todo.data['occurrence_index']! as int;
    final previousStop = oldSeries.data['stop_before'] as int?;
    if (previousStop != null && split >= previousStop) _invalid();
    final excluded = truncateAt(draft, oldSeries, split, except: todo.id);
    if (patch.containsKey('repeat_rule') && patch['repeat_rule'] == null) {
      draft.patch(todo, {
        ...patch,
        ..._identity,
        'repeat_rule': null,
        'repeat_timezone': null,
      });
      return draft.command(operationId)!;
    }
    final oldRule = oldSeries.data['rule']! as String;
    var rule = patch['repeat_rule'] as String? ?? oldRule;
    // An explicitly changed COUNT starts at the selected occurrence. Otherwise
    // continue the original total, even when some instances were missed/deleted.
    if (!patch.containsKey('repeat_rule') || rule == oldRule) {
      final end = effectiveEndOf(oldSeries);
      final parts = oldRule
          .split(';')
          .where((p) => !p.startsWith('COUNT=') && !p.startsWith('UNTIL='))
          .toList();
      if (end.count != null) {
        if (end.count! <= split) _invalid();
        parts.add('COUNT=${end.count! - split}');
      } else if (end.until != null) {
        parts.add(end.until!);
      }
      rule = parts.join(';');
    }
    final zone = patch.containsKey('repeat_timezone')
        ? patch['repeat_timezone']
        : oldSeries.data['timezone'];
    final anchor = patch.containsKey('due_at')
        ? patch['due_at']
        : todo.data['occurrence_at'];
    if (zone is! String || anchor is! String) _invalid();
    final seriesId = seriesIdFor(operationId);
    final template = applyWorkspacePatch(
      WorkspaceEntityKind.todo,
      oldSeries.data['template']! as Map<String, Object?>,
      {...patch, 'repeat_rule': rule, 'repeat_timezone': zone},
      now,
    );
    final excludedList = excluded.toList()..sort();
    final splitRoutines = RoutinePlanOps.splitRoutine(
      oldSeries.data,
      split,
      excluded,
    );
    if (splitRoutines.parentRoutine != null) {
      draft.patch(oldSeries, {'routine': splitRoutines.parentRoutine});
    }
    final data = <String, Object?>{
      ...seriesDefaults,
      'rule': rule,
      'timezone': zone,
      'anchor_at': anchor,
      'template': _template(template, rule, zone),
      'parent_id': oldSeries.id,
      'fork_index': split,
      'excluded_indices': excludedList,
      if (splitRoutines.childRoutine != null)
        'routine': splitRoutines.childRoutine,
    };
    final first = _schedule(data).occurrences(limit: 1);
    if (first.isEmpty) _invalid();
    data['cursor_at'] = first.single.dueAt.toIso8601String();
    data['cursor_index'] = 0;
    draft.create(WorkspaceEntityKind.series, seriesId, data);
    draft.patch(todo, {
      ...patch,
      'repeat_rule': rule,
      'repeat_timezone': zone,
      ..._instance(seriesId, first.single),
    });
    _generate(draft, seriesId, through, limit);
    return draft.command(operationId)!;
  }

  WorkspaceCommand delete(
    String todoId, {
    required RecurrenceScope scope,
    required String operationId,
  }) {
    final todo = _todo(todoId);
    final draft = RecurrenceDraft(snapshot, now);
    if (scope == RecurrenceScope.currentAndFuture) {
      final id = todo.data['series_id'];
      if (id is! String) _invalid();
      final owner = _entity(WorkspaceEntityKind.series, id);
      final index = todo.data['occurrence_index']! as int;
      final stop = owner.data['stop_before'] as int?;
      if (stop != null && index >= stop) _invalid();
      truncateAt(draft, owner, index, except: todo.id);
    }
    draft.delete(todo);
    return draft.command(operationId)!;
  }
}
