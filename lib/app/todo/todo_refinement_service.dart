import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:towork/l10n/strings.dart';

import '../../core/ai/brand_logos.dart';
import '../../core/ai/model_identity.dart';
import '../../data/local/app_database.dart';
import '../../data/local/todo_refinement_executor.dart';
import '../../data/local/workspace_command_store.dart';
import '../../domain/ai/model_gateway.dart';
import '../../domain/ai/model_transmission.dart';
import '../../domain/capture/capture_models.dart';
import '../../domain/settings/model_accounts.dart';
import '../../domain/settings/model_settings.dart';
import '../../domain/settings/model_settings_service.dart';
import '../../domain/todo/todo_refinement.dart';
import '../../domain/workspace/workspace_commands.dart';
import '../local_database_provider.dart';
import '../local_workspace_session.dart';
import '../model_settings_provider.dart';
import '../workspace_clock.dart';

export 'todo_refinement_capture_bridge.dart';

typedef TodoRefinementModelTarget = ({
  int version,
  String? label,
  AiBrand brand,
});

TodoRefinementModelTarget _resolveRefinementModelTarget(
  ModelAccountsSnapshot snapshot,
) {
  final config = snapshot.configuration;
  final account = snapshot.active;
  if (account != null &&
      account.matchesConnection(config.profile, config.credentialRef)) {
    return (
      version: config.version,
      label: snapshot.connectionModel(account),
      brand: account.iconFor(),
    );
  }
  return (
    version: config.version,
    label: config.credentialRef == null ? null : config.profile.model,
    brand: modelBrand(config.profile.product, config.profile.model, const {}),
  );
}

class _InFlightRefinement {
  final ModelCancellation cancel = ModelCancellation();
  bool committing = false;
}

/// Coordinates user-initiated task refinement across the configured
/// [ModelGateway], outbound transmission consent, configuration version locks,
/// and [SqliteTodoRefinementExecutor] FC1 atomic adoption.
class TodoRefinementService {
  TodoRefinementService({
    required AppDatabase db,
    required ModelSettingsService settings,
    this.session,
    TodoRefinementExecutor? executor,
    ModelGateway? gateway,
    DateTime Function()? clock,
  }) : _db = db,
       _settings = settings,
       _gateway = gateway ?? settings.gateway,
       _clock = clock ?? DateTime.now,
       _executor = executor ?? SqliteTodoRefinementExecutor(db, clock: clock);

  final AppDatabase _db;
  final ModelSettingsService _settings;
  final ModelGateway _gateway;
  final DateTime Function() _clock;
  final LocalWorkspaceSession? session;
  final TodoRefinementExecutor _executor;

  final Map<String, _InFlightRefinement> _active = {};
  final Set<String> _settledSuggestionIds = {};

  bool isSettled(String suggestionId) =>
      _settledSuggestionIds.contains(suggestionId);

  bool cancelRequest(String requestId) {
    final running = _active[requestId];
    if (running == null || running.committing || running.cancel.isCancelled) {
      return false;
    }
    running.cancel.cancel();
    return true;
  }

  void dispose() {
    for (final id in _active.keys.toList()) {
      cancelRequest(id);
    }
  }

  Future<TodoRefinementSuggestion> requestSuggestion({
    required CaptureRefinementTarget target,
    required TodoRefinementKind kind,
    int? expectedConfigVersion,
    String? requestId,
    String? replyLanguage,
  }) async {
    final id = requestId ?? newWorkspaceId('refine');
    final activeReq = _InFlightRefinement();
    _active[id] = activeReq;
    final cancel = activeReq.cancel;

    try {
      final request = TodoRefinementRequest(
        requestId: id,
        kind: kind,
        items: target.items,
        captureId: target.captureId.isEmpty ? null : target.captureId,
        sourceOperationId: target.operationId.isEmpty
            ? null
            : target.operationId,
        expectedConfigVersion: expectedConfigVersion,
        replyLanguage: replyLanguage ?? strings.localeName,
      );

      final credential = await prepareModelTransmission(
        cancel,
        () =>
            _settings.runtimeCredential(expectedVersion: expectedConfigVersion),
      );
      final configVersion = credential.configuration.version;
      final profile = credential.configuration.profile.copyWith(
        revision: configVersion,
      );

      final preflight = await prepareModelTransmission(
        cancel,
        () => _executor.preparePreflight(
          request,
          profile: profile,
          configVersion: configVersion,
        ),
      );

      var beforeSendReached = false;
      Future<void> validateBeforeSend() async {
        beforeSendReached = true;
        final current = await _settings.runtimeCredential(
          expectedVersion: configVersion,
        );
        if (current.configuration.credentialRef !=
                credential.configuration.credentialRef ||
            current.secret != credential.secret) {
          throw const TodoRefinementException(
            TodoRefinementFailureReason.configurationChanged,
          );
        }
        await _executor.verifyBeforeSend(preflight.request, profile: profile);
      }

      final ModelCompleted completion;
      try {
        completion = await _collectToolCompletion(
          request: preflight.modelRequest,
          apiKey: credential.secret,
          cancel: cancel,
          beforeSend: validateBeforeSend,
        );
      } on ModelFailure catch (error) {
        if (error.code == ModelFailureCode.cancelled &&
            !cancel.isCancelled &&
            !beforeSendReached) {
          throw const TodoRefinementException(
            TodoRefinementFailureReason.consentDenied,
          );
        }
        throw TodoRefinementException(_mapFailure(error, cancel));
      }

      cancel.checkCancelled();
      activeReq.committing = true;
      final suggestion = await _executor.finalizeSuggestion(
        preflight.request,
        profile: profile,
        configVersion: configVersion,
        completion: completion,
      );
      if (_settledSuggestionIds.contains(suggestion.suggestionId)) {
        throw const TodoRefinementException(
          TodoRefinementFailureReason.duplicateAdoption,
        );
      }
      return suggestion;
    } on TodoRefinementException {
      rethrow;
    } on SettingsFailure catch (error) {
      throw TodoRefinementException(switch (error.code) {
        SettingsFailureCode.missingKey =>
          TodoRefinementFailureReason.missingKey,
        SettingsFailureCode.conflict =>
          TodoRefinementFailureReason.configurationChanged,
        _ => TodoRefinementFailureReason.accountRestricted,
      });
    } on ModelFailure catch (error) {
      throw TodoRefinementException(_mapFailure(error, cancel));
    } on WorkspaceFailure catch (error) {
      throw TodoRefinementException(switch (error.code) {
        WorkspaceFailureCode.versionConflict =>
          TodoRefinementFailureReason.versionConflict,
        WorkspaceFailureCode.notFound =>
          TodoRefinementFailureReason.sourceMissing,
        _ => TodoRefinementFailureReason.invalidSuggestion,
      });
    } finally {
      if (identical(_active[id], activeReq)) {
        _active.remove(id);
      }
    }
  }

  Future<TodoRefinementAdoptionResult> adoptSuggestion(
    TodoRefinementSuggestion suggestion, {
    String? expectedSuggestionId,
    String? expectedProposalDigest,
    List<String>? selectedToolCallIds,
  }) async {
    final targetId = expectedSuggestionId ?? suggestion.suggestionId;
    if (targetId != suggestion.suggestionId) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.invalidSuggestion,
      );
    }
    if (_settledSuggestionIds.contains(suggestion.suggestionId)) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.duplicateAdoption,
      );
    }

    Future<TodoRefinementAdoptionResult> runCommit() async {
      final result = await _executor.commitDecision(
        suggestion,
        expectedSuggestionId: targetId,
        expectedProposalDigest: expectedProposalDigest,
        selectedToolCallIds: selectedToolCallIds,
        reject: false,
      );
      _settledSuggestionIds.add(suggestion.suggestionId);
      session?.accept(WorkspaceSnapshot(result!.receipt.affected));
      return result!;
    }

    final localSession = session;
    return localSession == null
        ? runCommit()
        : localSession.foreground(runCommit);
  }

  Future<void> rejectSuggestion(
    TodoRefinementSuggestion suggestion, {
    String? expectedSuggestionId,
    String? expectedProposalDigest,
    List<String>? selectedToolCallIds,
  }) async {
    final targetId = expectedSuggestionId ?? suggestion.suggestionId;
    if (targetId != suggestion.suggestionId) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.invalidSuggestion,
      );
    }
    if (_settledSuggestionIds.contains(suggestion.suggestionId)) {
      return;
    }
    await _executor.commitDecision(
      suggestion,
      expectedSuggestionId: targetId,
      expectedProposalDigest: expectedProposalDigest,
      selectedToolCallIds: selectedToolCallIds,
      reject: true,
    );
    _settledSuggestionIds.add(suggestion.suggestionId);
  }

  Future<void> undoAdoption(WorkspaceReceipt receipt) async {
    final undoId = newWorkspaceId('undo');
    final localSession = session;
    if (localSession != null) {
      await localSession.undo(receipt.changesetId, undoId);
      return;
    }
    await SqliteWorkspaceCommandStore(
      _db,
      clock: _clock,
    ).undo(receipt.changesetId, operationId: undoId);
  }

  Future<ModelCompleted> _collectToolCompletion({
    required ModelRequest request,
    required String apiKey,
    required ModelCancellation cancel,
    required Future<void> Function() beforeSend,
  }) async {
    final gateway = _gateway;
    Stream<ModelEvent> stream;
    if (gateway is DeferredModelGateway) {
      stream = gateway.stream(
        request,
        apiKey: apiKey,
        cancellation: cancel,
        beforeSend: beforeSend,
      );
    } else {
      await prepareModelTransmission(cancel, beforeSend);
      stream = gateway.stream(request, apiKey: apiKey, cancellation: cancel);
    }
    await for (final event in stream) {
      cancel.checkCancelled();
      if (event is! ModelCompleted) continue;
      final calls = event.assistantMessage['tool_calls'];
      if (event.finishReason != 'tool_calls' ||
          calls is! List ||
          calls.isEmpty) {
        throw const TodoRefinementException(
          TodoRefinementFailureReason.invalidSuggestion,
        );
      }
      return event;
    }
    throw const ModelFailure(ModelFailureCode.truncated);
  }

  static TodoRefinementFailureReason _mapFailure(
    ModelFailure failure,
    ModelCancellation cancel,
  ) {
    if (cancel.configurationChanged ||
        failure.code == ModelFailureCode.configuration) {
      return TodoRefinementFailureReason.configurationChanged;
    }
    return switch (failure.code) {
      ModelFailureCode.authentication || ModelFailureCode.forbidden =>
        TodoRefinementFailureReason.accountRestricted,
      ModelFailureCode.rateLimited => TodoRefinementFailureReason.rateLimited,
      ModelFailureCode.quota => TodoRefinementFailureReason.quotaExhausted,
      ModelFailureCode.network ||
      ModelFailureCode.timeout => TodoRefinementFailureReason.networkOrTimeout,
      ModelFailureCode.provider || ModelFailureCode.unavailableModel =>
        TodoRefinementFailureReason.providerUnavailable,
      ModelFailureCode.cancelled => TodoRefinementFailureReason.cancelled,
      _ => TodoRefinementFailureReason.invalidSuggestion,
    };
  }
}

final todoRefinementServiceOverrideProvider = Provider<TodoRefinementService?>(
  (_) => null,
);

final todoRefinementAvailableProvider = Provider<bool>(
  (ref) =>
      ref.watch(todoRefinementServiceOverrideProvider) != null ||
      ref.watch(localWorkspaceSessionProvider) != null,
);

final todoRefinementServiceProvider = FutureProvider<TodoRefinementService?>((
  ref,
) async {
  final override = ref.watch(todoRefinementServiceOverrideProvider);
  if (override != null) return override;
  final session = ref.watch(localWorkspaceSessionProvider);
  if (session == null) return null;
  TodoRefinementService? service;
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    service?.dispose();
  });
  final (db, settings) = await (
    ref.watch(localDatabaseProvider.future),
    ref.watch(modelSettingsServiceProvider.future),
  ).wait;
  if (disposed) return null;
  return service = TodoRefinementService(
    db: db,
    settings: settings,
    session: session,
    clock: ref.watch(workspaceNowProvider),
  );
});

final todoRefinementModelTargetProvider =
    Provider<AsyncValue<TodoRefinementModelTarget>?>((ref) {
      if (!ref.watch(todoRefinementAvailableProvider)) return null;
      if (ref.watch(localWorkspaceSessionProvider) == null) {
        return const AsyncData((
          version: 1,
          label: 'Model',
          brand: AiBrand.compatible,
        ));
      }
      return ref.watch(
        modelAccountsProvider.select(
          (value) => value.whenData(_resolveRefinementModelTarget),
        ),
      );
    });
