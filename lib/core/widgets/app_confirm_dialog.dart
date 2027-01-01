import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';

import 'app_button.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_text_styles.dart';

/// 居中确认弹窗：bgPrimary、r-xl、遮罩 #0009（规范 §4.5）。
/// 返回 true = 用户点了确认。
Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String? confirmLabel,
  String? cancelLabel,
  bool destructive = false,
}) async {
  final c = AppColors.of(context);
  final result = await showDialog<bool>(
    context: context,
    barrierColor: c.scrim,
    builder: (dialogContext) {
      return Dialog(
        backgroundColor: c.bgPrimary,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: AppRadii.brXl),
        constraints: const BoxConstraints(maxWidth: 430),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTextStyles.title2.copyWith(color: c.labelPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                style: AppTextStyles.body.copyWith(color: c.labelSecondary),
              ),
              const SizedBox(height: 20),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 8,
                overflowSpacing: 4,
                children: [
                  AppButton(
                    label: cancelLabel ?? context.strings.cancel,
                    maxLabelLines: null,
                    type: AppButtonType.ghost,
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                  ),
                  AppButton(
                    label: confirmLabel ?? context.strings.confirm,
                    maxLabelLines: null,
                    type: destructive
                        ? AppButtonType.destructive
                        : AppButtonType.primary,
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  return result ?? false;
}
