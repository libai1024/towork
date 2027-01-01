import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/capture/quick_capture_service.dart';
import '../../domain/capture/capture_models.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import '../widgets/app_button.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/app_toast.dart';
import 'capture_copy_labels.dart';

/// Displays immutable capture source metadata, `待整理` review state, and raw
/// transcript inspection/clearing inside `TodoDetailSheet` (V1 2.3).
class TodoCaptureTraceSection extends ConsumerWidget {
  const TodoCaptureTraceSection({super.key, required this.todoId});

  final String todoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final traceAsync = ref.watch(todoCaptureTraceProvider(todoId));
    final trace = traceAsync.valueOrNull;
    if (trace == null) return const SizedBox.shrink();

    final c = AppColors.of(context);
    final l = context.strings;
    final needsReview = trace.effectiveItemStatus.requiresAttention;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Container(
        key: const ValueKey('todo-capture-trace-card'),
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: c.bgSecondary,
          borderRadius: AppRadii.brXl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(LucideIcons.mic, size: 16, color: c.labelSecondary),
                Text(
                  l.quickCaptureSourceHeading,
                  style: AppTextStyles.footnote.copyWith(
                    color: c.labelSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  captureSourceLabel(l, trace.source),
                  style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
                ),
                if (needsReview)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: c.fill2,
                      borderRadius: AppRadii.brXs,
                    ),
                    child: Text(
                      l.quickCaptureNeedsReview,
                      style: AppTextStyles.caption.copyWith(
                        color: c.accentText,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (trace.hasRawText) ...[
              Text(
                l.quickCaptureRawTranscriptLabel,
                style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 2,
                    height: 20,
                    margin: const EdgeInsets.only(top: 2),
                    decoration: BoxDecoration(
                      color: c.labelSecondary,
                      borderRadius: AppRadii.brFull,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SelectableText(
                      '「${trace.rawText}」',
                      key: const ValueKey('todo-capture-raw-text'),
                      style: AppTextStyles.footnote.copyWith(
                        color: c.labelPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ] else
              Text(
                l.quickCaptureTranscriptCleared,
                key: const ValueKey('todo-capture-raw-cleared'),
                style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
              ),
            if (trace.hasRawText || needsReview) ...[
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                children: [
                  if (needsReview)
                    AppButton(
                      key: const ValueKey('todo-capture-mark-reviewed'),
                      label: l.quickCaptureMarkReviewed,
                      type: AppButtonType.secondary,
                      maxLabelLines: null,
                      onPressed: () async {
                        await ref
                            .read(quickCaptureServiceProvider)
                            .markTodoReviewed(todoId);
                      },
                    ),
                  if (trace.hasRawText)
                    AppButton(
                      key: const ValueKey('todo-capture-clear-raw'),
                      label: l.quickCaptureClearTranscriptAction,
                      type: AppButtonType.ghost,
                      maxLabelLines: null,
                      onPressed: () => _confirmClear(context, ref, trace),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _confirmClear(
    BuildContext context,
    WidgetRef ref,
    CaptureTrace trace,
  ) async {
    final l = context.strings;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l.quickCaptureClearTranscriptTitle,
      message: l.quickCaptureClearTranscriptMessage,
      confirmLabel: l.quickCaptureClearTranscriptAction,
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    await ref
        .read(quickCaptureServiceProvider)
        .clearTranscript(trace.captureId);
    if (context.mounted) {
      AppToast.show(context, message: l.quickCaptureTranscriptCleared);
    }
  }
}
