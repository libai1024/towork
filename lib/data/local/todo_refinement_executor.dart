import 'dart:convert';

import 'package:drift/drift.dart' show Variable;

import '../../agent/todo_refinement_planner.dart';
import '../../domain/ai/model_gateway.dart';
import '../../domain/ai/model_router.dart';
import '../../domain/settings/app_preferences.dart';
import '../../domain/settings/model_settings.dart';
import '../../domain/todo/todo_refinement.dart';
import '../../domain/workspace/workspace_commands.dart';
import 'app_database.dart';
import 'app_preferences_store.dart';
import 'model_account_store.dart';
import 'workspace_command_store.dart';
import 'workspace_model_codec.dart';

/// SQLite-backed transactional refinement boundary (V2 2.1 / 2.2).
///
/// Keeps network calls outside SQLite transactions while verifying model
/// configuration versions, account cooldown/quota restrictions, three-tier
/// write permissions, original FC1 operation IDs, target task versions, and
/// suggestion ID uniqueness atomically at commit time.
class SqliteTodoRefinementExecutor implements TodoRefinementExecutor {
  SqliteTodoRefinementExecutor(this.db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final DateTime Function() _clock;

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on TodoRefinementException {
      rethrow;
    } on ModelFailure catch (error) {
      throw TodoRefinementException(_mapModelFailure(error.code));
    } on SettingsFailure catch (error) {
      throw TodoRefinementException(switch (error.code) {
        SettingsFailureCode.missingKey =>
          TodoRefinementFailureReason.missingKey,
        SettingsFailureCode.conflict =>
          TodoRefinementFailureReason.configurationChanged,
        _ => TodoRefinementFailureReason.accountRestricted,
      });
    } on PreferenceFailure {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.configurationChanged,
      );
    } on WorkspaceFailure catch (error) {
      throw TodoRefinementException(switch (error.code) {
        WorkspaceFailureCode.versionConflict =>
          TodoRefinementFailureReason.versionConflict,
        WorkspaceFailureCode.notFound =>
          TodoRefinementFailureReason.sourceMissing,
        WorkspaceFailureCode.idempotencyMismatch =>
          TodoRefinementFailureReason.duplicateAdoption,
        WorkspaceFailureCode.validation =>
          TodoRefinementFailureReason.invalidSuggestion,
        WorkspaceFailureCode.storageUnavailable =>
          TodoRefinementFailureReason.storageFailure,
      });
    } on Object {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.storageFailure,
      );
    }
  }

  @override
  Future<TodoRefinementPreflight> preparePreflight(
    TodoRefinementRequest request, {
    required ModelProfile profile,
    required int configVersion,
  }) => _guard(
    () => db.transaction(() async {
      await _verifyAccountAndSelection(
        profile: profile,
        configVersion: configVersion,
        expectedConfigVersion: request.expectedConfigVersion,
      );
      final resolved = await _resolveSourceIfOmitted(request);
      await _verifySourceOperation(
        resolved.sourceOperationId,
        resolved.items.map((item) => item.todoId),
        captureId: resolved.captureId,
      );
      final snapshot = await SqliteWorkspaceCommandStore(
        db,
        clock: _clock,
      ).load();
      final permission = (await SqliteAppPreferencesStore(
        db,
      ).loadOrCreate()).permission;
      final modelRequest = TodoRefinementPlanner.buildModelRequest(
        request: resolved,
        profile: profile,
        snapshot: snapshot,
      );
      return TodoRefinementPreflight(
        request: resolved,
        modelRequest: modelRequest,
        configVersion: configVersion,
        permission: permission,
      );
    }),
  );

  @override
  Future<void> verifyBeforeSend(
    TodoRefinementRequest request, {
    required ModelProfile profile,
  }) => _guard(
    () => db.transaction(() async {
      await _verifyAccountAndSelection(
        profile: profile,
        configVersion: profile.revision,
        expectedConfigVersion: request.expectedConfigVersion,
      );
      await _verifySourceOperation(
        request.sourceOperationId,
        request.items.map((item) => item.todoId),
        captureId: request.captureId,
      );
      final snapshot = await SqliteWorkspaceCommandStore(
        db,
        clock: _clock,
      ).load();
      for (final item in request.items) {
        _verifyTargetEntity(
          snapshot.find(WorkspaceEntityKind.todo, item.todoId),
          item.expectedVersion,
        );
      }
    }),
  );

  @override
  Future<TodoRefinementSuggestion> finalizeSuggestion(
    TodoRefinementRequest request, {
    required ModelProfile profile,
    required int configVersion,
    required ModelCompleted completion,
  }) => _guard(
    () => db.transaction(() async {
      await _requireModelSelection(profile);
      await _verifySourceOperation(
        request.sourceOperationId,
        request.items.map((item) => item.todoId),
        captureId: request.captureId,
      );
      final snapshot = await SqliteWorkspaceCommandStore(
        db,
        clock: _clock,
      ).load();
      final permission = (await SqliteAppPreferencesStore(
        db,
      ).loadOrCreate()).permission;
      final now = _clock();
      final suggestion = TodoRefinementPlanner.prepareSuggestion(
        request: request,
        profile: profile,
        configVersion: configVersion,
        completion: completion,
        snapshot: snapshot,
        permission: permission,
        now: now,
        localOffset: now.timeZoneOffset,
      );
      if (await _operationExists(suggestion.suggestionId)) {
        throw const TodoRefinementException(
          TodoRefinementFailureReason.duplicateAdoption,
        );
      }
      return suggestion;
    }),
  );

  @override
  Future<TodoRefinementAdoptionResult?> commitDecision(
    TodoRefinementSuggestion suggestion, {
    required String expectedSuggestionId,
    String? expectedProposalDigest,
    List<String>? selectedToolCallIds,
    bool reject = false,
  }) => _guard(() async {
    if (reject) {
      TodoRefinementPlanner.planAdoption(
        suggestion: suggestion,
        expectedSuggestionId: expectedSuggestionId,
        expectedProposalDigest: expectedProposalDigest,
        selectedToolCallIds: selectedToolCallIds,
        reject: true,
        currentPermission: suggestion.permissionAtProposal,
      );
      return null;
    }

    return db.transaction(() async {
      if (await _operationExists(suggestion.suggestionId)) {
        throw const TodoRefinementException(
          TodoRefinementFailureReason.duplicateAdoption,
        );
      }
      await _requireModelSelection(suggestion.profile);
      final currentPermission = (await SqliteAppPreferencesStore(
        db,
      ).loadOrCreate()).permission;
      final command = TodoRefinementPlanner.planAdoption(
        suggestion: suggestion,
        expectedSuggestionId: expectedSuggestionId,
        expectedProposalDigest: expectedProposalDigest,
        selectedToolCallIds: selectedToolCallIds,
        reject: false,
        currentPermission: currentPermission,
      )!;
      await _verifySourceOperation(
        suggestion.sourceOperationId,
        suggestion.targetVersions.keys,
        captureId: suggestion.captureId,
      );
      final commandStore = SqliteWorkspaceCommandStore(db, clock: _clock);
      final snapshot = await commandStore.load();
      for (final entry in suggestion.targetVersions.entries) {
        _verifyTargetEntity(
          snapshot.find(WorkspaceEntityKind.todo, entry.key),
          entry.value,
        );
      }
      final receipt = await commandStore.execute(command);
      return TodoRefinementAdoptionResult(
        suggestionId: suggestion.suggestionId,
        receipt: receipt,
        affectedTodos: [
          for (final entity in receipt.affected)
            if (entity.kind == WorkspaceEntityKind.todo && !entity.isDeleted)
              workspaceTodo(entity),
        ],
      );
    });
  });

  Future<void> _verifyAccountAndSelection({
    required ModelProfile profile,
    required int configVersion,
    int? expectedConfigVersion,
  }) async {
    if (expectedConfigVersion != null &&
        expectedConfigVersion != configVersion) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.configurationChanged,
      );
    }
    final store = SqliteModelAccountStore(db);
    await _requireModelSelection(profile);
    final accounts = await store.readAccounts();
    if (accounts.configuration.version != configVersion ||
        accounts.configuration.credentialRef == null) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.configurationChanged,
      );
    }
    final active = accounts.active;
    if (active != null) {
      final now = _clock().toUtc();
      if (active.coolingAt(now)) {
        throw TodoRefinementException(
          ModelRouter.isQuotaReason(active.cooldownReason)
              ? TodoRefinementFailureReason.quotaExhausted
              : TodoRefinementFailureReason.accountRestricted,
        );
      }
      if (active.quota?.currentAt(now).exhausted == true) {
        throw const TodoRefinementException(
          TodoRefinementFailureReason.quotaExhausted,
        );
      }
    }
  }

  Future<void> _requireModelSelection(ModelProfile profile) async {
    try {
      await SqliteModelAccountStore(db).requireSelection(profile);
    } on ModelFailure catch (error) {
      throw TodoRefinementException(
        error.code == ModelFailureCode.configuration
            ? TodoRefinementFailureReason.configurationChanged
            : _mapModelFailure(error.code),
      );
    }
  }

  void _verifyTargetEntity(WorkspaceEntity? entity, int expectedVersion) {
    if (entity == null || entity.isDeleted) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.sourceMissing,
      );
    }
    final status = entity.data['status'];
    if (entity.version != expectedVersion ||
        (status != 'pending' && status != 'inProgress')) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.versionConflict,
      );
    }
  }

  Future<bool> _operationExists(String operationId) async {
    final row = await db
        .customSelect(
          'SELECT 1 FROM workspace_operations WHERE operation_id = ? LIMIT 1',
          variables: [Variable<String>(operationId)],
        )
        .getSingleOrNull();
    return row != null;
  }

  Future<bool> _hasTable(String tableName) async {
    final row = await db
        .customSelect(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ? LIMIT 1",
          variables: [Variable<String>(tableName)],
        )
        .getSingleOrNull();
    return row != null;
  }

  Future<TodoRefinementRequest> _resolveSourceIfOmitted(
    TodoRefinementRequest request,
  ) async {
    if (request.sourceOperationId != null || request.items.isEmpty) {
      return request;
    }
    final primaryId = request.items.first.todoId;
    if (await _hasTable('capture_todo_links') &&
        await _hasTable('capture_log')) {
      final link = await db
          .customSelect(
            'SELECT capture_id, operation_id FROM capture_todo_links '
            'WHERE todo_id = ? AND deleted_at IS NULL LIMIT 1',
            variables: [Variable<String>(primaryId)],
          )
          .getSingleOrNull();
      if (link != null) {
        return request.withSource(
          captureId: request.captureId ?? link.read<String>('capture_id'),
          sourceOperationId: link.read<String>('operation_id'),
        );
      }
    }
    final candidates = await db
        .customSelect(
          'SELECT operation_id, receipt FROM workspace_operations '
          'WHERE receipt LIKE ? ORDER BY rowid DESC LIMIT 16',
          variables: [Variable<String>('%$primaryId%')],
        )
        .get();
    for (final row in candidates) {
      final opId = row.read<String>('operation_id');
      final decoded = jsonDecode(row.read<String>('receipt'));
      if (decoded is! Map) continue;
      final affected = decoded['affected'];
      if (affected is! List) continue;
      final touchesTodo = affected.any(
        (e) =>
            e is Map &&
            e['kind'] == 'todo' &&
            e['id'] == primaryId &&
            e['deleted_at'] == null,
      );
      if (touchesTodo && !await _isOperationUndone(opId)) {
        return request.withSource(sourceOperationId: opId);
      }
    }
    return request;
  }

  Future<void> _verifySourceOperation(
    String? sourceOperationId,
    Iterable<String> targetIds, {
    String? captureId,
  }) async {
    if (captureId != null && await _hasTable('capture_log')) {
      final log = await db
          .customSelect(
            'SELECT operation_id, commit_state, undone_at, deleted_at '
            'FROM capture_log WHERE capture_id = ? LIMIT 1',
            variables: [Variable<String>(captureId)],
          )
          .getSingleOrNull();
      if (log?.readNullable<int>('undone_at') != null) {
        throw const TodoRefinementException(
          TodoRefinementFailureReason.sourceUndone,
        );
      }
      if (log == null || log.readNullable<int>('deleted_at') != null) {
        throw const TodoRefinementException(
          TodoRefinementFailureReason.sourceMissing,
        );
      }
      final opId = log.read<String>('operation_id');
      if (sourceOperationId != null && opId != sourceOperationId) {
        throw const TodoRefinementException(
          TodoRefinementFailureReason.sourceMissing,
        );
      }
      if (log.read<String>('commit_state') != 'committed') {
        throw const TodoRefinementException(
          TodoRefinementFailureReason.sourceUndone,
        );
      }
    }

    if (sourceOperationId == null) return;
    // A valid receipt from a different capture must never authorize these IDs.
    final affected = await db
        .customSelect(
          "SELECT json_extract(item.value, '\$.id') AS id FROM workspace_operations AS op "
          "JOIN json_each(op.receipt, '\$.affected') AS item "
          "WHERE op.operation_id = ? AND json_extract(item.value, '\$.kind') = 'todo' "
          "AND json_extract(item.value, '\$.deleted_at') IS NULL",
          variables: [Variable<String>(sourceOperationId)],
        )
        .get();
    final owned = affected.map((row) => row.read<String>('id')).toSet();
    if (owned.isEmpty || !targetIds.every(owned.contains)) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.sourceMissing,
      );
    }
    if (await _isOperationUndone(sourceOperationId)) {
      throw const TodoRefinementException(
        TodoRefinementFailureReason.sourceUndone,
      );
    }
  }

  Future<bool> _isOperationUndone(String operationId) async {
    final direct = await db
        .customSelect(
          'SELECT 1 FROM workspace_operations WHERE undo_of = ? LIMIT 1',
          variables: [Variable<String>(operationId)],
        )
        .getSingleOrNull();
    if (direct != null) return true;
    final batchRows = await db
        .customSelect(
          'SELECT receipt FROM workspace_operations '
          'WHERE receipt LIKE ? LIMIT 16',
          variables: [Variable<String>('%"undo_of"%$operationId%')],
        )
        .get();
    for (final row in batchRows) {
      final decoded = jsonDecode(row.read<String>('receipt'));
      if (decoded is Map &&
          decoded['undo_of'] is List &&
          (decoded['undo_of'] as List).contains(operationId)) {
        return true;
      }
    }
    return false;
  }

  static TodoRefinementFailureReason _mapModelFailure(ModelFailureCode code) =>
      switch (code) {
        ModelFailureCode.configuration =>
          TodoRefinementFailureReason.configurationChanged,
        ModelFailureCode.authentication || ModelFailureCode.forbidden =>
          TodoRefinementFailureReason.accountRestricted,
        ModelFailureCode.rateLimited => TodoRefinementFailureReason.rateLimited,
        ModelFailureCode.quota => TodoRefinementFailureReason.quotaExhausted,
        ModelFailureCode.network || ModelFailureCode.timeout =>
          TodoRefinementFailureReason.networkOrTimeout,
        ModelFailureCode.cancelled => TodoRefinementFailureReason.cancelled,
        ModelFailureCode.protocol ||
        ModelFailureCode.truncated ||
        ModelFailureCode.outputLimit =>
          TodoRefinementFailureReason.invalidSuggestion,
        _ => TodoRefinementFailureReason.providerUnavailable,
      };
}
