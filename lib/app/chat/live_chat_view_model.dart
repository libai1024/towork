import 'dart:async';

import 'package:towork/domain/chat/record_target.dart';
import 'package:towork/l10n/strings.dart';

import '../../core/ai/model_account_labels.dart';
import '../../domain/ai/agent_run.dart';
import '../../domain/ai/context_window.dart';
import '../../domain/ai/model_gateway.dart';
import '../../domain/ai/model_router.dart';
import '../../domain/chat/local_chat.dart';
import '../../domain/models/chat_reply.dart';
import '../../domain/repositories/chat_gateway.dart';
import '../../domain/settings/model_settings.dart';
import '../../domain/workspace/workspace_commands.dart';
import '../local_chat_runtime.dart';
import '../local_workspace_session.dart';
import 'chat_credentials.dart';
import 'chat_view_model.dart';

part 'live_chat_routing.dart';

class LiveChatViewModel extends ChatViewModel {
  LiveChatViewModel({
    required this.runtime,
    this.localWorkspace,
    this.autoRoute,
    required super.todos,
    required super.currentSession,
    required void Function(String?) super.selectSession,
  }) : _current = currentSession,
       _select = selectSession,
       super(chats: runtime.projection, gateway: _UnusedGateway()) {
    _configuration = runtime.configurations.listen((config) {
      if (_activeVersion != null && config.version != _activeVersion) {
        _signal?.cancel(configurationChanged: true);
      }
    }, onError: (Object _) => _signal?.cancel(configurationChanged: true));
  }
  final LocalChatRuntime runtime;
  final LocalWorkspaceSession? localWorkspace;

  /// 用户是否选了「自动」模型。为空或返回 false 时绝不自动换账户。
  final FutureOr<bool> Function()? autoRoute;

  Future<T> _foreground<T>(Future<T> Function() action) =>
      localWorkspace?.foreground(action) ?? action();
  final String? Function() _current;
  final void Function(String?) _select;
  StreamSubscription<ModelConfiguration>? _configuration;
  ModelCancellation? _signal;
  Future<void>? _operation;
  int? _activeVersion;
  String? _activeRun;
  bool _selecting = false;
  String? _pendingInput, _pendingText, _pendingSession;
  RecordTarget? _pendingRecord;

  @override
  bool send(String input, {required String model, bool agentEnabled = true}) =>
      throw StateError('Use sendPersisted for asynchronous chat');

  @override
  Future<bool> sendPersisted(
    String input, {
    required String model,
    bool agentEnabled = true,
    String? inputId,
    String? attachmentId,
    String? replyToInputId,
    RecordTarget? recordTarget,
    int? replacePendingRevision,
    bool fromVoice = false,
    bool separateSession = false,
  }) async {
    final text = input.trim();
    if (!mounted || state.isGenerating || text.isEmpty) return false;
    final originalSession = separateSession ? null : _current();
    final signal = ModelCancellation();
    _signal = signal;
    state = ChatGenerationState(
      isGenerating: true,
      sessionId: originalSession,
      isSavingInput: true,
    );
    var accepted = false;
    try {
      final choice = await _acquire(
        signal,
        requiresVision: () {
          if (attachmentId != null) return true;
          return runtime.persistence.retainsImages(
            sessionId: originalSession,
            replyToInputId: replyToInputId,
            text: text,
            agentEnabled: agentEnabled,
            voice: fromVoice,
            recordTarget: recordTarget,
          );
        },
      );
      final credential = choice.credential;
      signal.checkCancelled();
      if (!separateSession &&
          (_pendingInput == null ||
              (inputId != null && _pendingInput != inputId) ||
              _pendingText != text ||
              _pendingRecord != recordTarget ||
              _pendingSession != originalSession)) {
        _pendingInput = inputId ?? newWorkspaceId('message');
        _pendingText = text;
        _pendingRecord = recordTarget;
        _pendingSession = originalSession;
      }
      final turn = await choice.commitInput(
        runtime,
        signal,
        () => runtime.persistence.prepare(
          inputId: separateSession
              ? inputId ?? newWorkspaceId('message')
              : _pendingInput!,
          content: text,
          profile: credential.configuration.profile,
          agentEnabled: agentEnabled,
          sessionId: originalSession,
          attachmentId: attachmentId,
          replyToInputId: replyToInputId,
          recordTarget: recordTarget,
          replacePendingRevision: replacePendingRevision,
          voice: fromVoice,
          automaticRouting: choice.automatic,
        ),
      );
      accepted = true;
      _activeVersion = credential.configuration.version;
      if (!separateSession) _pendingInput = null;
      try {
        await runtime.refresh();
      } catch (_) {
        // The commit already succeeded. The runner reloads its durable turn
        // and retries the UI refresh when the operation settles.
      }
      if (!separateSession && mounted && _current() == originalSession) {
        _selecting = true;
        try {
          _select(turn.sessionId);
        } finally {
          _selecting = false;
        }
      }
      if (!mounted) {
        signal.cancel();
      }
      _launch(turn, choice, signal);
      return true;
    } catch (error) {
      _signal = null;
      _activeVersion = null;
      if (mounted) {
        state = ChatGenerationState(error: error, sessionId: originalSession);
      }
      // An acknowledged commit may clear the draft even if its projection failed.
      // Before acknowledgement the cached input ID remains available for retry.
      return accepted;
    }
  }

  void _launch(
    LocalChatTurn turn,
    ChatModelChoice choice,
    ModelCancellation signal, {
    AgentApproval? approval,
    bool retry = false,
  }) {
    _activeRun = turn.run.id;
    _operation = _foreground(
      () => _drive(turn, choice, signal, approval: approval, retry: retry),
    );
  }

  Future<void> _drive(
    LocalChatTurn turn,
    ChatModelChoice choice,
    ModelCancellation signal, {
    AgentApproval? approval,
    bool retry = false,
  }) async {
    var revision = turn.run.revision;
    var streaming = '';
    String? notice;
    void publish() {
      if (mounted && identical(_signal, signal)) {
        state = ChatGenerationState(
          isGenerating: true,
          sessionId: turn.sessionId,
          runId: turn.run.id,
          inputId: turn.inputId,
          baseRevision: revision,
          messageId: 'stream_${turn.run.id}',
          streamingText: streaming,
          notice: notice,
        );
      }
    }

    final attemptCeiling =
        turn.run.round + AgentRun.defaultMaxRounds - turn.run.usage.length;
    final runner = runtime.runner(
      turn.agentEnabled,
      attemptCeiling: attemptCeiling,
      automatic: choice.automatic,
      onRoundStart: (_) {
        streaming = '';
        publish();
      },
    );
    void onText(String delta) {
      streaming += delta;
      publish();
    }

    Object? error;
    try {
      publish();
      var key = choice.credential.secret;
      var retrying = retry;
      final tried = <String>{};
      while (true) {
        final AgentRun ended;
        if (retrying) {
          ended = await runner.retry(
            turn.run.id,
            expectedRevision: revision,
            apiKey: key,
            cancellation: signal,
            onText: onText,
          );
        } else {
          ended = await runner.resume(
            turn.run.id,
            apiKey: key,
            approval: approval,
            cancellation: signal,
            onText: onText,
          );
        }
        // 自动模式下，额度用尽、限流、Key 失效这类失败换下一个账户重试。
        // 每个账户本轮最多试一次；没有候选就把真实失败留给用户。
        // Enabling automatic routing later cannot forward a manual request.
        if (!choice.automatic ||
            !turn.run.automaticRouting ||
            ended.round >= attemptCeiling ||
            ended.retryBudgetExhausted()) {
          break;
        }
        final _Failover? next;
        try {
          next = await _failover(ended, signal, tried);
        } on SettingsFailure catch (failure) {
          // A manual choice won. Keep the actual failed turn and its retry.
          if (failure.code == SettingsFailureCode.conflict) break;
          rethrow;
        }
        if (next == null) break;
        notice = next.notice;
        key = next.credential.secret;
        revision = next.run.revision;
        retrying = true;
        streaming = '';
        publish();
      }
    } catch (failure) {
      error = failure;
    } finally {
      try {
        await runtime.refresh();
      } catch (failure) {
        error ??= failure;
      }
      if (identical(_signal, signal)) {
        _signal = null;
        _activeVersion = null;
        _activeRun = null;
        if (mounted) {
          state = ChatGenerationState(
            error: error,
            sessionId: turn.sessionId,
            notice: notice,
          );
        }
      }
    }
  }

  @override
  Future<void> resumeRun(
    String id, {
    AgentApproval? approval,
    bool retry = false,
  }) async {
    if (!mounted || state.isGenerating) return;
    final signal = ModelCancellation();
    _signal = signal;
    final previous = runtime.projection.turn(id);
    state = ChatGenerationState(
      isGenerating: true,
      sessionId: previous?.sessionId ?? _current(),
      runId: id,
      inputId: previous?.inputId,
      baseRevision: previous?.run.revision,
    );
    try {
      await runtime.refresh();
      signal.checkCancelled();
      var turn = runtime.projection.turn(id);
      if (turn == null ||
          runtime.projection.sessionById(turn.sessionId) == null) {
        throw const AgentFailure(AgentFailureCode.conflict);
      }
      if (retry && turn.undoneAt != null) {
        throw const AgentFailure(AgentFailureCode.conflict);
      }
      final ChatModelChoice choice;
      if (retry && turn.run.status == AgentRunStatus.failed) {
        if (turn.run.retryBudgetExhausted()) {
          throw const AgentFailure(AgentFailureCode.budget);
        }
        // 重试用的是「现在选中的模型」：失败后换了模型或账户，把这次运行
        // 改绑过去再继续，不必重新输入。
        final original = turn.run;
        choice = await _acquire(
          signal,
          requiresVision: () => ContextWindow.hasImages(original.history),
        );
        final credential = choice.credential;
        final changed =
            original.profile.revision != credential.configuration.version ||
            original.automaticRouting != choice.automatic;
        await choice.commit(runtime, signal, () async {
          if (changed) {
            await runtime.rebind(
              original,
              credential.configuration.profile,
              automaticRouting: choice.automatic,
            );
          }
        });
        if (changed) {
          await runtime.refresh();
          turn = runtime.projection.turn(id);
          if (turn == null ||
              turn.undoneAt != null ||
              runtime.projection.sessionById(turn.sessionId) == null) {
            throw const AgentFailure(AgentFailureCode.conflict);
          }
        }
      } else {
        final automatic = await _auto;
        final credential = await runtime.settings.runtimeCredential(
          expectedVersion: turn.run.profile.revision,
        );
        choice = ChatModelChoice(credential, automatic: automatic);
      }
      signal.checkCancelled();
      _activeVersion = choice.credential.configuration.version;
      _launch(turn, choice, signal, approval: approval, retry: retry);
      await _operation;
    } catch (error) {
      _signal = null;
      _activeVersion = null;
      if (mounted) {
        state = ChatGenerationState(
          error: error,
          sessionId: _current(),
          runId: id,
        );
      }
    }
  }

  @override
  void cancel() {
    if (_selecting) return;
    _signal?.cancel();
  }

  @override
  Future<void> cancelRun(String id) async {
    if (_activeRun == id) {
      cancel();
      await _operation;
    }
    final run = await runtime.runs.read(id);
    if (!run.isTerminal) await runtime.runner(true).cancelWaiting(id);
    await runtime.refresh();
  }

  @override
  bool retry() {
    if (state.isGenerating) return false;
    final turns =
        runtime.projection.data.turns
            .where((t) => t.sessionId == _current())
            .toList()
          ..sort((a, b) => a.position.compareTo(b.position));
    final last = turns.lastOrNull;
    if (last?.run.status != AgentRunStatus.failed) return false;
    unawaited(resumeRun(last!.run.id, retry: true));
    return true;
  }

  @override
  Future<void> renameSessionPersisted(String id, String title) async {
    final conversation = runtime.projection.conversation(id);
    if (conversation == null) {
      throw const AgentFailure(AgentFailureCode.conflict);
    }
    await runtime.persistence.rename(
      id,
      title,
      expectedRevision: conversation.revision,
    );
    await runtime.refresh();
  }

  @override
  Future<void> deleteSessionPersisted(String id) async {
    if (_activeRun != null && state.sessionId == id) {
      cancel();
      await _operation;
    }
    await runtime.refresh();
    for (final turn in runtime.projection.data.turns.where(
      (t) => t.sessionId == id && !t.run.isTerminal,
    )) {
      await runtime.runner(true).cancelWaiting(turn.run.id);
    }
    final conversation = runtime.projection.conversation(id);
    if (conversation == null) {
      throw const AgentFailure(AgentFailureCode.conflict);
    }
    await runtime.persistence.delete(
      id,
      expectedRevision: conversation.revision,
    );
    await runtime.refresh();
    if (mounted && _current() == id) _select(null);
  }

  @override
  Future<void> undoRun(String id) async {
    await _foreground(() async {
      await runtime.persistence.undo(id);
      await runtime.refresh();
    });
  }

  @override
  Future<void> refreshRunProposal(String id) async {
    if (state.isGenerating) throw const AgentFailure(AgentFailureCode.conflict);
    final turn = runtime.projection.turn(id);
    if (turn == null || turn.undoneAt != null) {
      throw const AgentFailure(AgentFailureCode.conflict);
    }
    await _foreground(() async {
      await runtime.refreshProposal(id, expectedRevision: turn.run.revision);
      await runtime.refresh();
    });
  }

  @override
  void dispose() {
    _signal?.cancel();
    unawaited(_configuration?.cancel());
    super.dispose();
  }
}

class _UnusedGateway implements ChatGateway {
  @override
  Future<ChatReply> respond(String input) =>
      throw StateError('Production uses AgentRunner');
}
