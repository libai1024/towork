import '../ai/agent_run.dart';
import '../ai/model_gateway.dart';
import '../ai/permission_policy.dart';
import '../capture/capture_models.dart';
import '../models/todo.dart';
import '../workspace/workspace_commands.dart';
import '../workspace/workspace_validation.dart';

/// User-selected refinement actions for committed tasks (V2 2.1).
enum TodoRefinementKind { category, steps, split }

/// Typed failure reasons for optional refinement requests and FC1 adoption.
enum TodoRefinementFailureReason {
  missingKey,
  noActiveCategories,
  consentDenied,
  accountRestricted,
  configurationChanged,
  rateLimited,
  quotaExhausted,
  networkOrTimeout,
  providerUnavailable,
  invalidSuggestion,
  sourceUndone,
  sourceMissing,
  versionConflict,
  duplicateAdoption,
  cancelled,
  storageFailure,
}

class TodoRefinementException implements Exception {
  const TodoRefinementException(this.reason);

  final TodoRefinementFailureReason reason;

  @override
  String toString() => 'TodoRefinementException(${reason.name})';
}

/// Sanitized refinement request for 1..20 already committed tasks.
///
/// Never carries raw speech transcripts (`capture_log.raw_text`), notes, or
/// unrelated conversation history.
class TodoRefinementRequest {
  TodoRefinementRequest({
    required this.requestId,
    required this.kind,
    required List<CaptureRefinementItem> items,
    this.captureId,
    this.sourceOperationId,
    this.expectedConfigVersion,
    this.replyLanguage = 'zh',
  }) : items = List.unmodifiable(items) {
    validateWorkspaceId(requestId);
    if (captureId != null) validateWorkspaceId(captureId!);
    if (sourceOperationId != null) validateWorkspaceId(sourceOperationId!);
    if (this.items.isEmpty || this.items.length > 20) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.invalidSuggestion,
      );
    }
    final seen = <String>{};
    for (final item in this.items) {
      validateWorkspaceId(item.todoId);
      if (!seen.add(item.todoId) ||
          item.expectedVersion < 1 ||
          item.title.trim().isEmpty) {
        throw const TodoRefinementException(
          TodoRefinementFailureReason.invalidSuggestion,
        );
      }
    }
  }

  final String requestId;
  final TodoRefinementKind kind;
  final List<CaptureRefinementItem> items;
  final String? captureId;
  final String? sourceOperationId;
  final int? expectedConfigVersion;
  final String replyLanguage;

  TodoRefinementRequest withSource({
    String? captureId,
    String? sourceOperationId,
  }) => TodoRefinementRequest(
    requestId: requestId,
    kind: kind,
    items: items,
    captureId: captureId ?? this.captureId,
    sourceOperationId: sourceOperationId ?? this.sourceOperationId,
    expectedConfigVersion: expectedConfigVersion,
    replyLanguage: replyLanguage,
  );
}

/// Locally validated refinement suggestion bound to a specific proposal ID,
/// target task versions, model configuration revision, and source operation.
class TodoRefinementSuggestion {
  TodoRefinementSuggestion({
    required this.suggestionId,
    required this.proposalDigest,
    required this.requestId,
    required this.kind,
    required Map<String, int> targetVersions,
    required this.profile,
    required this.configVersion,
    required this.permissionAtProposal,
    required this.run,
    required List<JsonObject> calls,
    this.captureId,
    this.sourceOperationId,
  }) : targetVersions = Map.unmodifiable(targetVersions),
       calls = List.unmodifiable(calls.map(immutableJson)) {
    validateWorkspaceId(suggestionId);
    validateWorkspaceId(requestId);
    if (captureId != null) validateWorkspaceId(captureId!);
    if (sourceOperationId != null) validateWorkspaceId(sourceOperationId!);
    if (this.targetVersions.isEmpty ||
        this.calls.isEmpty ||
        configVersion < 1 ||
        run.status != AgentRunStatus.awaitingConfirmation ||
        run.proposal?['id'] != suggestionId ||
        run.proposal?['digest'] != proposalDigest) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.invalidSuggestion,
      );
    }
  }

  final String suggestionId;
  final String proposalDigest;
  final String requestId;
  final TodoRefinementKind kind;
  final String? captureId;
  final String? sourceOperationId;
  final Map<String, int> targetVersions;
  final ModelProfile profile;
  final int configVersion;
  final AiWritePermission permissionAtProposal;
  final AgentRun run;
  final List<JsonObject> calls;

  List<String> get toolCallIds => [
    for (final call in calls) call['tool_call_id']! as String,
  ];
}

class TodoRefinementAdoptionResult {
  TodoRefinementAdoptionResult({
    required this.suggestionId,
    required this.receipt,
    required List<Todo> affectedTodos,
  }) : affectedTodos = List.unmodifiable(affectedTodos);

  final String suggestionId;
  final WorkspaceReceipt receipt;
  final List<Todo> affectedTodos;
}

class TodoRefinementPreflight {
  const TodoRefinementPreflight({
    required this.request,
    required this.modelRequest,
    required this.configVersion,
    required this.permission,
  });

  final TodoRefinementRequest request;
  final ModelRequest modelRequest;
  final int configVersion;
  final AiWritePermission permission;
}

abstract interface class TodoRefinementExecutor {
  Future<TodoRefinementPreflight> preparePreflight(
    TodoRefinementRequest request, {
    required ModelProfile profile,
    required int configVersion,
  });

  Future<void> verifyBeforeSend(
    TodoRefinementRequest request, {
    required ModelProfile profile,
  });

  Future<TodoRefinementSuggestion> finalizeSuggestion(
    TodoRefinementRequest request, {
    required ModelProfile profile,
    required int configVersion,
    required ModelCompleted completion,
  });

  Future<TodoRefinementAdoptionResult?> commitDecision(
    TodoRefinementSuggestion suggestion, {
    required String expectedSuggestionId,
    String? expectedProposalDigest,
    List<String>? selectedToolCallIds,
    bool reject = false,
  });
}
