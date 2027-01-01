import '../reports/monthly_review_target.dart';
import '../workspace/workspace_commands.dart';
import '../workspace/workspace_validation.dart';
import 'tool_ui_result.dart';

/// Durable UI payload returned by `report_monthly` so both main chat and
/// Quick Assist render an interactive entry pointing to the canonical archive.
class ChatReportEntry {
  const ChatReportEntry({
    required this.reportId,
    required this.targetMonth,
    required this.year,
    required this.month,
    required this.isDraft,
    required this.revision,
    required this.completed,
    required this.created,
    required this.carried,
    required this.dueNumerator,
    required this.dueDenominator,
    this.summaryReady = false,
  });

  static const int currentVersion = 1;

  final String reportId;
  final String targetMonth;
  final int year;
  final int month;
  final bool isDraft;
  final int revision;
  final int completed;
  final int created;
  final int carried;
  final int dueNumerator;
  final int dueDenominator;
  final bool summaryReady;

  Map<String, Object?> toJson() => freezeWorkspaceJson({
    'version': currentVersion,
    'kind': 'monthly_report',
    'report_id': reportId,
    'target_month': targetMonth,
    'year': year,
    'month': month,
    'is_draft': isDraft,
    'revision': revision,
    'completed': completed,
    'created': created,
    'carried': carried,
    'due_numerator': dueNumerator,
    'due_denominator': dueDenominator,
    'summary_ready': summaryReady,
  });

  static ChatReportEntry? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    if (raw['version'] != currentVersion || raw['kind'] != 'monthly_report') {
      return null;
    }
    final reportId = raw['report_id'];
    final period = MonthlyReviewPeriod.tryParse(raw['target_month']);
    final isDraft = raw['is_draft'];
    final revision = raw['revision'];
    final completed = raw['completed'];
    final created = raw['created'];
    final carried = raw['carried'];
    final dueNumerator = raw['due_numerator'];
    final dueDenominator = raw['due_denominator'];
    final summaryReady = raw['summary_ready'] ?? false;
    if (reportId is! String ||
        period == null ||
        isDraft is! bool ||
        revision is! int ||
        revision < 1 ||
        completed is! int ||
        completed < 0 ||
        created is! int ||
        created < 0 ||
        carried is! int ||
        carried < 0 ||
        dueNumerator is! int ||
        dueNumerator < 0 ||
        dueDenominator is! int ||
        dueDenominator < 0 ||
        summaryReady is! bool) {
      return null;
    }
    try {
      validateWorkspaceId(reportId);
    } on WorkspaceFailure {
      return null;
    }
    return ChatReportEntry(
      reportId: reportId,
      targetMonth: period.ym,
      year: period.year,
      month: period.month,
      isDraft: isDraft,
      revision: revision,
      completed: completed,
      created: created,
      carried: carried,
      dueNumerator: dueNumerator,
      dueDenominator: dueDenominator,
      summaryReady: summaryReady,
    );
  }
}

List<ChatReportEntry> reportEntriesFromHistory(
  List<Map<String, Object?>> history,
  int historyStart,
) {
  final paired = toolUiResults(history, historyStart, const {'report_monthly'});
  final entries = <ChatReportEntry>[];
  final seen = <String>{};
  for (final item in paired.values) {
    final parsed = ChatReportEntry.tryFromJson(item.ui);
    if (parsed != null && seen.add(parsed.reportId)) {
      entries.add(parsed);
    }
  }
  return List.unmodifiable(entries);
}
