import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_pressable.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';

/// 设置行随内容增长，整行触控目标至少 44。
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    this.titleWeight = FontWeight.w400,
    this.value,
    this.valueColor,
    this.valueLeading,
    this.showChevron = false,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.semanticLabel,
    this.compact = false,
  });

  final IconData? icon;

  /// 自定义左侧（头像/状态点等），优先于 [icon]。
  final Widget? leading;
  final String title;

  /// 标题字重；用户卡行用 w500（subhead 感）。
  final FontWeight titleWeight;

  /// 右侧值（`footnote labelTertiary`）。
  final String? value;
  final Color? valueColor;
  final Widget? valueLeading;
  final bool showChevron;

  /// 自定义尾部（Switch/spinner/徽标组），与 value/chevron 并存时排在最后。
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;
  final String? semanticLabel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final inset = ios
        ? 14.0
        : compact
        ? 2.0
        : AppSpacing.sm;
    final caption = Text(
      title,
      style: AppTextStyles.rowTitle.copyWith(
        color: enabled ? c.labelPrimary : c.labelQuaternary,
        fontWeight: titleWeight,
      ),
    );
    final disclosure = Padding(
      padding: const EdgeInsetsDirectional.only(start: 4),
      child: Icon(
        ios ? CupertinoIcons.chevron_forward : LucideIcons.chevronRight,
        size: ios ? 15 : 16,
        color: ios ? c.labelTertiary : c.labelQuaternary,
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final tight =
            MediaQuery.textScalerOf(context).scale(17) > 21 ||
            constraints.maxWidth < 315;
        final stackValue = ios && value != null && tight;
        // Keep the full account name and badge readable in a narrow row.
        final stackBadge =
            tight && leading != null && trailing != null && value == null;
        final label = !stackBadge
            ? caption
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [caption, const SizedBox(height: 2), trailing!],
              );
        Widget detail() => Text(
          value!,
          style: (ios ? AppTextStyles.callout : AppTextStyles.footnote)
              .copyWith(color: valueColor ?? c.labelSecondary),
          textAlign: stackValue ? TextAlign.start : TextAlign.end,
        );
        final content = Container(
          constraints: BoxConstraints(minHeight: compact ? 44 : 48),
          padding: EdgeInsets.symmetric(
            horizontal: inset,
            vertical: ios ? 6 : 3,
          ),
          child: Row(
            children: [
              if (leading != null) ...[
                leading!,
                const SizedBox(width: 8),
              ] else if (icon != null) ...[
                Icon(
                  icon,
                  size: ios ? 20 : 18,
                  color: enabled ? c.labelSecondary : c.labelQuaternary,
                ),
                SizedBox(width: ios ? 10 : 8),
              ],
              Expanded(
                child: !stackValue
                    ? label
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          caption,
                          const SizedBox(height: 2),
                          if (valueLeading == null)
                            detail()
                          else
                            Row(
                              children: [
                                valueLeading!,
                                const SizedBox(width: 6),
                                Expanded(child: detail()),
                              ],
                            ),
                        ],
                      ),
              ),
              if (!stackValue) ...[
                ?valueLeading,
                if (value != null)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * .4,
                    ),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(start: 8),
                      child: detail(),
                    ),
                  ),
              ],
              if (ios && showChevron) ...[
                if (!stackBadge) ?trailing,
                disclosure,
              ] else ...[
                if (showChevron) disclosure,
                if (!stackBadge) ?trailing,
              ],
            ],
          ),
        );
        if (onTap == null && enabled) {
          return semanticLabel == null
              ? content
              : Semantics(label: semanticLabel, child: content);
        }
        return AppPressable(
          onTap: enabled ? onTap : null,
          behavior: HitTestBehavior.opaque,
          semanticLabel: semanticLabel,
          child: content,
        );
      },
    );
  }
}
