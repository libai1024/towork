import 'package:towork/l10n/strings.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/report_generation.dart';
import '../../domain/recurrence/recurrence_schedule.dart';
import '../../domain/reports/report_documents.dart';

export '../../app/report_generation.dart' show productionReportListProvider;

/// 详情与列表使用同一份归档，切换页面无需重新读取或手动刷新。
final productionReportProvider = Provider.autoDispose
    .family<AsyncValue<ReportDocument?>, String>((ref, id) {
      return ref.watch(productionReportListProvider).whenData((reports) {
        for (final report in reports) {
          if (report.id == id) return report;
        }
        return null;
      });
    });

// ---------------------------------------------------------------------------
// 周期与状态文案（全部按报告自身 timezone 的墙上时间换算）
// ---------------------------------------------------------------------------

String _two(int v) => v.toString().padLeft(2, '0');

DateTime _civilAt(ReportDocument report, int micros) =>
    RecurrenceTimeZones.civil(
      DateTime.fromMicrosecondsSinceEpoch(micros, isUtc: true),
      report.timezone,
    );

/// First and last included dates use the archive's calendar, even when the
/// viewer has travelled. The stored upper bound is exclusive.
({DateTime start, DateTime lastDay}) productionPeriodDays(
  ReportDocument report,
) => (
  start: _civilAt(report, report.startAt),
  lastDay: _civilAt(report, report.endAt - 1),
);

String productionKindLabel(ReportDocument report) => switch (report.kind) {
  ReportPeriodKind.weekly => strings.weeklyReport,
  ReportPeriodKind.monthly => strings.monthlyReport,
  ReportPeriodKind.custom => strings.customReport,
};

/// 周起始日的「当月第几周」：以包含当月 1 日的那个周一周期为第 1 周。
int _weekOfMonth(DateTime monday) {
  final firstOfMonth = DateTime.utc(monday.year, monday.month, 1);
  return ((monday.day + firstOfMonth.weekday - 2) ~/ 7) + 1;
}

/// 「09/21–09/27」；endAt 为排他边界，展示时回退 1 微秒取末日。
String productionRangeLabel(ReportDocument report) {
  final (:start, :lastDay) = productionPeriodDays(report);
  return '${_two(start.month)}/${_two(start.day)}'
      '–${_two(lastDay.month)}/${_two(lastDay.day)}';
}

/// 周期标签：「9月第4周（09/21–09/27）」或「2026年9月」。
String productionPeriodLabel(ReportDocument report) {
  final start = _civilAt(report, report.startAt);
  return switch (report.kind) {
    ReportPeriodKind.weekly => strings.monthWeek(
      start.month,
      _weekOfMonth(start),
      productionRangeLabel(report),
    ),
    ReportPeriodKind.monthly => strings.formattedValueProductionperiodlabel(
      start.year,
      start.month,
    ),
    ReportPeriodKind.custom => productionRangeLabel(report),
  };
}

/// AppBar 标题：「9月第4周周报」「2026年9月月报」。
String productionNavTitle(ReportDocument report) {
  final start = _civilAt(report, report.startAt);
  return switch (report.kind) {
    ReportPeriodKind.weekly => strings.weeklyReportMonthWeek(
      start.month,
      _weekOfMonth(start),
    ),
    ReportPeriodKind.monthly => strings.monthlyReportProductionnavtitle(
      start.year,
      start.month,
    ),
    ReportPeriodKind.custom => strings.customReport,
  };
}

/// 状态 chip 文案：待总结 / 已总结 / 失败。
String periodStateLabel(ReportDocument report) => report.isDraft
    ? strings.reportDraftState
    : '${strings.reportFinalized}  ${strings.reportRevisionNumber(report.revision)}';

String productionStatusChip(ReportDocument report) => report.summaryStale
    ? strings.reportSummaryStale
    : switch (report.status) {
        ReportDocumentStatus.snapshotReady => strings.awaitingSummary,
        ReportDocumentStatus.summaryReady => strings.summarized,
        ReportDocumentStatus.failed => strings.failed,
      };

/// 三种输出和详情共用同一精度。没有到期事项时显示「—」。
String productionCompletionLabel(ReportDocument report) {
  final value = report.metrics.completion.value;
  return value == null
      ? '—'
      : '${value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')}%';
}

/// 完成率的分子/分母，如「2/4」。
String productionCompletionFraction(ReportDocument report) =>
    '${report.metrics.completion.numerator}'
    '/${report.metrics.completion.denominator}';

String productionRateTitle(ReportMetrics metrics) => metrics.metricsVersion == 1
    ? strings.completionRateBuildpie
    : strings.reportDueRate;

String reportCategoryName(ReportCategoryMetric category) =>
    category.id.isEmpty ? strings.uncategorized : category.name;

String productionCarryTitle(ReportMetrics metrics) =>
    metrics.metricsVersion == 1 ? strings.overdueBuild : strings.reportCarried;

String productionRateBasis(ReportMetrics metrics) {
  if (metrics.metricsVersion == 1) {
    return '${strings.reportLegacyBasis} ${metrics.completion.label}';
  }
  final count = metrics.unknownCancellations;
  return [
    strings.trendCompletionBasis,
    if (count > 0) strings.reportMissingHistory(count),
  ].join(' ');
}

String productionRateHeading(ReportDocument report) =>
    report.metrics.completion.value == null
    ? productionRateTitle(report.metrics)
    : '${productionRateTitle(report.metrics)} ${productionCompletionFraction(report)}';

String _signed(int delta) => delta > 0 ? '+$delta' : '$delta';

String productionRateComparison(ReportMetrics metrics) {
  if (!metrics.sameBasis) return strings.reportDifferentBasis;
  final points = metrics.changePoints;
  if (points == null) {
    return metrics.completion.value == null
        ? strings.reportNoRate
        : strings.noPreviousCompletionRate;
  }
  return strings.reportRateChange(
    _signed(points),
    metrics.previousCompletion!.value!.round(),
  );
}

String productionCountComparison(ReportMetrics metrics) {
  final previous = metrics.previousCompleted;
  if (previous == null) return strings.noPreviousRecords;
  return strings.reportCountChange(
    _signed(metrics.completed - previous),
    previous,
  );
}
