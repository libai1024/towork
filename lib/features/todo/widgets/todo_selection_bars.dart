import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/workspace_nav_bar.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';

double _width(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.localeOf(context),
  )..layout();
  final width = painter.width.ceilToDouble();
  painter.dispose();
  return width;
}

class TodoSelectionHeader extends StatelessWidget {
  const TodoSelectionHeader({
    super.key,
    required this.count,
    required this.total,
    required this.onCancel,
    required this.onToggleAll,
  });

  final int count, total;
  final VoidCallback onCancel, onToggleAll;

  @override
  Widget build(BuildContext context) {
    final l = context.strings;
    final title = l.selectedBuildselectionbar(count);
    final selectedAll = count == total && count > 0;
    final toggle = selectedAll ? l.deselectAll : l.selectAll;
    final style = AppTextStyles.subhead.copyWith(
      color: AppColors.of(context).labelPrimary,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final action = AppTextStyles.body.copyWith(fontWeight: FontWeight.w600);
        // Reserve both toggle states to keep the header steady on selection.
        final widest = [l.selectAll, l.deselectAll, l.cancel]
            .map((label) => _width(context, label, action))
            .reduce((a, b) => a > b ? a : b);
        final textWidth = _width(context, title, style);
        final compact = textWidth + 2 * (widest + 32) > constraints.maxWidth;
        final side = compact ? 48.0 : widest + 32;
        Widget button(String label, IconData icon, VoidCallback? onTap) =>
            SizedBox(
              width: side,
              child: compact
                  ? WorkspaceToolbarAction(
                      icon: icon,
                      label: label,
                      onTap: onTap,
                    )
                  : AppButton(
                      label: label,
                      type: AppButtonType.ghost,
                      onPressed: onTap,
                    ),
            );
        return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            children: [
              button(l.cancel, LucideIcons.x, onCancel),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  label: title,
                  excludeSemantics: true,
                  child: Text(
                    textWidth <= constraints.maxWidth - 2 * side
                        ? title
                        : '$count',
                    style: style,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              button(
                toggle,
                selectedAll ? LucideIcons.squareMinus : LucideIcons.listChecks,
                total > 0 ? onToggleAll : null,
              ),
            ],
          ),
        );
      },
    );
  }
}

class TodoBatchBar extends StatelessWidget {
  const TodoBatchBar({
    super.key,
    required this.count,
    required this.onComplete,
    required this.onCategory,
    required this.onDeadline,
    required this.onDelete,
  });

  final int count;
  final VoidCallback? onComplete;
  final VoidCallback onCategory, onDeadline, onDelete;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context), l = context.strings;
    final actions = [
      (LucideIcons.check, l.complete, onComplete),
      (LucideIcons.folder, l.changeCategory, onCategory),
      (LucideIcons.calendar, l.changeDueDate, onDeadline),
      (LucideIcons.trash2, l.deleteLabel, onDelete),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.bgPrimary,
        border: Border(top: BorderSide(color: c.separator, width: 0.5)),
      ),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final slot = constraints.maxWidth / actions.length;
            final style = AppTextStyles.caption;
            final compact = actions.any(
              (item) => _width(context, item.$2, style) > slot - 6,
            );
            Widget action(IconData icon, String label, VoidCallback? callback) {
              final enabled = count > 0 && callback != null;
              final control = AppPressable(
                onTap: enabled ? callback : null,
                semanticLabel: l.selectedAction(label, count),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 56),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        size: compact ? 23 : 20,
                        color: enabled ? c.labelPrimary : c.labelTertiary,
                      ),
                      if (!compact) ...[
                        const SizedBox(height: 2),
                        Text(
                          label,
                          style: style.copyWith(
                            color: enabled ? c.labelSecondary : c.labelTertiary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
              return Expanded(
                child: compact
                    ? Tooltip(
                        message: label,
                        excludeFromSemantics: true,
                        child: control,
                      )
                    : control,
              );
            }

            return Row(
              children: [
                for (final (icon, label, callback) in actions)
                  action(icon, label, callback),
              ],
            );
          },
        ),
      ),
    );
  }
}
