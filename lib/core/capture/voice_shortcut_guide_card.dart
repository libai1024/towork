import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';

/// Platform-aware summary card describing how to invoke one-shot system voice
/// quick capture on iOS (Shortcuts / Action Button / Control Center) or Android
/// (home-screen Voice Capture widget).
class VoiceShortcutGuideCard extends StatelessWidget {
  const VoiceShortcutGuideCard({super.key, this.platformOverride});

  final TargetPlatform? platformOverride;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = context.strings;
    final platform = platformOverride ?? Theme.of(context).platform;
    final isApple =
        platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
    final title = isApple
        ? l.voiceShortcutIosEntryTitle
        : l.voiceShortcutAndroidWidgetEntryTitle;
    final detail = isApple
        ? l.voiceShortcutIosEntryDetail
        : l.voiceShortcutAndroidWidgetEntryDetail;

    return Semantics(
      container: true,
      label: '$title $detail',
      child: ExcludeSemantics(
        child: Container(
          key: const ValueKey('voice-shortcut-guide-card'),
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: c.bgSecondary,
            borderRadius: AppRadii.brLg,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(LucideIcons.mic, size: 18, color: c.labelSecondary),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyles.body.copyWith(color: c.labelPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: AppTextStyles.footnote.copyWith(
                        color: c.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
