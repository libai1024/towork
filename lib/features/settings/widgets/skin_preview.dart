import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/home_work_mark.dart';
import '../../../core/widgets/plush_edge.dart';
import '../../../domain/settings/appearance_skin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/winter_home_palette.dart';

/// A miniature of the actual home materials in the current brightness.
/// Its parent row owns the action, label and selection semantics.
class SkinPreview extends StatelessWidget {
  const SkinPreview({super.key, required this.skin});
  final AppearanceSkin skin;

  @override
  Widget build(BuildContext context) {
    final bright = Theme.of(context).brightness == Brightness.light;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: MediaQuery.textScalerOf(context).scale(14) > 21 ? 68 : 92,
              child: FittedBox(
                child: Theme(
                  data: bright
                      ? AppTheme.lightFor(skin)
                      : AppTheme.darkFor(skin),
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
    );
  }
}

class _HomeSample extends StatelessWidget {
  const _HomeSample();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final felt = PlushEdgeScope.referenceHomeOf(context);
    final paper = felt ? WinterHomePalette.of(context).center : colors.bgGround;
    Widget rail(List<IconData> icons) => GlassSurface(
      floatingRail: true,
      winterSurface: WinterSurface.rail,
      blur: 0,
      elevated: false,
      radius: 20,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final icon in icons)
            SizedBox.square(dimension: 38, child: Icon(icon, size: 21)),
        ],
      ),
    );
    return Container(
      width: 276,
      height: 178,
      padding: const EdgeInsets.all(16),
      color: paper,
      child: IconTheme(
        data: IconThemeData(color: colors.labelPrimary, size: 23),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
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
            const HomeWorkMark(width: 32),
            const GlassSurface(
              radius: 24,
              blur: 0,
              winterSurface: WinterSurface.composer,
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(LucideIcons.plus),
                  Icon(LucideIcons.audioLines),
                  Icon(LucideIcons.keyboard),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
