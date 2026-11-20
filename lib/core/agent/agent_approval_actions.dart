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
    required this.multiple,
    required this.onConfirm,
    required this.onReject,
    required this.onCancel,
    this.onRefresh,
    this.replyText,
  });

  final int selected;
  final bool multiple;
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
    return Row(
      children: [
        if (replyText != null) ReplyCopyButton(text: replyText!),
        MenuAnchor(
          menuChildren: [
            if (onRefresh != null)
              MenuItemButton(
                onPressed: onRefresh,
                child: Text(s.refreshChanges),
              ),
            MenuItemButton(onPressed: onCancel, child: Text(s.cancelRequest)),
          ],
          builder: (context, menu, _) => IconButton(
            key: const ValueKey('agent-approval-more'),
            tooltip: s.more,
            icon: Icon(LucideIcons.ellipsis, size: 18, color: c.labelSecondary),
            onPressed: onCancel == null
                ? null
                : (menu.isOpen ? menu.close : menu.open),
          ),
        ),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: TextButton(
                  key: const ValueKey('agent-reject'),
                  onPressed: onReject,
                  style: style,
                  child: Text(
                    s.rejectAction,
                    semanticsLabel: multiple
                        ? s.rejectSelected(selected)
                        : null,
                  ),
                ),
              ),
              Flexible(
                flex: 2,
                child: FilledButton(
                  key: const ValueKey('agent-approve'),
                  onPressed: onConfirm,
                  style: style,
                  child: Text(
                    multiple ? s.confirmSelection(selected) : s.confirm,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
