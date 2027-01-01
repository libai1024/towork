import 'package:flutter/material.dart';

import '../../l10n/strings.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../widgets/app_button.dart';
import '../widgets/app_sheet.dart';

Future<bool> confirmTodoAction(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  bool destructive = false,
}) async {
  final colors = AppColors.of(context);
  return await AppSheet.show<bool>(
        context,
        child: Builder(
          builder: (sheet) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: AppTextStyles.title2.copyWith(
                    color: colors.labelPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  style: AppTextStyles.body.copyWith(
                    color: colors.labelSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                AppButton(
                  label: action,
                  type: destructive
                      ? AppButtonType.destructive
                      : AppButtonType.primary,
                  maxLabelLines: null,
                  expand: true,
                  onPressed: () => Navigator.of(sheet).pop(true),
                ),
                const SizedBox(height: 8),
                AppButton(
                  label: context.strings.cancel,
                  type: AppButtonType.secondary,
                  expand: true,
                  onPressed: () => Navigator.of(sheet).pop(false),
                ),
              ],
            ),
          ),
        ),
      ) ??
      false;
}
