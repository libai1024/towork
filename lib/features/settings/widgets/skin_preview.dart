import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/home_work_mark.dart';
import '../../../core/widgets/plush_edge.dart';
import '../../../core/widgets/voice_prompt_wave.dart';
import '../../../domain/settings/appearance_skin.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/summer_surf_palette.dart';
import '../../../theme/winter_home_palette.dart';

/// Scale the whole portrait viewport together, including its safe areas.
/// The card owns the label, selection state and all input.
class SkinPreview extends StatelessWidget {
  const SkinPreview({super.key, required this.skin});
  final AppearanceSkin skin;
  static const viewport = Size(390, 844);

  @override
  Widget build(BuildContext context) {
    final bright = Theme.of(context).brightness == Brightness.light;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: AspectRatio(
            aspectRatio: viewport.aspectRatio,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: FittedBox(
                child: SizedBox.fromSize(
                  size: viewport,
                  child: Theme(
                    data: bright
                        ? AppTheme.lightFor(skin)
                        : AppTheme.darkFor(skin),
                    child: MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        size: viewport,
                        textScaler: TextScaler.noScaling,
                        disableAnimations: true,
                      ),
                      child: const PlushEdgeScope(
                        quietInwardEdges: true,
                        child: _HomeSample(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeSample extends StatelessWidget {
  const _HomeSample();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final felt = PlushEdgeScope.referenceHomeOf(context);
    final surf = SummerSurfPalette.maybeOf(context);
    final ink = surf?.ink ?? colors.labelPrimary;
    final paper = felt
        ? WinterHomePalette.of(context).center
        : surf?.ground ?? colors.bgGround;
    Widget control(IconData icon) => SizedBox.square(
      dimension: 48,
      child: Center(
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: felt ? null : surf?.disc ?? colors.bgTertiary,
            border: surf == null
                ? null
                : Border.all(color: surf.discEdge, width: .8),
          ),
          child: Icon(icon, color: ink, size: felt ? 22 : 20),
        ),
      ),
    );
    Widget rail(List<IconData> icons) => GlassSurface(
      floatingRail: true,
      homeSurface: HomeSurface.rail,
      blur: 0,
      elevated: false,
      radius: 24,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final icon in icons)
            SizedBox.square(
              dimension: 48,
              child: Icon(icon, color: ink, size: 20),
            ),
        ],
      ),
    );
    return ColoredBox(
      color: paper,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 56, 16, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                rail([LucideIcons.menu]),
                rail([
                  LucideIcons.search,
                  LucideIcons.listTodo,
                  LucideIcons.squarePen,
                ]),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const HomeWorkMark(width: 37),
                      const SizedBox(width: 12),
                      Text(
                        context.strings.homePrompt,
                        style: AppTextStyles.homeGreeting.copyWith(
                          fontSize: 28,
                          color: ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: felt
                ? const EdgeInsets.fromLTRB(18, 24, 18, 38)
                : const EdgeInsets.fromLTRB(12, 0, 12, 34),
            child: GlassSurface(
              radius: 28,
              blur: 0,
              homeSurface: HomeSurface.composer,
              padding: const EdgeInsets.all(4),
              child: Row(
                children: [
                  control(LucideIcons.plus),
                  Expanded(
                    child: VoicePromptWave(
                      color: voicePromptInk(context),
                      label: Text(
                        context.strings.holdToTalk,
                        style: voicePromptStyle(context, true),
                      ),
                    ),
                  ),
                  control(LucideIcons.keyboard),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
