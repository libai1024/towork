import 'package:towork/l10n/strings.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/report_generation.dart';
import '../../domain/recurrence/recurrence_schedule.dart';
import '../../domain/reports/report_documents.dart';

export '../../app/report_generation.dart' show productionReportListProvider;

/// 报告周期使用的时区。项目内暂无全局「用户时区」设置（重复规则的时区也是
/// 每条待办单独选择、默认 Asia/Shanghai），因此报告统一按 Asia/Shanghai
/// 计算周期边界，并在列表脚注与详情头注明；`DateTime.now().timeZoneName`
/// 在不同平台返回值不稳定，不作为依据。
const String kProductionReportTimezone = 'Asia/Shanghai';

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
String productionStatusChip(ReportDocument report) => switch (report.status) {
  ReportDocumentStatus.snapshotReady => strings.awaitingSummary,
  ReportDocumentStatus.summaryReady => strings.summarized,
  ReportDocumentStatus.failed => strings.failed,
};

/// 完成率整数百分比；分母为 0 时显示「—」。
String productionCompletionLabel(ReportDocument report) {
  final value = report.metrics.completion.value;
  return value == null ? '—' : '${value.round()}%';
}

/// 完成率的分子/分母，如「2/4」。
String productionCompletionFraction(ReportDocument report) =>
    '${report.metrics.completion.numerator}'
    '/${report.metrics.completion.denominator}';
