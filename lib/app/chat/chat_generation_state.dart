part of 'chat_view_model.dart';

class ChatGenerationState {
  const ChatGenerationState({
    this.isGenerating = false,
    this.messageId,
    this.error,
    this.sessionId,
    this.runId,
    this.streamingText = '',
    this.isSavingInput = false,
    this.notice,
  });
  final bool isGenerating;
  final String? messageId;
  final Object? error;
  final String? sessionId, runId;
  final String streamingText;
  final bool isSavingInput;

  /// 需要让用户知道、但不是错误的事件（例如自动换用了另一个模型）。
  final String? notice;
}

/// Structural consumers react to a new run, a state transition or an error.
/// Only the streaming reply listens to the text as each delta arrives.
final chatActivityProvider = chatViewModelProvider.select(
  (state) => (
    isGenerating: state.isGenerating,
    isSavingInput: state.isSavingInput,
    sessionId: state.sessionId,
    messageId: state.messageId,
    runId: state.runId,
    error: state.error,
    notice: state.notice,
  ),
);
