import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/todo/todo_refinement_service.dart';
import '../../domain/todo/todo_refinement.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import '../agent/agent_change_preview.dart';
import '../ai/brand_logos.dart';
import '../widgets/app_button.dart';

String todoRefinementErrorMessage(
  AppLocalizations strings,
  TodoRefinementFailureReason reason,
) => switch (reason) {
  TodoRefinementFailureReason.missingKey => strings.modelApiKeyRequired,
  TodoRefinementFailureReason.noActiveCategories =>
    strings.todoRefineNoActiveCategories,
  TodoRefinementFailureReason.consentDenied => strings.todoRefineConsentDenied,
  TodoRefinementFailureReason.accountRestricted ||
  TodoRefinementFailureReason.configurationChanged =>
    strings.todoRefineAccountRestricted,
  TodoRefinementFailureReason.rateLimited =>
    strings.modelRateLimitReachedTryAgainLater,
  TodoRefinementFailureReason.quotaExhausted =>
    strings.thisAccountIsOutOfQuotaSelect,
  TodoRefinementFailureReason.networkOrTimeout =>
    strings.connectionInterruptedOrModelTimedOutTry,
  TodoRefinementFailureReason.providerUnavailable =>
    strings.modelProviderUnavailable,
  TodoRefinementFailureReason.invalidSuggestion =>
    strings.todoRefineInvalidSuggestion,
  TodoRefinementFailureReason.sourceUndone ||
  TodoRefinementFailureReason.sourceMissing => strings.todoRefineSourceUndone,
  TodoRefinementFailureReason.versionConflict =>
    strings.todoRefineStaleConflict,
  TodoRefinementFailureReason.duplicateAdoption =>
    strings.todoRefineDuplicateIgnored,
  TodoRefinementFailureReason.cancelled => strings.requestStopped,
  TodoRefinementFailureReason.storageFailure =>
    strings.couldntCompleteTheActionYourDataIs,
};

String todoRefinementKindLabel(AppLocalizations s, TodoRefinementKind kind) =>
    switch (kind) {
      TodoRefinementKind.category => s.category,
      TodoRefinementKind.steps => s.steps,
      TodoRefinementKind.split => s.todoRefineKindSplit,
    };

IconData todoRefinementKindIcon(TodoRefinementKind kind) => switch (kind) {
  TodoRefinementKind.category => LucideIcons.folder,
  TodoRefinementKind.steps => LucideIcons.listChecks,
  TodoRefinementKind.split => LucideIcons.gitFork,
};

/// Displays active model identity, outbound transmission scope disclosure, and
/// generate / stop / configure-key controls.
class TodoRefinementModelBar extends StatelessWidget {
  const TodoRefinementModelBar({
    super.key,
    required this.modelTarget,
    required this.unavailable,
    required this.missingKey,
    required this.modelsLoading,
    required this.requesting,
    required this.hasSuggestion,
    required this.hasFailure,
    required this.onStop,
    required this.onOpenModels,
    required this.onReloadModels,
    required this.onGenerate,
  });

  final TodoRefinementModelTarget? modelTarget;
  final bool unavailable;
  final bool missingKey;
  final bool modelsLoading;
  final bool requesting;
  final bool hasSuggestion;
  final bool hasFailure;
  final VoidCallback onStop;
  final VoidCallback onOpenModels;
  final VoidCallback onReloadModels;
  final VoidCallback onGenerate;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (modelTarget case (
          label: final label?,
          brand: final brand,
          version: _,
        )) ...[
          Row(
            children: [
              BrandLogo(brand: brand),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  label,
                  style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
        ],
        Text(
          unavailable
              ? s.couldntLoadModelSettings
              : missingKey
              ? s.modelApiKeyRequired
              : s.todoRefineDisclosure,
          style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
        ),
        if (!hasSuggestion) ...[
          const SizedBox(height: AppSpacing.sm),
          if (requesting)
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AppButton(
                  key: const ValueKey('todo-refine-stop'),
                  label: s.stopGenerating,
                  icon: LucideIcons.square,
                  type: AppButtonType.secondary,
                  maxLabelLines: null,
                  onPressed: onStop,
                ),
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(
                    s.generating,
                    style: AppTextStyles.footnote.copyWith(
                      color: c.labelSecondary,
                    ),
                  ),
                ),
              ],
            )
          else if (missingKey)
            AppButton(
              key: const ValueKey('todo-refine-open-models'),
              label: s.modelsAndUsageBuild,
              type: AppButtonType.secondary,
              maxLabelLines: null,
              onPressed: onOpenModels,
            )
          else
            AppButton(
              key: const ValueKey('todo-refine-generate'),
              label: unavailable || hasFailure
                  ? s.retry
                  : s.todoRefineGenerateAction,
              icon: LucideIcons.sparkles,
              type: AppButtonType.primary,
              maxLabelLines: null,
              loading: modelsLoading,
              enabled: unavailable || modelTarget != null,
              onPressed: unavailable ? onReloadModels : onGenerate,
            ),
        ],
      ],
    );
  }
}

/// Renders a locally validated [TodoRefinementSuggestion] using
/// [AgentChangePreview] with per-call selection, rejection, and adoption.
class TodoRefinementProposalCard extends StatelessWidget {
  const TodoRefinementProposalCard({
    super.key,
    required this.suggestion,
    required this.selectedCallIds,
    required this.busy,
    required this.adopting,
    required this.onToggleCall,
    required this.onReject,
    required this.onAdopt,
  });

  final TodoRefinementSuggestion suggestion;
  final Set<String> selectedCallIds;
  final bool busy;
  final bool adopting;
  final void Function(String callId, bool checked) onToggleCall;
  final VoidCallback onReject;
  final VoidCallback onAdopt;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    final changes = suggestion.calls;
    final multiple = changes.length > 1;
    return Container(
      key: const ValueKey('todo-refine-suggestion-card'),
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: c.bgSecondary,
        borderRadius: AppRadii.brLg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.todoRefineSuggestionHeading(changes.length),
            style: AppTextStyles.subhead.copyWith(
              color: c.labelPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final (index, call) in changes.indexed) ...[
            if (index > 0)
              Divider(height: 12, thickness: .5, color: c.separator),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (multiple)
                  Checkbox(
                    key: ValueKey('todo-refine-select-${call['tool_call_id']}'),
                    semanticLabel: s.selectLabel(
                      '${(call['after'] as Map?)?['title'] ?? (call['before'] as Map?)?['data']?['title'] ?? s.task}',
                    ),
                    value: selectedCallIds.contains(call['tool_call_id']),
                    onChanged: busy
                        ? null
                        : (checked) => onToggleCall(
                            call['tool_call_id']! as String,
                            checked == true,
                          ),
                  ),
                Expanded(child: AgentChangePreview(change: call)),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              AppButton(
                key: const ValueKey('todo-refine-reject'),
                label: s.rejectAction,
                type: AppButtonType.ghost,
                enabled: !busy,
                maxLabelLines: null,
                onPressed: onReject,
              ),
              AppButton(
                key: const ValueKey('todo-refine-adopt'),
                label: multiple
                    ? s.todoRefineAdoptSelected(selectedCallIds.length)
                    : s.todoRefineAdoptAction,
                type: AppButtonType.primary,
                enabled: !busy && selectedCallIds.isNotEmpty,
                loading: adopting,
                maxLabelLines: null,
                onPressed: onAdopt,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
