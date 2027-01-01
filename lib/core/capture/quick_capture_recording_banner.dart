import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/capture/quick_capture_session_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import '../widgets/app_button.dart';

class QuickCaptureRecordingBanner extends StatelessWidget {
  const QuickCaptureRecordingBanner({
    super.key,
    required this.phase,
    required this.held,
    required this.transcript,
    required this.onStopAndSave,
    required this.onEditDraft,
    required this.onCancel,
  });

  final QuickCapturePhase phase;
  final bool held;
  final String transcript;
  final VoidCallback onStopAndSave;
  final VoidCallback onEditDraft;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = context.strings;
    final recording = phase == QuickCapturePhase.recording;
    final showRelease =
        held && (recording || phase == QuickCapturePhase.finalizing);
    final status = switch (phase) {
      QuickCapturePhase.recording => l.recording,
      QuickCapturePhase.finalizing => l.transcribingAudio,
      _ => l.preparingMicrophone,
    };
    return Container(
      key: const ValueKey('quick-capture-recording-banner'),
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: c.bgSecondary,
        borderRadius: AppRadii.brLg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.mic, size: 18, color: c.accentText),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    showRelease
                        ? '$status\n${l.quickCaptureListeningHint}'
                        : status,
                    style: AppTextStyles.footnote.copyWith(
                      color: c.labelPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (transcript.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              transcript,
              key: const ValueKey('quick-capture-live-transcript'),
              style: AppTextStyles.body.copyWith(color: c.labelPrimary),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              if (recording) ...[
                AppButton(
                  key: const ValueKey('quick-capture-finish-btn'),
                  label: l.quickCaptureStopAndSave,
                  icon: LucideIcons.check,
                  maxLabelLines: null,
                  onPressed: onStopAndSave,
                ),
                AppButton(
                  key: const ValueKey('quick-capture-edit-draft-btn'),
                  label: l.quickCaptureEditDraft,
                  type: AppButtonType.secondary,
                  maxLabelLines: null,
                  onPressed: onEditDraft,
                ),
              ],
              AppButton(
                key: const ValueKey('quick-capture-cancel-btn'),
                label: l.cancel,
                type: AppButtonType.ghost,
                maxLabelLines: null,
                onPressed: onCancel,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class QuickCaptureNoticeBanner extends StatelessWidget {
  const QuickCaptureNoticeBanner({
    super.key,
    required this.message,
    required this.color,
  });

  final String message;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Semantics(
        liveRegion: true,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: c.fill1,
            borderRadius: AppRadii.brMd,
          ),
          child: Text(
            message,
            style: AppTextStyles.footnote.copyWith(color: color),
          ),
        ),
      ),
    );
  }
}
