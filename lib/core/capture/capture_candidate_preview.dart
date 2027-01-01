import 'package:flutter/material.dart';
import 'package:towork/l10n/strings.dart';

import '../../domain/capture/capture_models.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import '../todo/recurrence_preview.dart';
import '../todo/todo_utils.dart';

class CaptureMetaPill extends StatelessWidget {
  const CaptureMetaPill({
    super.key,
    required this.label,
    required this.foreground,
    required this.background,
  });

  final String label;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(color: background, borderRadius: AppRadii.brXs),
    child: Text(
      label,
      style: AppTextStyles.caption.copyWith(color: foreground),
    ),
  );
}

/// Displays V2 1.2 streaming or draft candidates prior to final SQLite commit.
/// Explicitly communicates that these items are not yet saved (C1 2.3).
class CaptureCandidatePreviewList extends StatelessWidget {
  const CaptureCandidatePreviewList({
    super.key,
    required this.candidates,
    required this.now,
    this.isStreaming = false,
  });

  final List<CaptureCandidate> candidates;
  final DateTime now;
  final bool isStreaming;

  @override
  Widget build(BuildContext context) {
    if (candidates.isEmpty) return const SizedBox.shrink();
    final c = AppColors.of(context);
    final l = context.strings;
    return Semantics(
      container: true,
      liveRegion: isStreaming,
      child: Container(
        key: const ValueKey('quick-capture-preview-list'),
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: c.bgSecondary,
          borderRadius: AppRadii.brLg,
          border: Border.all(color: c.separator, width: 0.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isStreaming
                  ? l.quickCapturePreviewHeading
                  : l.quickCaptureDraftPreviewHeading,
              style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < candidates.length; i++) ...[
              if (i > 0)
                Divider(height: 10, thickness: 0.5, color: c.separator),
              _CandidatePreviewRow(candidate: candidates[i], now: now),
            ],
          ],
        ),
      ),
    );
  }
}

class _CandidatePreviewRow extends StatelessWidget {
  const _CandidatePreviewRow({required this.candidate, required this.now});

  final CaptureCandidate candidate;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = context.strings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          candidate.title,
          style: AppTextStyles.body.copyWith(
            color: c.labelPrimary,
            fontWeight: FontWeight.w500,
          ),
        ),
        if (candidate.dueAt != null ||
            candidate.repeatRule != null ||
            candidate.hasReminder ||
            candidate.needsReview) ...[
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (candidate.needsReview)
                CaptureMetaPill(
                  label: l.quickCaptureNeedsReview,
                  foreground: c.accentText,
                  background: c.fill2,
                ),
              if (candidate.dueAt != null)
                CaptureMetaPill(
                  label: dueSmartLabel(candidate.dueAt!, now),
                  foreground: c.labelSecondary,
                  background: c.fill1,
                ),
              if (candidate.repeatRule != null)
                CaptureMetaPill(
                  label: repeatLabelOf(candidate.repeatRule),
                  foreground: c.labelSecondary,
                  background: c.fill1,
                ),
              if (candidate.hasReminder)
                CaptureMetaPill(
                  label: l.quickCaptureReminderBadge,
                  foreground: c.labelSecondary,
                  background: c.fill1,
                ),
            ],
          ),
          if (candidate.repeatRule != null &&
              candidate.repeatTimezone != null &&
              candidate.dueAt != null)
            RecurrencePreview(
              rule: candidate.repeatRule!,
              anchor: candidate.dueAt,
              timezone: candidate.repeatTimezone!,
              includeAnchor: true,
            ),
        ],
      ],
    );
  }
}
