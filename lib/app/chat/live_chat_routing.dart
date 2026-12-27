part of 'live_chat_view_model.dart';

extension _LiveChatRouting on LiveChatViewModel {
  FutureOr<bool> get _auto => autoRoute?.call() ?? false;

  Future<ChatModelChoice> _acquire(
    ModelCancellation signal, {
    required bool needsVision,
  }) => ChatModelChoice.acquire(
    runtime,
    signal,
    readAutomatic: autoRoute,
    needsVision: needsVision,
  );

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
      needsVision: ended.history.any(
        (message) => message['_towork_attachment_id'] != null,
      ),
      exclude: tried,
      expectedVersion: before.configuration.version,
      requireAutomatic: true,
      cancellation: signal,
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
      strings.switchedTo(from, advice.reason, to),
    );
  }
}

class _Failover {
  const _Failover(this.run, this.credential, this.notice);
  final AgentRun run;
  final ModelRuntimeCredential credential;
  final String notice;
}
