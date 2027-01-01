import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/plush_edge.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_skin_theme.dart';
import '../../../theme/summer_surf_palette.dart';

/// The visible disc and its tap area are independent. In the single-row
/// composer both end controls keep the same inset when the action changes.
class ChatComposerButton extends StatelessWidget {
  const ChatComposerButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    required this.target,
    required this.singleRow,
    this.filled = false,
    this.onLongPress,
    this.longPressHint,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap, onLongPress;
  final String? longPressHint;
  final double target;
  final bool singleRow, filled;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final felt = PlushEdgeScope.referenceHomeOf(context);
    final white = AppSkinTheme.warmWhiteOf(context);
    final surf = SummerSurfPalette.maybeOf(context);
    final disc =
        (singleRow && (!felt || filled)) ||
        ((white || surf != null) && !filled);
    final color = switch ((filled, surf)) {
      (true, _) =>
        surf?.action ?? (icon == LucideIcons.arrowUp ? c.accent : c.brand),
      (false, final palette?) => palette.disc,
      _ when felt => Colors.transparent,
      _ when white => c.bgTertiary,
      _ => singleRow ? c.fill1 : Colors.transparent,
    };
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      triggerMode: onLongPress == null ? null : TooltipTriggerMode.manual,
      child: Semantics(
        onLongPressHint: longPressHint,
        child: AppPressable(
          minSize: target,
          semanticLabel: label,
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(30),
          child: SizedBox.square(
            dimension: target,
            child: Padding(
              padding: EdgeInsets.all(disc ? (target - 36) / 2 : 0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: filled
                      ? null
                      : surf == null
                      ? c.composerControlBorder(context)
                      : Border.all(color: surf.discEdge, width: .7),
                  color: color,
                ),
                child: Icon(
                  icon,
                  size: disc ? 20 : 22,
                  color: filled
                      ? surf?.onAction ??
                            (icon == LucideIcons.arrowUp
                                ? c.onAccent
                                : c.onBrand)
                      : surf?.ink ?? c.labelPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
