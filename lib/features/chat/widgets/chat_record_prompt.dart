import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/chat/chat_view_model.dart';
import '../../../app/local_chat_runtime.dart';
import '../../../app/providers.dart';
import '../../../app/workspace_state.dart';
import '../../../domain/ai/agent_run.dart';
import '../../../domain/chat/chat_question.dart';
import '../../../domain/models/chat.dart';
import '../chat_actions.dart';
import 'ai_record_choices.dart';

class ChatRecordPrompt extends ConsumerWidget {
  const ChatRecordPrompt({super.key, required this.message});
  final ChatMessage message;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runtime = ref.watch(localChatRuntimeProvider);
    ref.watch(sessionListProvider);
    final messages = ref
        .read(sessionListProvider.notifier)
        .messagesOf(message.sessionId);
    final position = messages.indexWhere((m) => m.id == message.id);
    final successors = messages
        .skip(position + 1)
        .where((m) => m.role == ChatRole.user);
    String? answer;
    var nextInput = ChatQuestion.answerInputId(message.id);
    var parent = runtime?.projection.turn(message.runId ?? '');
    var linked = position >= 0;
    for (final entry in successors) {
      if (entry.id != nextInput) {
        linked = false;
        break;
      }
      answer = entry.content;
      parent = runtime?.projection.data.turns
          .where((turn) => turn.inputId == entry.id)
          .firstOrNull;
      nextInput = ChatQuestion.answerInputId('${message.id}/${entry.id}');
    }
    final prior = parent;
    final reselect =
        successors.isNotEmpty &&
        linked &&
        prior?.run.status == AgentRunStatus.awaitingConfirmation;
    return AiRecordChoices(
      key: ValueKey(nextInput),
      question: message.question!,
      answered: successors.isNotEmpty,
      answer: answer,
      enabled:
          linked &&
          prior != null &&
          (successors.isEmpty || reselect) &&
          ref.watch(chatAgentEnabledProvider) &&
          !ref.watch(chatViewModelProvider).isGenerating,
      onChoose: (text, id) {
        if (prior == null ||
            ref.read(currentSessionIdProvider) != message.sessionId ||
            !ref.read(chatAgentEnabledProvider) ||
            id != null &&
                ref.read(todoListProvider.notifier).byId(id) == null) {
          return Future.value(false);
        }
        return sendChatMessage(
          ref,
          text,
          inputId: nextInput,
          replyToInputId: prior.inputId,
          replacePendingRevision: reselect ? prior.run.revision : null,
          recordTarget: id == null ? null : (id: id, tableId: null),
        );
      },
    );
  }
}
