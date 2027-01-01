import '../workspace/workspace_commands.dart';
import '../workspace/workspace_validation.dart';
import 'recurrence_draft.dart';
import 'recurrence_plans.dart';
import 'routine_plans.dart';

extension RoutineRecurrencePlans on RecurrencePlans {
  Never _invalid() =>
      throw const WorkspaceFailure(WorkspaceFailureCode.validation);

  WorkspaceEntity _series(String id) {
    final item = snapshot.find(WorkspaceEntityKind.series, id);
    if (item == null || item.isDeleted) {
      throw WorkspaceFailure(WorkspaceFailureCode.notFound, entityId: id);
    }
    return item;
  }

  WorkspaceCommand create(
    Map<String, Object?> todoData, {
    required String todoId,
    required String rule,
    required String timezone,
    required String operationId,
    required DateTime through,
    RoutineConfig? routine,
    int limit = 64,
  }) {
    final draft = RecurrenceDraft(snapshot, now);
    draft.create(WorkspaceEntityKind.todo, todoId, todoData);
    final created = draft.get(WorkspaceEntityKind.todo, todoId);
    if (created.data['due_at'] == null) _invalid();
    final seriesId = RecurrencePlans.seriesIdFor(operationId);
    final data = <String, Object?>{
      ...seriesDefaults,
      'rule': rule,
      'timezone': timezone,
      'anchor_at': created.data['due_at'],
      'template': templateFor(created.data, rule, timezone),
      if (routine != null && !routine.isDefault) 'routine': routine.toJson(),
    };
    final first = RoutinePlanOps.scheduleOf(data).occurrences(limit: 1);
    if (first.isEmpty) _invalid();
    data['cursor_at'] = first.single.dueAt.toIso8601String();
    data['cursor_index'] = 0;
    draft.create(WorkspaceEntityKind.series, seriesId, data);
    draft.patch(created, {
      'repeat_rule': rule,
      'repeat_timezone': timezone,
      ...instanceFor(seriesId, first.single),
    });
    generateInto(draft, seriesId, through, limit);
    return draft.command(operationId)!;
  }

  WorkspaceCommand pause(
    String seriesId, {
    required int fromIndex,
    int? untilIndex,
    required String operationId,
  }) {
    final series = _series(seriesId);
    final stop = series.data['stop_before'] as int?;
    if (fromIndex < 0 ||
        (stop != null && fromIndex >= stop) ||
        (untilIndex != null &&
            (untilIndex <= fromIndex || (stop != null && untilIndex > stop)))) {
      _invalid();
    }
    final existingDone = snapshot.todos.any(
      (e) =>
          e.data['series_id'] == seriesId &&
          e.data['occurrence_index'] == fromIndex &&
          e.data['status'] == 'done',
    );
    if (existingDone) _invalid();
    final draft = RecurrenceDraft(snapshot, now);
    final routine = RoutineConfig.fromSeries(series.data);
    final pauses = RoutinePlanOps.mergePause(
      routine.pauses,
      RoutinePauseInterval(fromIndex: fromIndex, untilIndex: untilIndex),
    );
    draft.patch(series, {'routine': routine.copyWith(pauses: pauses).toJson()});
    return draft.command(operationId, keepNoop: true)!;
  }

  WorkspaceCommand resume(
    String seriesId, {
    int? fromIndex,
    required DateTime through,
    required String operationId,
    int limit = 64,
  }) {
    final series = _series(seriesId);
    final targetIndex =
        fromIndex ?? RoutinePlanOps.defaultResumeIndex(series.data, now);
    final draft = RecurrenceDraft(snapshot, now);
    final routine = RoutineConfig.fromSeries(series.data);
    final pauses = RoutinePlanOps.resumePausesAt(routine.pauses, targetIndex);
    draft.patch(series, {'routine': routine.copyWith(pauses: pauses).toJson()});
    generateInto(draft, seriesId, through, limit);
    return draft.command(operationId, keepNoop: true)!;
  }

  WorkspaceCommand skip(
    String seriesId, {
    required int occurrenceIndex,
    String reason = 'manual',
    required DateTime through,
    required String operationId,
    int limit = 64,
  }) {
    final series = _series(seriesId);
    final stop = series.data['stop_before'] as int?;
    if (occurrenceIndex < 0 || (stop != null && occurrenceIndex >= stop)) {
      _invalid();
    }
    final draft = RecurrenceDraft(snapshot, now);
    for (final todo in snapshot.todos) {
      if (todo.data['series_id'] == seriesId &&
          todo.data['occurrence_index'] == occurrenceIndex) {
        if (todo.data['status'] == 'done') _invalid();
        draft.delete(todo);
      }
    }
    final excluded =
        (series.data['excluded_indices']! as List).cast<int>().toSet()
          ..add(occurrenceIndex);
    final routine = RoutineConfig.fromSeries(series.data);
    final skips = {for (final s in routine.skips) s.index: s.reason};
    skips[occurrenceIndex] = reason;
    draft.patch(series, {
      'excluded_indices': excluded.toList()..sort(),
      'routine': routine
          .copyWith(
            skips: [
              for (final idx in (skips.keys.toList()..sort()))
                RoutineSkipRecord(index: idx, reason: skips[idx]!),
            ],
          )
          .toJson(),
    });
    generateInto(draft, seriesId, through, limit);
    return draft.command(operationId, keepNoop: true)!;
  }

  WorkspaceCommand updateRoutine(
    String seriesId, {
    Object? group = keepRoutineField,
    RoutineCatchUp? catchUp,
    int? leadDays,
    DateTime? through,
    required String operationId,
    int limit = 64,
  }) {
    final series = _series(seriesId);
    final draft = RecurrenceDraft(snapshot, now);
    final current = RoutineConfig.fromSeries(series.data);
    final routine = current.copyWith(
      group: identical(group, keepRoutineField) ? current.group : group,
      catchUp: catchUp,
      leadDays: leadDays,
    );
    draft.patch(series, {'routine': routine.toJson()});
    if (through != null && routine.catchUp == RoutineCatchUp.latest) {
      generateInto(draft, seriesId, through, limit);
    }
    return draft.command(operationId, keepNoop: true)!;
  }

  WorkspaceCommand editSeriesFrom(
    String seriesId, {
    required int fromIndex,
    required Map<String, Object?> patch,
    required String operationId,
    required DateTime through,
    int limit = 64,
  }) {
    if (patch.isEmpty ||
        patch.keys.any(
          (key) => !RecurrencePlans.editableFields.contains(key),
        )) {
      _invalid();
    }
    final oldSeries = _series(seriesId);
    for (final existing in snapshot.todos) {
      if (existing.data['series_id'] == seriesId &&
          existing.data['occurrence_index'] == fromIndex) {
        return edit(
          existing.id,
          patch,
          scope: RecurrenceScope.currentAndFuture,
          operationId: operationId,
          through: through,
          limit: limit,
        );
      }
    }
    final previousStop = oldSeries.data['stop_before'] as int?;
    if (fromIndex < 0 || (previousStop != null && fromIndex >= previousStop)) {
      _invalid();
    }
    final occ = RoutinePlanOps.occurrenceAt(oldSeries.data, fromIndex);
    if (occ == null) _invalid();
    final draft = RecurrenceDraft(snapshot, now);
    if (draft.entities.containsKey('todo:${occ.stableId(oldSeries.id)}')) {
      _invalid();
    }
    final excluded = truncateAt(draft, oldSeries, fromIndex, except: '');
    final oldRule = oldSeries.data['rule']! as String;
    var rule = patch['repeat_rule'] as String? ?? oldRule;
    if (!patch.containsKey('repeat_rule') || rule == oldRule) {
      final end = effectiveEndOf(oldSeries);
      final parts = oldRule
          .split(';')
          .where((p) => !p.startsWith('COUNT=') && !p.startsWith('UNTIL='))
          .toList();
      if (end.count != null) {
        if (end.count! <= fromIndex) _invalid();
        parts.add('COUNT=${end.count! - fromIndex}');
      } else if (end.until != null) {
        parts.add(end.until!);
      }
      rule = parts.join(';');
    }
    final zone =
        (patch.containsKey('repeat_timezone')
                ? patch['repeat_timezone']
                : oldSeries.data['timezone'])
            as String?;
    final anchor = (patch['due_at'] as String?) ?? occ.dueAt.toIso8601String();
    if (zone == null) _invalid();
    final newSeriesId = RecurrencePlans.seriesIdFor(operationId);
    final nextTemplate = applyWorkspacePatch(
      WorkspaceEntityKind.todo,
      oldSeries.data['template']! as Map<String, Object?>,
      {...patch, 'repeat_rule': rule, 'repeat_timezone': zone},
      now,
    );
    final splitRoutines = RoutinePlanOps.splitRoutine(
      oldSeries.data,
      fromIndex,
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
      'template': templateFor(nextTemplate, rule, zone),
      'parent_id': oldSeries.id,
      'fork_index': fromIndex,
      'excluded_indices': excluded.toList()..sort(),
      if (splitRoutines.childRoutine != null)
        'routine': splitRoutines.childRoutine,
    };
    final first = RoutinePlanOps.scheduleOf(data).occurrences(limit: 1);
    if (first.isEmpty) _invalid();
    data['cursor_at'] = first.single.dueAt.toIso8601String();
    data['cursor_index'] = 0;
    draft.create(WorkspaceEntityKind.series, newSeriesId, data);
    draft.create(WorkspaceEntityKind.todo, first.single.stableId(newSeriesId), {
      ...(data['template']! as Map<String, Object?>),
      ...instanceFor(newSeriesId, first.single),
      'due_at': first.single.dueAt.toIso8601String(),
    });
    generateInto(draft, newSeriesId, through, limit);
    return draft.command(operationId)!;
  }
}
