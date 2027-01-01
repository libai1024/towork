import 'dart:async';

import '../../core/ai/model_account_labels.dart';
import '../../data/local/model_account_store.dart';
import '../../domain/ai/agent_run.dart';
import '../../domain/ai/context_window.dart';
import '../../domain/ai/model_gateway.dart';
import '../../domain/ai/model_router.dart';
import '../../domain/ai/model_transmission.dart';
import '../../domain/chat/local_chat.dart';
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
    required FutureOr<bool> Function() requiresVision,
    String? sessionId,
    AgentRun? resuming,
    int? expectedVersion,
    bool? expectedAutomatic,
  }) async {
    var available = true;
    Future<bool> canActivate() async => available =
        sessionId == null ||
        await runtime.persistence.canStart(sessionId, resuming: resuming);
    if (!await canActivate()) {
      throw const AgentFailure(AgentFailureCode.conflict);
    }
    signal.checkCancelled();
    final initial = await runtime.settings.store.readConfiguration();
    final automatic = await (readAutomatic?.call() ?? false);
    signal.checkCancelled();
    if ((expectedVersion != null && initial.version != expectedVersion) ||
        (expectedAutomatic != null && automatic != expectedAutomatic)) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    if (!automatic) {
      final fixed = await runtime.settings.runtimeCredential(
        expectedVersion: initial.version,
      );
      signal.checkCancelled();
      final profile = fixed.configuration.profile;
      if (profile.descriptor.preset(profile.model)?.vision == false &&
          await requiresVision()) {
        signal.checkCancelled();
        throw const SelectedModelCannotSeeImages();
      }
      return ChatModelChoice(fixed, automatic: false);
    }
    final needsVision = await requiresVision();
    signal.checkCancelled();
    final routed = await runtime.accounts.route(
      needsVision: needsVision,
      expectedVersion: initial.version,
      requireAutomatic: true,
      cancellation: signal,
      canActivate: sessionId == null ? null : canActivate,
    );
    signal.checkCancelled();
    if (!available) throw const AgentFailure(AgentFailureCode.conflict);
    if (routed != null) {
      return ChatModelChoice(routed.credential, automatic: true);
    }
    final snapshot = await runtime.accounts.load();
    signal.checkCancelled();
    if (!snapshot.accounts.any((account) => account.hasCredential)) {
      throw const SettingsFailure(SettingsFailureCode.missingKey);
    }
    throw AutomaticModelUnavailable(needsVision: needsVision);
  }

  /// Present any system prompt outside the transaction. While the user is
  /// deciding, another window can change the model or append an image.
  Future<LocalChatTurn> commitInput(
    LocalChatRuntime runtime,
    ModelCancellation signal,
    Future<LocalChatTurn> Function() persist,
  ) async {
    final config = credential.configuration;
    final profile = config.profile;
    final authorize = runtime.authorizeInput;
    if (authorize != null) {
      var name = productLabel(profile.product);
      if (profile.product == ProviderKind.custom) {
        final snapshot = await runtime.accounts.load();
        final active = snapshot.active;
        if (snapshot.configuration.version != config.version ||
            snapshot.configuration.credentialRef != config.credentialRef) {
          throw const SettingsFailure(SettingsFailureCode.conflict);
        }
        if (active != null &&
            active.matchesConnection(profile, config.credentialRef)) {
          name = snapshot.providerName(active);
        }
      }
      await prepareModelTransmission(
        signal,
        () => authorize(profile.completionsUri.origin, name),
      );
    }
    return commit(runtime, signal, () async {
      final turn = await persist();
      if (profile.descriptor.preset(profile.model)?.vision == false &&
          ContextWindow.hasImages(turn.run.history)) {
        throw const AgentFailure(AgentFailureCode.conflict);
      }
      return turn;
    });
  }

  /// Keep slow system key reads outside the transaction. A preference-only
  /// change can leave the configuration revision untouched.
  Future<T> commit<T>(
    LocalChatRuntime runtime,
    ModelCancellation signal,
    Future<T> Function() persist,
  ) => runtime.db.transaction(() async {
    final current = await runtime.db.readConfiguration();
    final allowed = await SqliteModelAccountStore(runtime.db)
        .allowsRouting(automatic);
    signal.checkCancelled();
    if (current.version != credential.configuration.version ||
        current.credentialRef != credential.configuration.credentialRef ||
        !allowed) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    final result = await persist();
    signal.checkCancelled();
    return result;
  });
}
