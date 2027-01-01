import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/local_chat_runtime.dart';
import '../../agent/agent_tool_changes.dart';
import '../../app/providers.dart';
import '../widgets/app_toast.dart';
import '../widgets/ai_component_card.dart';
import 'agent_change_preview.dart';
import 'agent_report_results.dart';
import 'agent_run_summary.dart';
import 'agent_table_results.dart';
import 'agent_resume_button.dart';
import 'approval_choice_summary.dart';
import '../../domain/chat/local_chat.dart';
import 'agent_approval_actions.dart';
import 'agent_row_preview.dart';
import '../widgets/reply_copy_button.dart';

export 'agent_change_preview.dart' show reminderRulesLabel;
import '../../domain/ai/agent_run.dart';
import '../../domain/ai/model_gateway.dart';
import '../../domain/ai/model_router.dart';
import '../../domain/settings/model_settings.dart';
import '../../domain/workspace/workspace_commands.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../../app/chat/chat_view_model.dart';

String chatFailureMessage(Object? error) => switch (error) {
  SelectedModelCannotSeeImages() => strings.selectedModelCannotSeeImages,
  AutomaticModelUnavailable(:final needsVision) =>
    needsVision ? strings.noAutomaticVisionModel : strings.noAutomaticModel,
  SettingsFailure(code: SettingsFailureCode.missingKey) =>
    strings.modelApiKeyRequired,
  SettingsFailure(code: SettingsFailureCode.credentials) =>
    strings.secureStorageIsUnavailableUnlockTheDevice,
  SettingsFailure(code: SettingsFailureCode.storage) =>
    strings.couldntReadOrSaveLocalSettingsTry,
  SettingsFailure(code: SettingsFailureCode.conflict) ||
  ModelFailure(
    code: ModelFailureCode.configuration,
  ) => strings.modelSettingsChangedSendANewRequest,
  ModelFailure(code: ModelFailureCode.provider) =>
    strings.modelProviderUnavailable,
  ModelFailure(code: ModelFailureCode.outputLimit) =>
    strings.modelOutputLimitReached,
  ModelFailure(code: ModelFailureCode.contextBudget) =>
    strings.inputIsTooLongShortenItOr,
  ModelFailure(code: ModelFailureCode.cancelled) => strings.requestStopped,
  AgentFailure(code: AgentFailureCode.budget) =>
    strings.theContextOrActionLimitHasBeen,
  AgentFailure(code: AgentFailureCode.conflict) =>
    strings.theChatOrRecordHasChangedFinish,
  WorkspaceFailure(code: WorkspaceFailureCode.notFound) =>
    strings.recordNoLongerExists,
  WorkspaceFailure(code: WorkspaceFailureCode.versionConflict) =>
    strings.theRecordOrTableStructureHasSince,
  // 未知错误一律走稳定本地文案：原始异常可能携带 API Key、
  // 绝对路径或上游 JSON，不允许进入 UI（诊断仍走日志链路）。
  _ => strings.couldntCompleteTheActionYourDataIs,
};
String runFailureMessage(String? code) => switch (code) {
  'model_authentication' ||
  'model_forbidden' => strings.checkYourModelCredentialsAndAccessIn,
  'model_rateLimited' => strings.modelRateLimitReachedTryAgainLater,
  'model_quota' => strings.thisAccountIsOutOfQuotaSelect,
  'attachment_missing' => strings.theSourceImageIsUnavailableSelectIt,
  'attachment_storage' => strings.couldntReadTheSourceImageTryAgain,
  'model_unavailableModel' => strings.modelOrEndpointNotFoundCheckYour,
  'model_configuration' => strings.modelSettingsChangedDuringTheRequestRetry,
  'model_provider' => strings.modelProviderUnavailable,
  'model_outputLimit' => strings.modelOutputLimitReached,
  'model_contextBudget' => strings.inputOrToolResultsAreTooLong,
  'model_budget' ||
  'agent_budget' => strings.actionLimitReachedSendAnotherRequestOr,
  'workspace_versionConflict' ||
  'workspace_notFound' => strings.theTargetHasChangedYouCanReplan,
  'model_network' ||
  'model_timeout' => strings.connectionInterruptedOrModelTimedOutTry,
  'model_protocol' ||
  'model_truncated' ||
  'agent_invalid' => strings.theModelResponseFailedValidationThisBatch,
  // 同上：未知失败码不透传，避免内部码/上游报文片段上屏。
  _ => strings.requestIncompleteYouCanRetryCompletedActions,
};

class AgentRunCard extends ConsumerStatefulWidget {
  const AgentRunCard({
    super.key,
    required this.runId,
    this.replyText,
    this.hasResultCards = false,
  });
  final String runId;

  /// Non-null in a chat reply, whose text and result cards share this footer.
  final String? replyText;
  final bool hasResultCards;
  @override
  ConsumerState<AgentRunCard> createState() => _AgentRunCardState();
}

/// An unchecked write must stay unchecked when the same round is refreshed,
/// reordered or scrolled off screen. Retain only this window's pending choices.
final _selectionProvider = StateProvider.autoDispose
    .family<Set<String>?, (String, int)>((ref, key) {
      final keep = ref.keepAlive();
      ref.listen(sessionListProvider, (_, _) {
        final run = ref
            .read(localChatRuntimeProvider)
            ?.projection
            .turn(key.$1)
            ?.run;
        if (run?.round != key.$2 || run?.proposal == null) keep.close();
      });
      return null;
    });

class _AgentRunCardState extends ConsumerState<AgentRunCard> {
  bool _busy = false;
  Future<void> _perform(Future<void> Function(ChatViewModel) work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work(ref.read(chatViewModelProvider.notifier));
    } catch (error) {
      if (mounted) AppToast.show(context, message: chatFailureMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(sessionListProvider);
    final turn = ref
        .watch(localChatRuntimeProvider)
        ?.projection
        .turn(widget.runId);
    if (turn == null) return const SizedBox.shrink();
    final controls = _controls(context, turn);
    final results = turn.undoneAt == null && turn.tableChanges.isNotEmpty;
    final reports = reportEntriesFromTurn(turn);
    return turn.run.approvalChoices.isEmpty && !results && reports.isEmpty
        ? controls
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (turn.run.approvalChoices.isNotEmpty)
                ApprovalChoiceSummary(
                  choices: turn.run.approvalChoices,
                  undone: turn.undoneAt != null,
                ),
              if (results) AgentTableResults(changes: turn.tableChanges),
              if (reports.isNotEmpty) AgentReportResults(entries: reports),
              controls,
            ],
          );
  }

  Widget _controls(BuildContext context, LocalChatTurn turn) {
    final run = turn.run;
    final generation = ref.watch(chatActivityProvider);
    final blocked = _busy || generation.isGenerating;
    final active = generation.isGenerating && generation.runId == run.id;
    final canCopy =
        !active &&
        run.status != AgentRunStatus.generating &&
        (widget.replyText?.isNotEmpty ?? false);
    final c = AppColors.of(context);
    final waiting = run.status == AgentRunStatus.awaitingConfirmation;
    final resumable = {
      AgentRunStatus.ready,
      AgentRunStatus.interrupted,
      AgentRunStatus.queued,
    }.contains(run.status);
    final failed = run.status == AgentRunStatus.failed;
    final calls = ((run.proposal?['calls'] as List?) ?? []).cast<JsonObject>();
    final changes = calls.where(AgentToolChanges.isWrite).toList();
    final canRefresh =
        changes.isNotEmpty &&
        calls.every(
          (call) =>
              call['business_intent'] != null ||
              call['table_intent'] != null ||
              call['intent_patch'] != null ||
              call['recurrence_intent'] != null,
        );
    final selectionProposal =
        '${run.id}/${run.revision}/${run.proposal?['digest']}';
    final all = changes.map((c) => c['tool_call_id']! as String).toSet();
    final selection = _selectionProvider((run.id, run.round));
    final selected = waiting && changes.length > 1
        ? ref.watch(selection)?.intersection(all) ?? all
        : all;
    void select(Set<String> ids) => ref.read(selection.notifier).state = ids;
    Future<void> decide({required bool reject, bool rejectAll = false}) =>
        _perform(
          (vm) => vm.resumeRun(
            run.id,
            approval: AgentApproval(
              runRevision: run.revision,
              proposalId: run.proposal!['id']! as String,
              digest: run.proposal!['digest']! as String,
              selectedToolCallIds: (reject && rejectAll ? all : selected)
                  .toList(),
              reject: reject,
            ),
          ),
        );
    final label = turn.undoneAt != null
        ? context.strings.changesUndone
        : switch (run.status) {
            AgentRunStatus.awaitingConfirmation =>
              context.strings.awaitingConfirmation(changes.length),
            AgentRunStatus.ready ||
            AgentRunStatus.queued ||
            AgentRunStatus.interrupted =>
              context.strings.requestSavedReadyToContinue,
            AgentRunStatus.generating => context.strings.working,
            AgentRunStatus.succeeded =>
              run.receipts.isEmpty
                  ? context.strings.replySaved
                  : context.strings.actionBatchesSubmitted(run.receipts.length),
            AgentRunStatus.failed => runFailureMessage(
              run.usage.length >= AgentRun.defaultMaxRounds
                  ? 'model_budget'
                  : run.failureCode,
            ),
            AgentRunStatus.cancelled => context.strings.requestStoppedBuild,
          };
    if (widget.replyText != null && active) {
      return const SizedBox.shrink();
    }
    if (!canCopy &&
        run.status == AgentRunStatus.succeeded &&
        run.receipts.isEmpty &&
        run.contextOmittedTurns == 0 &&
        turn.undoneAt == null) {
      return const SizedBox.shrink();
    }
    // 无需交互的终态（成功/已停止/已撤销）退化为紧凑状态行：
    // 内容卡由待办/数据消息承担，这里只标记任务过程状态。
    if (!waiting && !resumable && !failed) {
      return AgentRunSummary(
        key: ValueKey('quiet-run-${run.id}'),
        label:
            widget.replyText != null &&
                turn.undoneAt == null &&
                run.status == AgentRunStatus.succeeded &&
                (widget.hasResultCards ||
                    turn.tableChanges.isNotEmpty ||
                    run.receipts.isEmpty)
            ? ''
            : label,
        replyText: canCopy ? widget.replyText : null,
        compactActions: widget.replyText != null,
        undoEnabled: !blocked,
        processing: run.status == AgentRunStatus.generating,
        icon: turn.undoneAt != null
            ? LucideIcons.undo2
            : run.status == AgentRunStatus.cancelled
            ? LucideIcons.square
            : LucideIcons.check,
        note: run.status == AgentRunStatus.cancelled && run.receipts.isNotEmpty
            ? context.strings.completedActionBatchesRetained(
                run.receipts.length,
              )
            : run.contextOmittedTurns > 0
            ? context.strings.earlierTurnsOutsideThisRequestFullHistory(
                run.contextOmittedTurns,
              )
            : null,
        onUndo:
            turn.undoneAt == null && run.isTerminal && run.receipts.isNotEmpty
            ? () => _perform((vm) => vm.undoRun(run.id))
            : null,
      );
    }
    return AiComponentCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: AppTextStyles.body.copyWith(
              color: c.labelPrimary,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (run.contextOmittedTurns > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                context.strings
                    .earlierTurnsOutsideThisRequestFullHistoryIsAvailable(
                      run.contextOmittedTurns,
                    ),
                style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
              ),
            ),
          if ((failed || waiting || run.status == AgentRunStatus.cancelled) &&
              run.receipts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                context.strings.completedActionBatchesRetained(
                  run.receipts.length,
                ),
                style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
              ),
            ),
          if (waiting || resumable && changes.isNotEmpty) ...[
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (index, change) in changes.indexed) ...[
                      if (index > 0)
                        Divider(height: 4, thickness: .5, color: c.separator),
                      Row(
                        children: [
                          if (waiting && changes.length > 1)
                            Checkbox(
                              shape: const CircleBorder(),
                              key: ValueKey(
                                'agent-select-${change['tool_call_id']}',
                              ),
                              semanticLabel: context.strings.selectLabel(
                                change['business_table'] is JsonObject
                                    ? approvalRowName(context, change)
                                    : '${(change['after'] as Map?)?['name'] ?? (change['after'] as Map?)?['title'] ?? (change['before'] as Map?)?['data']?['title'] ?? context.strings.actions}',
                              ),
                              value: selected.contains(change['tool_call_id']),
                              onChanged: blocked
                                  ? null
                                  : (checked) {
                                      final id =
                                          change['tool_call_id']! as String;
                                      select(
                                        checked == true
                                            ? {...selected, id}
                                            : selected.difference({id}),
                                      );
                                    },
                            ),
                          Expanded(child: AgentChangePreview(change: change)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          if (waiting)
            AgentApprovalActions(
              key: ValueKey(selectionProposal),
              selected: selected.length,
              total: changes.length,
              onSetAll: blocked ? null : (value) => select(value ? all : {}),
              onRejectAll: blocked
                  ? null
                  : () => decide(reject: true, rejectAll: true),
              replyText: canCopy ? widget.replyText : null,
              onConfirm: blocked || selected.isEmpty
                  ? null
                  : () => decide(reject: false),
              onReject: blocked || selected.isEmpty
                  ? null
                  : () => decide(reject: true),
              onCancel: blocked
                  ? null
                  : () => _perform((vm) => vm.cancelRun(run.id)),
              onRefresh: blocked || !canRefresh
                  ? null
                  : () => _perform((vm) => vm.refreshRunProposal(run.id)),
            )
          else if (canCopy ||
              resumable ||
              failed && turn.undoneAt == null ||
              run.receipts.isNotEmpty &&
                  run.isTerminal &&
                  turn.undoneAt == null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (canCopy) ReplyCopyButton(text: widget.replyText!),
                  if (failed &&
                      canRefresh &&
                      {
                        'workspace_versionConflict',
                        'workspace_notFound',
                      }.contains(run.failureCode))
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        textStyle: AppTextStyles.footnote,
                      ),
                      onPressed: blocked
                          ? null
                          : () =>
                                _perform((vm) => vm.refreshRunProposal(run.id)),
                      child: Text(context.strings.refreshChanges),
                    ),
                  if (resumable)
                    AgentResumeButton(
                      run: run,
                      onPressed: blocked
                          ? null
                          : (choice) => _perform(
                              (vm) => vm.resumeRun(run.id, selection: choice),
                            ),
                    ),
                  if (resumable)
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        textStyle: AppTextStyles.footnote,
                      ),
                      onPressed: blocked
                          ? null
                          : () => _perform((vm) => vm.cancelRun(run.id)),
                      child: Text(context.strings.cancelRequest),
                    ),
                  if (failed &&
                      turn.undoneAt == null &&
                      !run.retryBudgetExhausted())
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        textStyle: AppTextStyles.footnote,
                      ),
                      onPressed: blocked
                          ? null
                          : () => _perform(
                              (vm) => vm.resumeRun(run.id, retry: true),
                            ),
                      child: Text(context.strings.retry),
                    ),
                  if (run.receipts.isNotEmpty &&
                      run.isTerminal &&
                      turn.undoneAt == null)
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        textStyle: AppTextStyles.footnote,
                      ),
                      onPressed: blocked
                          ? null
                          : () => _perform((vm) => vm.undoRun(run.id)),
                      child: Text(
                        run.receipts.length == 1
                            ? context.strings.undoThisBatch
                            : context.strings.undoAllChangesInThisRequest,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
