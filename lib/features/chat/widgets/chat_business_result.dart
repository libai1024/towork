import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/chat/chat_view_model.dart';
import '../../../app/local_chat_runtime.dart';
import '../../../app/providers.dart';
import '../../../app/workspace_state.dart';
import '../../../domain/models/chat.dart';
import '../chat_actions.dart';
import 'ai_business_panel.dart';

class ChatBusinessResult extends ConsumerWidget {
  const ChatBusinessResult({super.key, required this.message});
  final ChatMessage message;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final panel = message.businessPanel;
    if (panel == null) return const SizedBox.shrink();
    return AiBusinessPanel(
      panel: panel,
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
          replyToInputId: turn.inputId,
          recordTarget: (id: rowId, tableId: panel.tableId),
        );
      },
    );
  }
}
