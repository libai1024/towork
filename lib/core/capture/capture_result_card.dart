import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/capture/quick_capture_service.dart';
import '../../domain/capture/capture_models.dart';
import '../../domain/models/todo.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import '../todo/recurrence_preview.dart';
import '../todo/todo_refinement_entry.dart';
import '../todo/todo_utils.dart';
import '../widgets/app_button.dart';
import '../widgets/app_chip.dart';
import '../widgets/app_pressable.dart';
import 'capture_candidate_preview.dart';
import 'capture_copy_labels.dart';

export 'capture_candidate_preview.dart';

/// Post-receipt result card (V1 3.1, V2 1.3–1.4, C1 2.3).
/// Rendered ONLY after a durable receipt has committed.
class CaptureCommittedResultCard extends StatelessWidget {
  const CaptureCommittedResultCard({
    super.key,
    required this.result,
    required this.clarifications,
    required this.now,
    required this.undone,
    required this.onEditTodo,
    required this.onUndo,
    required this.onClarify,
    required this.onDismissClarification,
    this.onCaptureAnother,
  });

  final QuickCaptureCommitResult result;
  final List<CaptureTimeClarification> clarifications;
  final DateTime now;
  final bool undone;
  final ValueChanged<Todo> onEditTodo;
  final VoidCallback onUndo;
  final void Function(CaptureTimeClarification, CaptureTimeOption) onClarify;
  final ValueChanged<int> onDismissClarification;
  final VoidCallback? onCaptureAnother;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = context.strings;
    if (undone) {
      return Semantics(
        liveRegion: true,
        container: true,
        child: Container(
          key: const ValueKey('quick-capture-undone-card'),
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: c.bgSecondary,
            borderRadius: AppRadii.brLg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l.quickCaptureUndoneNotice,
                style: AppTextStyles.body.copyWith(color: c.labelPrimary),
              ),
              if (onCaptureAnother != null) ...[
                const SizedBox(height: AppSpacing.sm),
                AppButton(
                  key: const ValueKey('quick-capture-another-btn'),
                  label: l.quickCaptureNewAnother,
                  type: AppButtonType.secondary,
                  onPressed: onCaptureAnother,
                ),
              ],
            ],
          ),
        ),
      );
    }

    final todos = result.todos;
    final heading = todos.length <= 1
        ? l.quickCaptureSavedSingle
        : l.quickCaptureSavedCount(todos.length);

    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        key: const ValueKey('quick-capture-result-card'),
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: c.bgPrimary,
          borderRadius: AppRadii.brLg,
          border: Border.all(color: c.separator, width: 0.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(LucideIcons.circleCheck, size: 18, color: c.green),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    heading,
                    style: AppTextStyles.subhead.copyWith(
                      color: c.labelPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              l.quickCaptureOfflineDisclosure,
              style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (var i = 0; i < todos.length; i++) ...[
              if (i > 0)
                Divider(height: 12, thickness: 0.5, color: c.separator),
              _SavedTodoRow(
                todo: todos[i],
                now: now,
                needsReview:
                    clarifications.any((cl) => cl.todoId == todos[i].id) ||
                    (todos.length == 1 &&
                        result.trace.parseStatus.requiresAttention &&
                        todos[i].dueAt == null),
                onEdit: () => onEditTodo(todos[i]),
              ),
            ],
            for (final cl in clarifications) ...[
              const SizedBox(height: AppSpacing.sm),
              _TimeClarificationBox(
                clarification: cl,
                onSelect: (opt) => onClarify(cl, opt),
                onDismiss: () => onDismissClarification(cl.candidateIndex),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xxs,
              children: [
                AppButton(
                  key: const ValueKey('quick-capture-undo-btn'),
                  label: l.undo,
                  icon: LucideIcons.undo2,
                  type: AppButtonType.secondary,
                  maxLabelLines: null,
                  onPressed: onUndo,
                ),
                if (onCaptureAnother != null)
                  AppButton(
                    key: const ValueKey('quick-capture-another-btn'),
                    label: l.quickCaptureNewAnother,
                    type: AppButtonType.ghost,
                    maxLabelLines: null,
                    onPressed: onCaptureAnother,
                  ),
                QuickCaptureRefinementAction(committed: result, undone: undone),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SavedTodoRow extends StatelessWidget {
  const _SavedTodoRow({
    required this.todo,
    required this.now,
    required this.needsReview,
    required this.onEdit,
  });

  final Todo todo;
  final DateTime now;
  final bool needsReview;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = context.strings;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                todo.title,
                style: AppTextStyles.body.copyWith(
                  color: c.labelPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 3),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (needsReview)
                    CaptureMetaPill(
                      label: l.quickCaptureNeedsReview,
                      foreground: c.accentText,
                      background: c.fill2,
                    ),
                  if (todo.dueAt != null)
                    CaptureMetaPill(
                      label: dueSmartLabel(todo.dueAt!, now),
                      foreground: c.labelSecondary,
                      background: c.fill1,
                    ),
                  if (todo.repeatRule != null)
                    CaptureMetaPill(
                      label: repeatLabelOf(todo.repeatRule),
                      foreground: c.labelSecondary,
                      background: c.fill1,
                    ),
                  if (todo.remindRules.isNotEmpty)
                    CaptureMetaPill(
                      label: remindRuleLabel(todo.remindRules.first),
                      foreground: c.labelSecondary,
                      background: c.fill1,
                    ),
                ],
              ),
              if (todo.repeatRule != null &&
                  todo.repeatTimezone != null &&
                  todo.dueAt != null)
                RecurrencePreview(
                  rule: todo.repeatRule!,
                  anchor: todo.dueAt,
                  timezone: todo.repeatTimezone!,
                  includeAnchor: true,
                ),
            ],
          ),
        ),
        AppPressable(
          key: ValueKey('quick-capture-edit-${todo.id}'),
          semanticLabel: '${l.quickCaptureEditTask} ${todo.title}',
          onTap: onEdit,
          borderRadius: AppRadii.brMd,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  l.quickCaptureEditTask,
                  style: AppTextStyles.footnote.copyWith(
                    color: c.brand,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TimeClarificationBox extends StatelessWidget {
  const _TimeClarificationBox({
    required this.clarification,
    required this.onSelect,
    required this.onDismiss,
  });

  final CaptureTimeClarification clarification;
  final ValueChanged<CaptureTimeOption> onSelect;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = context.strings;
    return Container(
      key: ValueKey('quick-capture-clarify-${clarification.candidateIndex}'),
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: c.bgSecondary,
        borderRadius: AppRadii.brMd,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.quickCaptureClarifyPrompt(clarification.resolvedTitle),
            style: AppTextStyles.footnote.copyWith(
              color: c.labelPrimary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final option in clarification.options)
                AppChip(
                  key: ValueKey(
                    'quick-capture-clarify-opt-${option.hour}-${option.minute}',
                  ),
                  label: captureTimeOptionLabel(l, option),
                  height: 36,
                  onTap: () => onSelect(option),
                ),
              AppChip(
                key: ValueKey(
                  'quick-capture-clarify-keep-${clarification.candidateIndex}',
                ),
                label: l.quickCaptureClarifyKeepReview,
                height: 36,
                onTap: onDismiss,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
