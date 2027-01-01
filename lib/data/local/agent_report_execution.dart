import 'dart:convert';

import '../../agent/report_agent_tools.dart';
import '../../domain/ai/agent_run.dart';
import '../../domain/ai/model_gateway.dart';
import '../../domain/chat/record_target.dart';
import '../../domain/recurrence/recurrence_schedule.dart';
import '../../domain/reports/monthly_review_target.dart';
import '../../domain/reports/report_documents.dart';
import 'app_database.dart';
import 'period_report_opener.dart';
import 'report_store.dart';

Future<String?> resolveExecutorTimeZone(
  Future<String> Function()? reader,
) async {
  if (reader == null) return null;
  try {
    final name = (await reader()).trim();
    if (name.isEmpty) return null;
    RecurrenceTimeZones.location(name);
    return name;
  } on Object {
    return null;
  }
}

/// Precomputes read-only finalized report lookups or prepares a write-gated
/// `report_intent` call during `SqliteAgentToolExecutor._propose`.
Future<void> precomputeReportCalls({
  required AppDatabase db,
  required AgentRun persisted,
  required Object? rawCalls,
  required DateTime clockSample,
  required Map<String, Object?> precomputed,
  Future<String> Function()? deviceTimezone,
}) async {
  if (rawCalls is! List) return;
  final hasReportCall = rawCalls.any(
    (raw) =>
        raw is Map &&
        raw['function'] is Map &&
        raw['function']['name'] == ReportAgentTools.name,
  );
  if (!hasReportCall) return;
  if (selectedRecord(persisted.history) != null) {
    throw const AgentFailure(AgentFailureCode.invalid);
  }
  final zone = await resolveExecutorTimeZone(deviceTimezone);
  final now = clockSample.toUtc();
  final store = SqliteReportStore(db);
  for (final raw in rawCalls) {
    if (raw is! Map ||
        raw['id'] is! String ||
        raw['function'] is! Map ||
        raw['function']['name'] != ReportAgentTools.name ||
        raw['function']['arguments'] is! String) {
      continue;
    }
    final decoded = jsonDecode(raw['function']['arguments']! as String);
    if (decoded is! Map<String, Object?>) {
      throw const AgentFailure(AgentFailureCode.invalid);
    }
    final callId = raw['id']! as String;
    final resolved = ReportAgentTools.resolve(
      decoded,
      now: now,
      deviceZone: zone,
      zoneNameHint: clockSample.timeZoneName,
      localOffset: clockSample.timeZoneOffset,
    );
    if (resolved.error != null) {
      precomputed[callId] = {'operation': 'query', 'result': resolved.error};
      continue;
    }
    final existing = await store.current(resolved.period!.periodKey);
    if (existing != null && !existing.isDraft) {
      precomputed[callId] = {
        'operation': 'query',
        'result': ReportAgentTools.successResult(existing),
      };
    } else {
      precomputed[callId] = ReportAgentTools.writeIntent(
        callId: callId,
        period: resolved.period!,
        timezone: resolved.timezone!,
        isDraftRefresh: existing != null,
      );
    }
  }
}

/// Executes an approved `report_intent` call through the shared SQLite report
/// archive use case without requesting any AI prose summary.
Future<JsonObject> executeReportIntent({
  required AppDatabase db,
  required JsonObject intent,
  required DateTime now,
  required bool rejected,
  Future<void> Function()? beforeReportOpen,
}) async {
  if (rejected) {
    return const {'status': 'not_executed', 'reason': 'user_rejected'};
  }
  await beforeReportOpen?.call();
  final period = MonthlyReviewPeriod.tryParse(intent['target_month']);
  final timezone = intent['timezone'];
  if (period == null || timezone is! String) {
    throw const AgentFailure(AgentFailureCode.invalid);
  }
  final doc = await SqlitePeriodReports(db).open(
    ReportPeriodKind.monthly,
    timezone: timezone,
    now: now.toUtc(),
    date: period.firstDay,
  );
  return ReportAgentTools.successResult(doc);
}
