import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/todo.dart';
import '../recurrence/recurrence_plans.dart';
import '../recurrence/recurrence_rule.dart';
import '../recurrence/recurrence_schedule.dart';
import '../workspace/workspace_commands.dart';
import '../workspace/workspace_validation.dart';
import 'capture_models.dart';

/// Deterministic FC1-valid operation ID bound 1:1 to a [captureId].
String operationIdForCapture(String captureId) {
  final digest = sha256.convert(utf8.encode('capture:$captureId')).toString();
  return 'cap_${digest.substring(0, 40)}';
}

/// Multi-item append mutation whose canonical JSON digest stays independent of
/// current list length so retries after concurrent writes stay idempotent.
class CaptureAppendTodo extends WorkspaceMutation {
  CaptureAppendTodo({
    required String operationId,
    required this.itemOffset,
    required super.actionId,
    required super.entityId,
    required String title,
    List<RemindRule> remindRules = const [],
    DateTime? dueAt,
    String? categoryId,
    String? repeatRule,
    String? repeatTimezone,
    String? seriesId,
    String? occurrenceKey,
    int? occurrenceIndex,
    DateTime? occurrenceAt,
  }) : super(
         kind: WorkspaceEntityKind.todo,
         mutation: WorkspaceMutationKind.create,
         patch: {
           'title': title.trim(),
           'note': null,
           'priority': TodoPriority.none.name,
           'status': TodoStatus.pending.name,
           'remind_rules': [for (final rule in remindRules) rule.toJson()],
           'due_at': dueAt?.toUtc().toIso8601String(),
           'category_id': categoryId,
           'source': TodoSource.manual.name,
           'source_message_id': null,
           'repeat_rule': ?repeatRule,
           'repeat_timezone': ?repeatTimezone,
           'series_id': ?seriesId,
           'occurrence_key': ?occurrenceKey,
           'occurrence_index': ?occurrenceIndex,
           if (occurrenceAt != null)
             'occurrence_at': occurrenceAt.toUtc().toIso8601String(),
         },
       );

  final int itemOffset;

  @override
  Map<String, Object?> patchFor(WorkspaceSnapshot current) => {
    ...patch,
    'sort_order': current.todos.length + itemOffset,
  };

  @override
  Map<String, Object?> toJson() => {
    ...super.toJson(),
    'position': 'append',
    'offset': itemOffset,
  };
}

class PlannedCaptureItemLink {
  const PlannedCaptureItemLink({
    required this.itemIndex,
    required this.todoId,
    required this.parseStatus,
    this.seriesId,
    this.isPrimaryOccurrence = true,
  });

  final int itemIndex;
  final String todoId;
  final CaptureParseStatus parseStatus;
  final String? seriesId;
  final bool isPrimaryOccurrence;
}

class PlannedCaptureBatch {
  PlannedCaptureBatch({
    required this.captureId,
    required this.operationId,
    required this.command,
    required List<PlannedCaptureItemLink> links,
    required List<CaptureTimeClarification> clarifications,
  }) : links = List.unmodifiable(links),
       clarifications = List.unmodifiable(clarifications);

  final String captureId;
  final String operationId;
  final WorkspaceCommand command;
  final List<PlannedCaptureItemLink> links;
  final List<CaptureTimeClarification> clarifications;

  List<String> get primaryTodoIds => [
    for (final link in links)
      if (link.isPrimaryOccurrence) link.todoId,
  ];
}

/// Pure planner turning a finalized [CaptureParseResult] into one atomic FC1
/// [WorkspaceCommand], including 90-day materialization for recurring series.
PlannedCaptureBatch planCaptureBatch({
  required String captureId,
  required CaptureParseResult parsed,
  required DateTime now,
  String? categoryId,
}) {
  if (parsed.isEmpty) {
    throw const WorkspaceFailure(WorkspaceFailureCode.validation);
  }
  final operationId = operationIdForCapture(captureId);
  final actions = <WorkspaceMutation>[];
  final links = <PlannedCaptureItemLink>[];
  final clarifications = <CaptureTimeClarification>[];
  var actionCounter = 0;
  var sortOffset = 0;

  for (final candidate in parsed.candidates) {
    final remindRules = candidate.buildRemindRules(
      '${operationId}_${candidate.index}',
    );
    if (candidate.isRecurring &&
        candidate.dueAt != null &&
        !candidate.needsReview) {
      final seriesSeed = '${operationId}_s_${candidate.index}';
      final seriesId = RecurrencePlans.seriesIdFor(seriesSeed);
      final ruleText = candidate.repeatRule!;
      final zone = candidate.repeatTimezone!;
      final rule = RecurrenceRule.parse(ruleText);
      final anchorUtc = candidate.dueAt!.toUtc();
      final schedule = RecurrenceSchedule(
        rule: rule,
        anchor: anchorUtc,
        timezone: zone,
      );
      final through = (anchorUtc.isAfter(now.toUtc()) ? anchorUtc : now.toUtc())
          .add(const Duration(days: 90));
      var occurrences = schedule.occurrences(before: through, limit: 64);
      if (occurrences.isEmpty) {
        occurrences = schedule.occurrences(limit: 1);
      }
      if (occurrences.isEmpty) {
        throw const WorkspaceFailure(WorkspaceFailureCode.validation);
      }
      final last = occurrences.last;
      final template = <String, Object?>{
        ...todoDefaults,
        'title': candidate.title.trim(),
        'category_id': categoryId,
        'repeat_rule': ruleText,
        'repeat_timezone': zone,
        'remind_rules': [
          for (final r in remindRules)
            if (r.offsetMinutes != null) r.toJson(),
        ],
      };
      actions.add(
        WorkspaceMutation(
          actionId: 'a_${actionCounter++}',
          kind: WorkspaceEntityKind.series,
          entityId: seriesId,
          mutation: WorkspaceMutationKind.create,
          patch: {
            ...seriesDefaults,
            'rule': ruleText,
            'timezone': zone,
            'anchor_at': anchorUtc.toIso8601String(),
            'template': template,
            'cursor_at': last.dueAt.toUtc().toIso8601String(),
            'cursor_index': last.index,
          },
        ),
      );
      for (var j = 0; j < occurrences.length; j++) {
        final occ = occurrences[j];
        final todoId = j == 0
            ? '${operationId}_t_${candidate.index}'
            : occ.stableId(seriesId);
        final occKey = occ.nominal.toIso8601String().replaceFirst(
          RegExp(r'Z$'),
          '',
        );
        actions.add(
          CaptureAppendTodo(
            operationId: operationId,
            itemOffset: sortOffset++,
            actionId: 'a_${actionCounter++}',
            entityId: todoId,
            title: candidate.title,
            remindRules: remindRules,
            dueAt: occ.dueAt,
            categoryId: categoryId,
            repeatRule: ruleText,
            repeatTimezone: zone,
            seriesId: seriesId,
            occurrenceKey: occKey,
            occurrenceIndex: occ.index,
            occurrenceAt: occ.dueAt,
          ),
        );
        links.add(
          PlannedCaptureItemLink(
            itemIndex: candidate.index,
            todoId: todoId,
            parseStatus: candidate.parseStatus,
            seriesId: seriesId,
            isPrimaryOccurrence: j == 0,
          ),
        );
      }
    } else {
      final todoId = '${operationId}_t_${candidate.index}';
      actions.add(
        CaptureAppendTodo(
          operationId: operationId,
          itemOffset: sortOffset++,
          actionId: 'a_${actionCounter++}',
          entityId: todoId,
          title: candidate.title,
          remindRules: remindRules,
          dueAt: candidate.dueAt,
          categoryId: categoryId,
        ),
      );
      links.add(
        PlannedCaptureItemLink(
          itemIndex: candidate.index,
          todoId: todoId,
          parseStatus: candidate.parseStatus,
        ),
      );
      if (candidate.clarification != null) {
        clarifications.add(
          candidate.clarification!.bindTodo(id: todoId, version: 1),
        );
      }
    }
  }

  return PlannedCaptureBatch(
    captureId: captureId,
    operationId: operationId,
    command: WorkspaceCommand(operationId: operationId, actions: actions),
    links: links,
    clarifications: clarifications,
  );
}

/// Rehydrates a serialized [WorkspaceCommand] stored in `staged_command_json`
/// so retries across restarts or peer engines replay the exact request digest.
WorkspaceCommand decodeStagedWorkspaceCommand(String encoded) {
  final map = (jsonDecode(encoded) as Map).cast<String, Object?>();
  final rawActions = (map['actions']! as List).cast<Map<dynamic, dynamic>>();
  final operationId = map['operation_id']! as String;
  final actions = <WorkspaceMutation>[];
  for (final raw in rawActions) {
    final item = raw.cast<String, Object?>();
    if (item['position'] == 'append') {
      final patch = (item['patch']! as Map).cast<String, Object?>();
      actions.add(
        _RehydratedAppendMutation(
          actionId: item['action_id']! as String,
          entityId: item['entity_id']! as String,
          itemOffset: (item['offset'] as int?) ?? 0,
          patch: patch,
        ),
      );
    } else {
      actions.add(
        WorkspaceMutation(
          actionId: item['action_id']! as String,
          kind: WorkspaceEntityKind.values.byName(item['kind']! as String),
          entityId: item['entity_id']! as String,
          mutation: WorkspaceMutationKind.values.byName(
            item['mutation']! as String,
          ),
          expectedVersion: item['expected_version'] as int?,
          patch: (item['patch']! as Map).cast<String, Object?>(),
        ),
      );
    }
  }
  return WorkspaceCommand(
    operationId: operationId,
    source: (map['source'] as String?) ?? 'manual',
    actions: actions,
  );
}

class _RehydratedAppendMutation extends WorkspaceMutation {
  _RehydratedAppendMutation({
    required super.actionId,
    required super.entityId,
    required this.itemOffset,
    required super.patch,
  }) : super(
         kind: WorkspaceEntityKind.todo,
         mutation: WorkspaceMutationKind.create,
       );

  final int itemOffset;

  @override
  Map<String, Object?> patchFor(WorkspaceSnapshot current) => {
    ...patch,
    'sort_order': current.todos.length + itemOffset,
  };

  @override
  Map<String, Object?> toJson() => {
    ...super.toJson(),
    'position': 'append',
    'offset': itemOffset,
  };
}

/// Builds a targeted update command when the user answers a V2 1.4 time
/// clarification. Updates only the target task at [expectedVersion].
WorkspaceCommand planClarificationResolution({
  required String operationId,
  required String todoId,
  required int expectedVersion,
  required CaptureTimeClarification clarification,
  required CaptureTimeOption chosen,
}) {
  validateWorkspaceId(operationId);
  validateWorkspaceId(todoId);
  final patch = <String, Object?>{
    'title': clarification.resolvedTitle.trim(),
    'due_at': chosen.resolvedDueAt.toUtc().toIso8601String(),
    'remind_rules': clarification.remindOffsetMinutes == null
        ? const <Object?>[]
        : [
            RemindRule(
              id: '${operationId}_r0',
              offsetMinutes: clarification.remindOffsetMinutes,
            ).toJson(),
          ],
  };
  return WorkspaceCommand(
    operationId: operationId,
    actions: [
      WorkspaceMutation(
        actionId: 'a_0',
        kind: WorkspaceEntityKind.todo,
        entityId: todoId,
        mutation: WorkspaceMutationKind.update,
        expectedVersion: expectedVersion,
        patch: patch,
      ),
    ],
  );
}
