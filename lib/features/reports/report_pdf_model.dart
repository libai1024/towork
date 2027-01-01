import '../../domain/reports/report_documents.dart';
import '../../l10n/strings.dart';
import 'report_production.dart';

/// Thrown internally when an in-flight export becomes inactive (route closed or
/// target report revision changed) so partial files are never published.
class ReportExportCancelled implements Exception {
  const ReportExportCancelled();
}

/// Frozen structured projection of a single [ReportDocument] revision, shared
/// across Markdown, Poster PNG and paginated PDF so all three outputs carry
/// identical figures, revision/status labels and verbatim user/summary text.
class StructuredReportView {
  const StructuredReportView({
    required this.report,
    required this.kindLabel,
    required this.periodLabel,
    required this.rangeLabel,
    required this.isoPeriodRange,
    required this.posterPeriodLabel,
    required this.timezone,
    required this.revision,
    required this.isDraft,
    required this.revisionLabel,
    required this.periodStateText,
    required this.summaryStatusText,
    required this.metricsVersion,
    required this.nickname,
    required this.created,
    required this.completed,
    required this.cancelledInWindow,
    required this.openAtEnd,
    required this.overdueAtEnd,
    required this.carried,
    required this.rateValue,
    required this.rateTitle,
    required this.rateRoundedLabel,
    required this.rateDecimalLabel,
    required this.rateFraction,
    required this.rateNumerator,
    required this.rateDenominator,
    required this.rateBasis,
    required this.carryTitle,
    required this.changePoints,
    required this.rateComparison,
    required this.previousCompleted,
    required this.countComparison,
    required this.dataRowsTotal,
    required this.dataRowsCreated,
    required this.routines,
    required this.showRoutinesSection,
    required this.weeks,
    required this.categories,
    required this.carryItems,
    required this.summary,
    required this.summaryStale,
    required this.summaryFailed,
    required this.metricsHash,
    required this.snapshotId,
  });

  factory StructuredReportView.from(ReportDocument report) {
    final m = report.metrics;
    final (:start, :lastDay) = productionPeriodDays(report);
    String two(int n) => n.toString().padLeft(2, '0');
    final isoPeriod =
        '${start.year}-${two(start.month)}-${two(start.day)} ~ '
        '${lastDay.year}-${two(lastDay.month)}-${two(lastDay.day)}';
    final posterPeriod = report.kind == ReportPeriodKind.weekly
        ? '${strings.weeklyReportPeriodlabel(two(start.month), two(start.day))}'
              '${two(lastDay.month)}/${two(lastDay.day)}'
        : productionPeriodLabel(report);
    final rate = m.completion.value;
    final rawSummary = report.summary;
    final hasNonBlankSummary =
        rawSummary != null && rawSummary.trim().isNotEmpty;
    return StructuredReportView(
      report: report,
      kindLabel: productionKindLabel(report),
      periodLabel: productionPeriodLabel(report),
      rangeLabel: productionRangeLabel(report),
      isoPeriodRange: isoPeriod,
      posterPeriodLabel: posterPeriod,
      timezone: report.timezone,
      revision: report.revision,
      isDraft: report.isDraft,
      revisionLabel: strings.reportRevisionNumber(report.revision),
      periodStateText: report.isDraft
          ? strings.reportDraftState
          : strings.reportFinalized,
      summaryStatusText: productionStatusChip(report),
      metricsVersion: m.metricsVersion,
      nickname: m.nickname,
      created: m.created,
      completed: m.completed,
      cancelledInWindow: m.cancelledInWindow,
      openAtEnd: m.openAtEnd,
      overdueAtEnd: m.overdueAtEnd,
      carried: m.carried,
      rateValue: rate,
      rateTitle: productionRateTitle(m),
      rateRoundedLabel: productionCompletionLabel(report),
      rateDecimalLabel: rate == null
          ? null
          : m.metricsVersion == 1
          ? '${rate.toStringAsFixed(1)}%'
          : productionCompletionLabel(report),
      rateFraction: productionCompletionFraction(report),
      rateNumerator: m.completion.numerator,
      rateDenominator: m.completion.denominator,
      rateBasis: productionRateBasis(m),
      carryTitle: productionCarryTitle(m),
      changePoints: m.changePoints,
      rateComparison: productionRateComparison(m),
      previousCompleted: m.previousCompleted,
      countComparison: productionCountComparison(m),
      dataRowsTotal: m.dataRowsTotal,
      dataRowsCreated: m.dataRowsCreated,
      routines: m.routines,
      showRoutinesSection:
          m.routines.isNotEmpty ||
          (report.kind == ReportPeriodKind.monthly && m.weeks.isNotEmpty),
      weeks: m.weeks,
      categories: [
        for (final category in m.byCategory)
          if (category.id.isEmpty)
            ReportCategoryMetric(
              id: category.id,
              name: reportCategoryName(category),
              colorValue: category.colorValue,
              created: category.created,
              completed: category.completed,
            )
          else
            category,
      ],
      carryItems: m.carryItems,
      summary: hasNonBlankSummary ? rawSummary : null,
      summaryStale: report.summaryStale,
      summaryFailed: report.status == ReportDocumentStatus.failed,
      metricsHash: report.metricsHash,
      snapshotId: report.snapshotId,
    );
  }

  final ReportDocument report;
  final String kindLabel;
  final String periodLabel;
  final String rangeLabel;
  final String isoPeriodRange;
  final String posterPeriodLabel;
  final String timezone;
  final int revision;
  final bool isDraft;
  final String revisionLabel;
  final String periodStateText;
  final String summaryStatusText;
  final int metricsVersion;
  final String nickname;
  final int created;
  final int completed;
  final int cancelledInWindow;
  final int openAtEnd;
  final int overdueAtEnd;
  final int carried;
  final double? rateValue;
  final String rateTitle;
  final String rateRoundedLabel;
  final String? rateDecimalLabel;
  final String rateFraction;
  final int rateNumerator;
  final int rateDenominator;
  final String rateBasis;
  final String carryTitle;
  final int? changePoints;
  final String rateComparison;
  final int? previousCompleted;
  final String countComparison;
  final int dataRowsTotal;
  final int dataRowsCreated;
  final List<ReportRoutine> routines;
  final bool showRoutinesSection;
  final List<ReportWeek> weeks;
  final List<ReportCategoryMetric> categories;
  final List<ReportCarry> carryItems;
  final String? summary;
  final bool summaryStale;
  final bool summaryFailed;
  final String metricsHash;
  final String snapshotId;

  bool get hasSummary => summary != null;
}
