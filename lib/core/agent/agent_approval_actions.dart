import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/strings.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../widgets/reply_copy_button.dart';

class AgentApprovalActions extends StatelessWidget {
  const AgentApprovalActions({
    super.key,
    required this.selected,
    required this.total,
    this.onSetAll,
    this.onRejectAll,
    required this.onConfirm,
    required this.onReject,
    required this.onCancel,
    this.onRefresh,
    this.replyText,
  });

  final int selected;
  final int total;
  bool get multiple => total > 1;
  final ValueChanged<bool>? onSetAll;
  final VoidCallback? onRejectAll;
  final VoidCallback? onConfirm, onReject, onRefresh, onCancel;
  final String? replyText;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final c = AppColors.of(context);
    final style = ButtonStyle(
      textStyle: WidgetStatePropertyAll(AppTextStyles.footnote),
      minimumSize: const WidgetStatePropertyAll(Size(44, 32)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 10),
      ),
      tapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
    );
    return OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      overflowAlignment: OverflowBarAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (replyText != null) ReplyCopyButton(text: replyText!),
            MenuAnchor(
              menuChildren: [
                if (multiple && onSetAll != null)
                  MenuItemButton(
                    onPressed: () => onSetAll!(selected != total),
                    child: Text(
                      selected == total ? s.deselectAll : s.selectAll,
                    ),
                  ),
                if (multiple && onRejectAll != null)
                  MenuItemButton(
                    key: const ValueKey('agent-reject-all'),
                    onPressed: onRejectAll,
                    child: Text(s.rejectAllPending(total)),
                  ),
                if (onRefresh != null)
                  MenuItemButton(
                    onPressed: onRefresh,
                    child: Text(s.refreshChanges),
                  ),
                MenuItemButton(
                  onPressed: onCancel,
                  child: Text(s.cancelRequest),
                ),
              ],
              builder: (context, menu, _) => IconButton(
                key: const ValueKey('agent-approval-more'),
                tooltip: s.more,
                icon: Icon(
                  LucideIcons.ellipsis,
                  size: 18,
                  color: c.labelSecondary,
                ),
                onPressed: onCancel == null
                    ? null
                    : (menu.isOpen ? menu.close : menu.open),
              ),
            ),
          ],
        ),
        if (multiple && selected == 0)
          TextButton(
            key: const ValueKey('agent-select-all'),
            onPressed: onSetAll == null ? null : () => onSetAll!(true),
            child: Text(s.selectAll),
          )
        else
          LayoutBuilder(
            builder: (context, space) {
              final buttons = [
                TextButton(
                  key: const ValueKey('agent-reject'),
                  onPressed: onReject,
                  style: style,
                  child: Text(
                    multiple ? s.rejectSelected(selected) : s.rejectAction,
                  ),
                ),
                FilledButton(
                  key: const ValueKey('agent-approve'),
                  onPressed: onConfirm,
                  style: style,
                  child: Text(
                    multiple ? s.confirmSelection(selected) : s.confirm,
                  ),
                ),
              ];
              // Preserve the action pair on one row at typical sizes. Very
              // large text needs a full line for the longer translations.
              final em = MediaQuery.textScalerOf(context)
                  .scale(AppTextStyles.footnote.fontSize!);
              if (space.maxWidth < 11 * em) {
                return OverflowBar(
                  overflowAlignment: OverflowBarAlignment.end,
                  children: buttons,
                );
              }
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final button in buttons) Flexible(child: button),
                ],
              );
            },
          ),
      ],
    );
  }
}
