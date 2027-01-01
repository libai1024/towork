import 'package:towork/domain/chat/record_target.dart';
import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/chat/chat_view_model.dart';
import '../../app/local_chat_runtime.dart';
import '../../app/model_settings_provider.dart';
import '../../app/navigation_requests.dart';
import '../../app/routes.dart';
import '../../app/workspace_state.dart';
import '../../core/agent/agent_run_card.dart';
import '../../core/widgets/app_toast.dart';
import '../../domain/ai/agent_run.dart';
import '../../domain/settings/model_settings.dart';

/// 按当前选中的模型和开关发送一条消息。对话页与快捷面板共用，保证
/// 文字、语音、带附件三种发送走同一套参数。
Future<bool> sendChatMessage(
  WidgetRef ref,
  String text, {
  String? inputId,
  String? attachmentId,
  String? replyToInputId,
  RecordTarget? recordTarget,
  int? replacePendingRevision,
  bool fromVoice = false,
}) => ref
    .read(chatViewModelProvider.notifier)
    .sendPersisted(
      text,
      model:
          '${ref.read(chatModelProvider)}'
          '${ref.read(chatAdvancedProvider) ? strings.advanced : ''}',
      agentEnabled: ref.read(chatAgentEnabledProvider),
      inputId: inputId,
      attachmentId: attachmentId,
      replyToInputId: replyToInputId,
      recordTarget: recordTarget,
      replacePendingRevision: replacePendingRevision,
      fromVoice: fromVoice,
    );

/// 把生成状态变成用户能感知的反馈：失败和提示弹轻提示，顺利完成时
/// 轻震一下。必须在 `build` 里调用。
void listenChatFeedback(WidgetRef ref, BuildContext context) {
  // The model picker may not have been opened when the first send fails.
  final noAccounts = ref.watch(
    liveModelAccountsProvider.select(
      (snapshot) => snapshot?.accounts.isEmpty == true,
    ),
  );
  ref.listen(chatActivityProvider, (previous, next) {
    final selected = ref.read(currentSessionIdProvider);
    if ((next.separateSession && next.sessionId == null) ||
        (next.sessionId != null && next.sessionId != selected)) {
      return;
    }
    if (next.error != null && previous?.error != next.error) {
      final live = ref.read(localChatRuntimeProvider) != null;
      final missing =
          live &&
          switch (next.error) {
            SettingsFailure(code: SettingsFailureCode.missingKey) => true,
            _ => false,
          };
      final add = missing && noAccounts;
      AppToast.show(
        context,
        message: live
            ? chatFailureMessage(next.error)
            : context.strings.couldntReplyTryAgain,
        actionLabel: !missing
            ? null
            : add
            ? context.strings.addModelAccount
            : context.strings.manageAccounts,
        duration: missing
            ? const Duration(seconds: 6)
            : const Duration(milliseconds: 2500),
        onAction: !missing
            ? null
            : () {
                if (!context.mounted ||
                    ModalRoute.isCurrentOf(context) == false) {
                  return;
                }
                final target = add
                    ? AppRoutes.modelAccountNew
                    : AppRoutes.modelAccounts;
                final router = GoRouter.maybeOf(context);
                if (router != null) {
                  router.push(target);
                } else {
                  ref.read(appNavigationRequestsProvider).go(target);
                }
              },
      );
      return;
    }
    if (next.notice != null && previous?.notice != next.notice) {
      AppToast.show(context, message: next.notice!);
    }
    if (previous?.isGenerating == true &&
        !next.isGenerating &&
        next.error == null) {
      final runtime = ref.read(localChatRuntimeProvider);
      final id = previous?.runId;
      if (runtime != null) {
        final status = id == null
            ? null
            : runtime.projection.turn(id)?.run.status;
        if (status != AgentRunStatus.succeeded &&
            status != AgentRunStatus.awaitingConfirmation) {
          return;
        }
      }
      HapticFeedback.mediumImpact();
    }
  });
}
