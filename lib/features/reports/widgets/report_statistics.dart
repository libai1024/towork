import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../domain/reports/report_documents.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import '../report_production.dart';
import 'report_layout.dart';
import 'report_stat_card.dart';

Widget reportPlainCard(AppColors c, {required Widget child}) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(AppSpacing.md),
  decoration: BoxDecoration(color: c.bgPrimary, borderRadius: AppRadii.brPanel),
  child: child,
);

Widget monthlyReportHeader(
  BuildContext context,
  AppColors c,
  ReportDocument report,
) {
  final m = report.metrics;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ReportMetricsLayout(
        cards: true,
        children: [
          ReportStatCard(
            value: '${m.completed}',
            label: context.strings.complete,
          ),
          ReportStatCard(
            value: productionCompletionLabel(report),
            label: productionRateHeading(report),
          ),
          ReportStatCard(
            value: '${m.overdueAtEnd}',
            label: productionCarryTitle(m),
            emphasized: m.overdueAtEnd > 0,
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.xs),
      Text(
        productionRateBasis(m),
        style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
      ),
    ],
  );
}

Widget reportCompletionCard(AppColors c, ReportDocument report) {
  final completion = report.metrics.completion;
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.only(top: 10, bottom: 14),
    decoration: BoxDecoration(
      border: Border.symmetric(
        horizontal: BorderSide(color: c.separator, width: .7),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ReportPair(
          align: WrapAlignment.start,
          label: Text(
            productionCompletionLabel(report),
            style: AppTextStyles.display.copyWith(
              fontSize: 36,
              height: 1.2,
              color: completion.value == null
                  ? c.labelSecondary
                  : c.labelPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          value: Text(
            productionRateHeading(report),
            style: AppTextStyles.body.copyWith(
              color: c.labelPrimary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          productionRateBasis(report.metrics),
          style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
        ),
      ],
    ),
  );
}

Widget reportCategoryList(
  BuildContext context,
  AppColors c,
  ReportDocument report,
) {
  final byCategory = report.metrics.byCategory;
  if (byCategory.isEmpty) {
    return reportPlainCard(
      c,
      child: Text(
        context.strings.noCategoryRecordsThisPeriod,
        style: AppTextStyles.callout.copyWith(
          color: c.labelSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
  return reportPlainCard(
    c,
    child: Column(
      children: [
        for (var i = 0; i < byCategory.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.sm),
          ReportPair(
            leading: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: Color(byCategory[i].colorValue),
                shape: BoxShape.circle,
              ),
            ),
            label: Text(
              reportCategoryName(byCategory[i]),
              style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
            ),
            value: Text(
              context.strings.createdCompleted(
                byCategory[i].created,
                byCategory[i].completed,
              ),
              style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
            ),
          ),
        ],
      ],
    ),
  );
}

Widget reportComparisonList(
  BuildContext context,
  AppColors c,
  ReportDocument report,
) {
  final m = report.metrics;
  final previousCompleted = m.previousCompleted;
  final change = m.changePoints;
  return reportPlainCard(
    c,
    child: Column(
      children: [
        _compareRow(
          c,
          icon: _trendIcon(
            previousCompleted == null ? 0 : m.completed - previousCompleted,
          ),
          label: context.strings.complete,
          text: productionCountComparison(m),
        ),
        const SizedBox(height: AppSpacing.sm),
        _compareRow(
          c,
          icon: change == null ? LucideIcons.minus : _trendIcon(change),
          label: productionRateTitle(m),
          text: productionRateComparison(m),
        ),
      ],
    ),
  );
}

IconData _trendIcon(num delta) => delta > 0
    ? LucideIcons.trendingUp
    : delta < 0
    ? LucideIcons.trendingDown
    : LucideIcons.minus;

Widget _compareRow(
  AppColors c, {
  required IconData icon,
  required String label,
  required String text,
}) {
  return ReportPair(
    leading: Icon(icon, size: 12, color: c.labelSecondary),
    label: Text(
      label,
      style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
    ),
    value: Text(
      text,
      style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
    ),
  );
}

Widget reportDataRowsCard(
  BuildContext context,
  AppColors c,
  ReportDocument report,
) {
  final m = report.metrics;
  return reportPlainCard(
    c,
    child: ReportPair(
      label: Text(
        context.strings.totalRows(m.dataRowsTotal),
        style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
      ),
      value: Text(
        context.strings.rowsAddedThisPeriod(m.dataRowsCreated),
        style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
      ),
    ),
  );
}
