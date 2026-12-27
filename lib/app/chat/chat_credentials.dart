import 'dart:async';

import '../../data/local/app_preferences_store.dart';
import '../../domain/ai/model_gateway.dart';
import '../../domain/ai/model_router.dart';
import '../../domain/settings/model_settings.dart';
import '../local_chat_runtime.dart';

/// The selected connection and routing mode must still describe the same
/// user choice when the input (or a retry) is committed.
class ChatModelChoice {
  const ChatModelChoice(this.credential, {required this.automatic});

  final ModelRuntimeCredential credential;
  final bool automatic;

  static Future<ChatModelChoice> acquire(
    LocalChatRuntime runtime,
    ModelCancellation signal, {
    required FutureOr<bool> Function()? readAutomatic,
    required bool needsVision,
  }) async {
    final initial = await runtime.settings.store.readConfiguration();
    final automatic = await (readAutomatic?.call() ?? false);
    _checkCancellation(signal);
    if (!automatic) {
      final fixed = await runtime.settings.runtimeCredential(
        expectedVersion: initial.version,
      );
      _checkCancellation(signal);
      return ChatModelChoice(fixed, automatic: false);
    }
    final routed = await runtime.accounts.route(
      needsVision: needsVision,
      expectedVersion: initial.version,
      requireAutomatic: true,
      cancellation: signal,
    );
    _checkCancellation(signal);
    if (routed != null) {
      return ChatModelChoice(routed.credential, automatic: true);
    }
    final snapshot = await runtime.accounts.load();
    _checkCancellation(signal);
    if (!snapshot.accounts.any((account) => account.hasCredential)) {
      throw const SettingsFailure(SettingsFailureCode.missingKey);
    }
    throw AutomaticModelUnavailable(needsVision: needsVision);
  }

  /// Keep slow system key reads outside the transaction. A preference-only
  /// change can leave the configuration revision untouched.
  Future<T> commit<T>(
    LocalChatRuntime runtime,
    ModelCancellation signal,
    Future<T> Function() persist,
  ) => runtime.db.transaction(() async {
    final current = await runtime.db.readConfiguration();
    final mode = await SqliteAppPreferencesStore(runtime.db).loadOrCreate();
    _checkCancellation(signal);
    if (current.version != credential.configuration.version ||
        current.credentialRef != credential.configuration.credentialRef ||
        mode.autoRoute != automatic) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    final result = await persist();
    _checkCancellation(signal);
    return result;
  });

  static void _checkCancellation(ModelCancellation signal) {
    if (signal.isCancelled) {
      throw const ModelFailure(ModelFailureCode.cancelled);
    }
  }
}
