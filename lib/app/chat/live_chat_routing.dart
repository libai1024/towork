part of 'live_chat_view_model.dart';

extension _LiveChatRouting on LiveChatViewModel {
  FutureOr<bool> get _auto => autoRoute?.call() ?? false;

  Future<ChatModelChoice> _acquire(
    ModelCancellation signal, {
    required FutureOr<bool> Function() requiresVision,
    ResumeModelSelection? selection,
    required String? sessionId,
    AgentRun? resuming,
  }) => ChatModelChoice.acquire(
    runtime,
    signal,
    readAutomatic: autoRoute,
    sessionId: sessionId,
    resuming: resuming,
    requiresVision: requiresVision,
    expectedVersion: selection?.modelVersion,
    expectedAutomatic: selection?.automatic,
  );

  Future<(LocalChatTurn, ChatModelChoice)> _chooseForResume(
    LocalChatTurn turn,
    ModelCancellation signal, {
    required bool retry,
    required AgentApproval? approval,
    required ResumeModelSelection? selection,
  }) async {
    final original = turn.run;
    if (selection == null && !retry) {
      final automatic = await _auto;
      final credential = await runtime.settings.runtimeCredential(
        expectedVersion: original.profile.revision,
      );
      return (turn, ChatModelChoice(credential, automatic: automatic));
    }
    if (turn.undoneAt != null ||
        approval != null ||
        (retry && original.status != AgentRunStatus.failed) ||
        (selection != null &&
            (!original.canSelectOnResume ||
                selection.runRevision != original.revision))) {
      throw const AgentFailure(AgentFailureCode.conflict);
    }
    if (original.retryBudgetExhausted()) {
      throw const AgentFailure(AgentFailureCode.budget);
    }
    final choice = await _acquire(
      signal,
      sessionId: turn.sessionId,
      resuming: original,
      requiresVision: () => ContextWindow.hasImages(original.history),
      selection: selection,
    );
    final config = choice.credential.configuration;
    final changed =
        original.profile.revision != config.version ||
        original.automaticRouting != choice.automatic;
    final confirmed = await choice.commit(runtime, signal, () async {
      if (!changed) return original;
      return runtime.rebind(
        original,
        config.profile,
        automaticRouting: choice.automatic,
      );
    });
    if (!changed) return (turn, choice);
    await runtime.refresh();
    final fresh = runtime.projection.turn(original.id);
    if (fresh == null ||
        fresh.run.revision != confirmed.revision ||
        fresh.undoneAt != null ||
        runtime.projection.sessionById(fresh.sessionId) == null) {
      throw const AgentFailure(AgentFailureCode.conflict);
    }
    return (fresh, choice);
  }

  /// 判断一次失败是否该换账户；该换则冷却失败账户、切到下一个并改绑运行。
  Future<_Failover?> _failover(
    AgentRun ended,
    ModelCancellation signal,
    Set<String> tried,
  ) async {
    if (signal.isCancelled || ended.status != AgentRunStatus.failed) {
      return null;
    }
    final advice = ModelRouter.adviceForRunFailure(ended.failureCode);
    if (advice == null || !await _auto || signal.isCancelled) return null;
    final before = await runtime.accounts.load();
    if (signal.isCancelled ||
        before.configuration.version != ended.profile.revision) {
      return null;
    }
    final failed = before.active;
    if (failed != null) {
      tried.add(failed.id);
      await runtime.accounts.penalize(
        failed.id,
        advice,
        expectedAccount: failed,
      );
    }
    // 接下来的切换是自己发起的，不应被「配置变化即取消」误伤。
    _activeVersion = null;
    final routed = await runtime.accounts.route(
      needsVision: ContextWindow.hasImages(ended.history),
      exclude: tried,
      expectedVersion: before.configuration.version,
      requireAutomatic: true,
      cancellation: signal,
      canActivate: () =>
          runtime.persistence.canStart(ended.sessionId, resuming: ended),
    );
    if (routed == null || signal.isCancelled) return null;
    final choice = ChatModelChoice(routed.credential, automatic: true);
    final rebound = await choice.commit(
      runtime,
      signal,
      () => runtime.rebind(ended, routed.credential.configuration.profile),
    );
    _activeVersion = routed.credential.configuration.version;
    final from = failed == null
        ? strings.currentModel
        : before.connectionModel(failed, compact: true);
    final to = before.connectionModel(routed.account, compact: true);
    return _Failover(
      rebound,
      routed.credential,
      strings.switchedTo(from, modelPauseReason(advice.reason), to),
    );
  }
}

class _Failover {
  const _Failover(this.run, this.credential, this.notice);
  final AgentRun run;
  final ModelRuntimeCredential credential;
  final String notice;
}
