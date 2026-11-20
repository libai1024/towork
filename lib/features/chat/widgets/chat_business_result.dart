import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/chat/chat_view_model.dart';
import '../../../app/local_chat_runtime.dart';
import '../../../app/providers.dart';
import '../../../app/workspace_state.dart';
import '../../../domain/models/chat.dart';
import '../../../domain/chat/chat_question.dart';
import '../chat_actions.dart';
import 'ai_business_panel.dart';

class ChatBusinessResult extends ConsumerWidget {
  const ChatBusinessResult({super.key, required this.message});
  final ChatMessage message;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final panel = message.businessPanel;
    if (panel == null) return const SizedBox.shrink();
    ref.watch(sessionListProvider);
    final messages = ref
        .read(sessionListProvider.notifier)
        .messagesOf(message.sessionId);
    // Bind every submission to its source card, including returns to older tables.
    final prefix = '${ChatQuestion.answerInputId(message.id)}_';
    final answer = messages
        .where((m) => m.role == ChatRole.user && m.id.startsWith(prefix))
        .lastOrNull;
    return AiBusinessPanel(
      key: ValueKey(message.id),
      panel: panel,
      answer: answer?.content,
      enabled:
          ref.watch(chatAgentEnabledProvider) &&
          !ref.watch(chatViewModelProvider).isGenerating,
      onRequest: (text, rowId) {
        if (ref.read(currentSessionIdProvider) != message.sessionId ||
            !ref.read(chatAgentEnabledProvider)) {
          return Future.value(false);
        }
        final latest = ref
            .read(sessionListProvider.notifier)
            .messagesOf(message.sessionId)
            .lastOrNull;
        final turn = ref
            .read(localChatRuntimeProvider)
            ?.projection
            .turn(latest?.runId ?? '');
        if (turn == null || !turn.run.isTerminal) {
          return Future.value(false);
        }
        return sendChatMessage(
          ref,
          text,
          inputId: '$prefix${turn.position}',
          replyToInputId: turn.inputId,
          recordTarget: (id: rowId, tableId: panel.tableId),
        );
      },
    );
  }
}
