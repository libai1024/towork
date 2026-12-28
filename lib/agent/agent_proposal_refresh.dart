import 'dart:convert';

import '../domain/ai/agent_run.dart';
import '../domain/ai/approval_choice.dart';
import '../domain/ai/model_gateway.dart';
import '../domain/workspace/workspace_commands.dart';
import '../domain/workspace/workspace_validation.dart';
import 'agent_tool_changes.dart';
import 'business_agent_tools.dart';
import 'recurrence_agent_tools.dart';
import 'todo_agent_tools.dart';

/// Called only by an explicit refresh. A deleted target can be omitted from a
/// mixed proposal, but a changed schema, changed step list or recurrence plan
/// still has to pass the same full validation as a new proposal.
AgentRun refreshAgentProposal(
  AgentRun run,
  WorkspaceSnapshot snapshot,
  DateTime now,
) {
  final skipped = <JsonObject>[];
  final calls = <JsonObject>[];
  final entities = {...snapshot.entities};
  for (final call in (run.proposal!['calls']! as List).cast<JsonObject>()) {
    if (_missingTarget(call, snapshot)) {
      skipped.add(call);
      continue;
    }
    if (call['business_intent'] != null || call['table_intent'] != null) {
      calls.add(BusinessAgentTools.refresh(call, snapshot, now));
      continue;
    }
    if (call['recurrence_intent'] != null) {
      calls.add(RecurrenceAgentTools.refresh(call, snapshot, now));
      continue;
    }
    calls.add(AgentToolChanges.refreshTodo(call, snapshot, now));
  }
  if (calls.isEmpty) {
    throw const WorkspaceFailure(WorkspaceFailureCode.notFound);
  }
  final targets = <String>{};
  for (final call in calls) {
    for (final mutation in AgentToolChanges.mutations(call)) {
      if (!targets.add(mutation.key)) {
        throw const AgentFailure(AgentFailureCode.invalid);
      }
      entities[mutation.key] = AgentToolChanges.project(
        mutation,
        snapshot,
        now,
      );
    }
  }
  if (targets.length > 500) {
    throw const AgentFailure(AgentFailureCode.budget);
  }
  validateWorkspaceGraph(entities.values);
  final proposal = <String, Object?>{
    'id':
        'ap_${TodoAgentTools.digest({'refresh': run.proposal!['id'], 'revision': run.revision})}',
    'run_id': run.id,
    'round': run.round,
    'calls': calls,
  };
  if (utf8.encode(jsonEncode(proposal)).length > 2 * 1024 * 1024) {
    throw const AgentFailure(AgentFailureCode.budget);
  }

  return run.next(
    AgentRunStatus.awaitingConfirmation,
    proposal: {...proposal, 'digest': TodoAgentTools.digest(proposal)},
    history: [
      ...run.history,
      for (final call in skipped)
        {
          'role': 'tool',
          'tool_call_id': call['tool_call_id'],
          'content': jsonEncode({
            'status': 'not_executed',
            'reason': 'target_missing',
          }),
        },
    ],
    approvalChoices: [
      ...run.approvalChoices,
      for (final call in skipped)
        {...approvalChoice(call, rejected: false), 'skipped': true},
    ],
  );
}

bool _missingTarget(JsonObject call, WorkspaceSnapshot snapshot) {
  if (call['mutation'] == null ||
      call['recurrence_intent'] != null ||
      call['table_intent'] != null ||
      (call['business_intent'] == null && call['intent_patch'] == null)) {
    return false;
  }
  final action = AgentToolChanges.mutations(call).single;
  if (action.mutation == WorkspaceMutationKind.create ||
      (action.kind != WorkspaceEntityKind.todo &&
          action.kind != WorkspaceEntityKind.dataRow)) {
    return false;
  }
  final current = snapshot.find(action.kind, action.entityId);
  return current == null || current.isDeleted;
}
