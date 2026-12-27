import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/clipboard_feedback.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';

/// This reader owns no editor or write callback. Keep the original string
/// intact for selection, line breaks and copying, including long pasted notes.
Future<void> showFullCellText(
  BuildContext context, {
  required String label,
  required String value,
}) => AppSheet.show<void>(
  context,
  title: label,
  child: Builder(
    builder: (sheetContext) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(sheetContext).height * .74,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: SizedBox(
                width: double.infinity,
                child: SelectionArea(
                  child: Text(
                    value,
                    style: AppTextStyles.body.copyWith(
                      height: 1.56,
                      color: AppColors.of(sheetContext).labelPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: AppButton(
              label: sheetContext.strings.copyFullText,
              icon: LucideIcons.copy,
              expand: true,
              type: AppButtonType.secondary,
              onPressed: () => copyTextWithFeedback(sheetContext, value),
            ),
          ),
        ],
      ),
    ),
  ),
);
