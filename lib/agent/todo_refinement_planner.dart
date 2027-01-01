import '../domain/ai/agent_run.dart';
import '../domain/ai/model_gateway.dart';
import '../domain/ai/permission_policy.dart';
import '../domain/models/todo_step.dart';
import '../domain/todo/todo_refinement.dart';
import '../domain/workspace/workspace_commands.dart';
import 'agent_tool_changes.dart';
import 'agent_tool_decision.dart';
import 'todo_agent_tools.dart';
import 'todo_refinement_request_builder.dart';

/// Pure planner and validator for V2 2.1 / 2.2 optional task refinement.
///
/// Reuses [TodoAgentTools.prepare], [AgentToolDecision.forRun], and
/// [AgentToolChanges.mutations] so every refinement suggestion enters the
/// exact same proposal digest, three-tier permission gate, and FC1 mutation
/// pipeline as standard Agent proposals without silently overwriting tasks.
abstract final class TodoRefinementPlanner {
  static const int maxSplitCreatesPerTask = 7;

  static ModelRequest buildModelRequest({
    required TodoRefinementRequest request,
    required ModelProfile profile,
    required WorkspaceSnapshot snapshot,
  }) => TodoRefinementRequestBuilder.build(
    request: request,
    profile: profile,
    snapshot: snapshot,
  );

  static TodoRefinementSuggestion prepareSuggestion({
    required TodoRefinementRequest request,
    required ModelProfile profile,
    required int configVersion,
    required ModelCompleted completion,
    required WorkspaceSnapshot snapshot,
    required AiWritePermission permission,
    required DateTime now,
    Duration? localOffset,
  }) {
    final targetEntities = TodoRefinementRequestBuilder.requireActiveTargets(
      request,
      snapshot,
    );
    final run = AgentRun(
      id: request.requestId,
      sessionId: 'ref_${request.requestId}',
      inputId: request.requestId,
      profile: profile,
      status: AgentRunStatus.generating,
      round: 1,
      history: [
        {'role': 'user', 'content': request.kind.name},
      ],
    );

    final JsonObject rawProposal;
    try {
      rawProposal = TodoAgentTools.prepare(
        run,
        completion,
        snapshot,
        now.toUtc(),
        localOffset: localOffset,
        reviewTodoWrites: true,
      );
    } on WorkspaceFailure catch (error) {
      throw TodoRefinementException(switch (error.code) {
        WorkspaceFailureCode.versionConflict =>
          TodoRefinementFailureReason.versionConflict,
        WorkspaceFailureCode.notFound =>
          TodoRefinementFailureReason.sourceMissing,
        _ => TodoRefinementFailureReason.invalidSuggestion,
      });
    } on AgentFailure {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.invalidSuggestion,
      );
    } on FormatException {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.invalidSuggestion,
      );
    }

    final normalizedProposal = _normalizeAndValidateProposal(
      proposal: rawProposal,
      request: request,
      targetEntities: targetEntities,
      snapshot: snapshot,
    );

    final readyRun = run.next(
      AgentRunStatus.ready,
      history: [...run.history, completion.assistantMessage],
      proposal: normalizedProposal,
      usage: [
        {'round': run.round, 'usage': completion.usage},
      ],
    );

    final initialDecision = AgentToolDecision.forRun(readyRun, null);
    final (:executing, :remaining) = initialDecision.select(permission);
    if (executing.isNotEmpty || remaining.isEmpty) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.invalidSuggestion,
      );
    }

    final awaitingRun = readyRun.next(AgentRunStatus.awaitingConfirmation);
    final calls = (normalizedProposal['calls']! as List).cast<JsonObject>();
    return TodoRefinementSuggestion(
      suggestionId: normalizedProposal['id']! as String,
      proposalDigest: normalizedProposal['digest']! as String,
      requestId: request.requestId,
      kind: request.kind,
      captureId: request.captureId,
      sourceOperationId: request.sourceOperationId,
      targetVersions: {
        for (final item in request.items) item.todoId: item.expectedVersion,
      },
      profile: profile,
      configVersion: configVersion,
      permissionAtProposal: permission,
      run: awaitingRun,
      calls: calls,
    );
  }

  /// Validates the explicit user approval/rejection against [suggestion] using
  /// [AgentToolDecision.forRun] and builds the atomic FC1 [WorkspaceCommand].
  static WorkspaceCommand? planAdoption({
    required TodoRefinementSuggestion suggestion,
    required String expectedSuggestionId,
    required AiWritePermission currentPermission,
    String? expectedProposalDigest,
    List<String>? selectedToolCallIds,
    bool reject = false,
  }) {
    if (expectedSuggestionId != suggestion.suggestionId) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.invalidSuggestion,
      );
    }
    final digest = expectedProposalDigest ?? suggestion.proposalDigest;
    if (digest != suggestion.proposalDigest) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.invalidSuggestion,
      );
    }
    final AgentToolDecision decision;
    try {
      decision = AgentToolDecision.forRun(
        suggestion.run,
        AgentApproval(
          runRevision: suggestion.run.revision,
          proposalId: expectedSuggestionId,
          digest: digest,
          selectedToolCallIds: selectedToolCallIds,
          reject: reject,
        ),
      );
    } on AgentFailure {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.invalidSuggestion,
      );
    }

    if (reject) return null;

    final (:executing, remaining: _) = decision.select(currentPermission);
    final mutations = <WorkspaceMutation>[
      for (final call in executing) ...AgentToolChanges.mutations(call),
    ];
    if (mutations.isEmpty) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.invalidSuggestion,
      );
    }

    return WorkspaceCommand(
      operationId: suggestion.suggestionId,
      source: 'agent',
      actions: mutations,
    );
  }

  static JsonObject _normalizeAndValidateProposal({
    required JsonObject proposal,
    required TodoRefinementRequest request,
    required Map<String, WorkspaceEntity> targetEntities,
    required WorkspaceSnapshot snapshot,
  }) {
    Never invalid() => throw const TodoRefinementException(
      TodoRefinementFailureReason.invalidSuggestion,
    );

    final rawCalls = (proposal['calls'] as List?)?.cast<JsonObject>();
    if (rawCalls == null || rawCalls.isEmpty) invalid();

    final activeCategoryIds = {
      for (final c in snapshot.categories)
        if (c.data['archived'] != true) c.id,
    };
    final primarySource = targetEntities[request.items.first.todoId]!;
    final inheritedSource =
        (primarySource.data['source'] as String?) ?? 'manual';
    final inheritedSourceMsg =
        primarySource.data['source_message_id'] as String?;

    var updateCount = 0;
    var createCount = 0;
    final normalizedCalls = <JsonObject>[];

    for (final call in rawCalls) {
      if (!AgentToolChanges.isWrite(call) || call['requires_review'] != true) {
        invalid();
      }
      final name = call['name'];
      final mutation = call['mutation'] as JsonObject?;
      final intent = call['intent_patch'] as JsonObject?;
      final after = call['after'] as JsonObject?;
      if (mutation == null || intent == null || after == null) invalid();

      if (name == 'todo_update') {
        updateCount++;
        final entityId = mutation['entity_id'] as String?;
        final target = entityId == null ? null : targetEntities[entityId];
        if (target == null || mutation['expected_version'] != target.version) {
          invalid();
        }
        _validateUpdateIntent(
          request.kind,
          intent,
          after,
          target,
          activeCategoryIds,
        );
        normalizedCalls.add(call);
      } else if (name == 'todo_create' &&
          request.kind == TodoRefinementKind.split) {
        createCount++;
        normalizedCalls.add(
          _normalizeCreateCall(
            call: call,
            mutation: mutation,
            intent: intent,
            after: after,
            activeCategoryIds: activeCategoryIds,
            inheritedSource: inheritedSource,
            inheritedSourceMsg: inheritedSourceMsg,
          ),
        );
      } else {
        invalid();
      }
    }

    final maxCreates = request.items.length * maxSplitCreatesPerTask;
    if (request.kind == TodoRefinementKind.split
        ? (updateCount == 0 || createCount == 0 || createCount > maxCreates)
        : (createCount != 0 || updateCount == 0)) {
      invalid();
    }

    final rebuilt = <String, Object?>{
      'id': proposal['id'],
      'run_id': proposal['run_id'],
      'round': proposal['round'],
      'calls': normalizedCalls,
    };
    return immutableJson({
      ...rebuilt,
      'digest': TodoAgentTools.digest(rebuilt),
    });
  }

  static void _validateUpdateIntent(
    TodoRefinementKind kind,
    JsonObject intent,
    JsonObject after,
    WorkspaceEntity target,
    Set<String> activeCategoryIds,
  ) {
    Never invalid() => throw const TodoRefinementException(
      TodoRefinementFailureReason.invalidSuggestion,
    );
    switch (kind) {
      case TodoRefinementKind.category:
        final catId = intent['category_id'];
        if (intent.length != 1 ||
            catId is! String ||
            !activeCategoryIds.contains(catId) ||
            catId == target.data['category_id']) {
          invalid();
        }
      case TodoRefinementKind.steps:
        if (intent.length != 1 || !intent.containsKey('steps')) invalid();
        final beforeSteps = TodoStep.decode(target.data['steps'] ?? const []);
        final afterSteps = TodoStep.decode(after['steps']);
        if (afterSteps.length <= beforeSteps.length) invalid();
        for (var i = 0; i < beforeSteps.length; i++) {
          if (afterSteps[i].id != beforeSteps[i].id ||
              afterSteps[i].title != beforeSteps[i].title ||
              afterSteps[i].done != beforeSteps[i].done) {
            invalid();
          }
        }
      case TodoRefinementKind.split:
        final title = intent['title'];
        if (intent.length != 1 || title is! String || title.trim().isEmpty) {
          invalid();
        }
    }
  }

  static JsonObject _normalizeCreateCall({
    required JsonObject call,
    required JsonObject mutation,
    required JsonObject intent,
    required JsonObject after,
    required Set<String> activeCategoryIds,
    required String inheritedSource,
    required String? inheritedSourceMsg,
  }) {
    const allowedKeys = {
      'title',
      'due_at',
      'category_id',
      'source',
      'source_message_id',
      'source_model',
      'source_provider',
    };
    final catId = intent['category_id'];
    if (intent.keys.any((k) => !allowedKeys.contains(k)) ||
        (catId != null &&
            (catId is! String || !activeCategoryIds.contains(catId)))) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.invalidSuggestion,
      );
    }
    JsonObject rewriteProvenance(JsonObject map) {
      final next = <String, Object?>{
        ...map,
        'source': inheritedSource,
        'source_message_id': inheritedSourceMsg,
      };
      if (inheritedSource != 'ai') {
        next.remove('source_model');
        next.remove('source_provider');
      }
      return next;
    }

    return {
      ...call,
      'after': rewriteProvenance(after),
      'intent_patch': rewriteProvenance(intent),
      'mutation': {
        ...mutation,
        'patch': rewriteProvenance(mutation['patch']! as JsonObject),
      },
    };
  }
}
