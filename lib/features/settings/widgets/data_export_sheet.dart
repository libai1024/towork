import 'package:flutter/material.dart';

import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../domain/workspace/export_section.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';

Future<Set<ExportSection>?> chooseExportSections(BuildContext context) =>
    AppSheet.show<Set<ExportSection>>(
      context,
      title: context.strings.chooseExportData,
      child: const _DataExportSheet(),
    );

class _DataExportSheet extends StatefulWidget {
  const _DataExportSheet();

  @override
  State<_DataExportSheet> createState() => _DataExportSheetState();
}

class _DataExportSheetState extends State<_DataExportSheet> {
  final _selection = {...ExportSection.defaults};

  String _label(AppLocalizations strings, ExportSection section) =>
      switch (section) {
        ExportSection.tasks => strings.exportTasksAndCategories,
        ExportSection.tables => strings.exportTablesAndRows,
        ExportSection.reports => strings.exportReportArchives,
        ExportSection.chatTitles => strings.exportChatTitles,
        ExportSection.memories => strings.exportMemoryContent,
      };

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final strings = context.strings;
    return SingleChildScrollView(
      primary: false,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            strings.plainJsonExportNotice,
            style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final section in ExportSection.values)
            CheckboxListTile.adaptive(
              key: ValueKey(section),
              contentPadding: EdgeInsets.zero,
              title: Text(
                _label(strings, section),
                style: AppTextStyles.body.copyWith(color: c.labelPrimary),
              ),
              activeColor: c.brand,
              checkColor: c.onBrand,
              value: _selection.contains(section),
              onChanged: (checked) {
                setState(() {
                  if (checked == true) {
                    _selection.add(section);
                  } else {
                    _selection.remove(section);
                  }
                });
              },
            ),
          const SizedBox(height: AppSpacing.sm),
          AppButton(
            label: strings.exportJsonFile,
            expand: true,
            maxLabelLines: null,
            enabled: _selection.isNotEmpty,
            onPressed: () =>
                Navigator.of(context)
                    .pop(Set<ExportSection>.unmodifiable(_selection)),
          ),
        ],
      ),
    );
  }
}
