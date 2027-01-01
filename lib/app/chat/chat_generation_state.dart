part of 'chat_view_model.dart';

/// What the user saw when choosing to continue a paused request with the
/// current model. A later settings change invalidates that decision.
typedef ResumeModelSelection = ({
  int runRevision,
  int modelVersion,
  bool automatic,
});

class ChatGenerationState {
  const ChatGenerationState({
    this.isGenerating = false,
    this.messageId,
    this.error,
    this.sessionId,
    this.runId,
    this.inputId,
    this.baseRevision,
    this.streamingText = '',
    this.isSavingInput = false,
    this.isStopping = false,
    this.separateSession = false,
    this.notice,
  });
  final bool isGenerating;
  final String? messageId;
  final Object? error;
  final String? sessionId, runId;
  // The UI can briefly have an older snapshot while a retry is streaming.
  final String? inputId;
  final int? baseRevision;
  final String streamingText;
  final bool isSavingInput;
  final bool isStopping;

  /// Work started outside the active conversation, such as a table import.
  final bool separateSession;

  ChatGenerationState stopping() => ChatGenerationState(
    isGenerating: true,
    isStopping: true,
    isSavingInput: isSavingInput,
    separateSession: separateSession,
    messageId: messageId,
    sessionId: sessionId,
    runId: runId,
    inputId: inputId,
    baseRevision: baseRevision,
    streamingText: streamingText,
    notice: notice,
  );

  /// 需要让用户知道、但不是错误的事件（例如自动换用了另一个模型）。
  final String? notice;
}

/// Structural consumers react to a new run, a state transition or an error.
/// Only the streaming reply listens to the text as each delta arrives.
final chatActivityProvider = chatViewModelProvider.select(
  (state) => (
    isGenerating: state.isGenerating,
    isSavingInput: state.isSavingInput,
    isStopping: state.isStopping,
    separateSession: state.separateSession,
    sessionId: state.sessionId,
    messageId: state.messageId,
    runId: state.runId,
    inputId: state.inputId,
    baseRevision: state.baseRevision,
    error: state.error,
    notice: state.notice,
  ),
);

/// Only the window that owns the active reply can stop it. Other windows
/// can keep editing their draft while the persisted turn is in flight.
final chatComposerActivityProvider = Provider((ref) {
  final local = ref.watch(chatActivityProvider);
  final id = ref.watch(currentSessionIdProvider);
  final sessions = ref.watch(sessionListProvider.notifier);
  final peer =
      id != null &&
      sessions is LocalChatProjection &&
      ref.watch(
        sessionListProvider.select(
          (_) => sessions.lastTurn(id)?.run.status == AgentRunStatus.generating,
        ),
      );
  final own =
      local.isGenerating &&
      (!local.separateSession || id != null && id == local.sessionId);
  return (
    isGenerating: own && !local.isStopping,
    isSavingInput: own && local.isSavingInput,
    inBackground: !own && (local.isGenerating || peer),
  );
});
