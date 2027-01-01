import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/workspace_action_menu.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_text_styles.dart';

enum ReportChoice { week, previousWeek, month, previousMonth, choose }

Future<ReportChoice?> showReportMenu(BuildContext anchor) {
  final s = anchor.strings;
  return showWorkspaceActionMenu<ReportChoice>(
    anchor,
    items: [
      (
        value: ReportChoice.week,
        label: s.thisWeek,
        icon: LucideIcons.calendarDays,
      ),
      (
        value: ReportChoice.previousWeek,
        label: s.lastWeek,
        icon: LucideIcons.calendarArrowUp,
      ),
      (
        value: ReportChoice.month,
        label: s.thisMonth,
        icon: LucideIcons.calendarRange,
      ),
      (
        value: ReportChoice.previousMonth,
        label: s.lastMonth,
        icon: LucideIcons.calendarMinus,
      ),
      (
        value: ReportChoice.choose,
        label: s.reportChooseMonth,
        icon: LucideIcons.calendarSearch,
      ),
    ],
  );
}

Future<DateTime?> selectReportMonth(BuildContext context, DateTime today) {
  var year = today.year;
  return AppSheet.show<DateTime>(
    context,
    title: context.strings.reportChooseMonth,
    child: StatefulBuilder(
      builder: (context, update) {
        final s = context.strings;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    key: const ValueKey('report-previous-year'),
                    tooltip: s.reportPreviousYear,
                    onPressed: year > 1 ? () => update(() => year--) : null,
                    icon: const Icon(LucideIcons.chevronLeft),
                  ),
                  Expanded(
                    child: Text(
                      s.reportChooseYear(year),
                      style: AppTextStyles.title3,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  IconButton(
                    tooltip: s.reportNextYear,
                    onPressed: year < today.year
                        ? () => update(() => year++)
                        : null,
                    icon: const Icon(LucideIcons.chevronRight),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, bounds) {
                  final count =
                      bounds.maxWidth <
                          MediaQuery.textScalerOf(context).scale(16) * 12
                      ? 2
                      : 3;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var month = 1; month <= 12; month++)
                        SizedBox(
                          width: (bounds.maxWidth - 8 * (count - 1)) / count,
                          child: AppButton(
                            key: ValueKey('report-month-$year-$month'),
                            label: DateFormat.MMM(s.localeName)
                                .format(DateTime.utc(year, month)),
                            type: AppButtonType.secondary,
                            maxLabelLines: null,
                            enabled: year < today.year || month <= today.month,
                            onPressed: () => Navigator.pop(
                              context,
                              DateTime.utc(year, month),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    ),
  );
}
