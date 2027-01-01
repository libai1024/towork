import '../domain/ai/agent_run.dart';
import '../domain/ai/model_gateway.dart';
import '../domain/chat/report_entry.dart';
import '../domain/recurrence/recurrence_schedule.dart';
import '../domain/reports/monthly_review_target.dart';
import '../domain/reports/report_documents.dart';
import 'agent_prompt.dart';
import 'agent_tool_registry.dart';

typedef ResolvedMonthlyReportTarget = ({
  MonthlyReviewPeriod? period,
  String? timezone,
  JsonObject? error,
});

/// Agent monthly report tool contract. Persistence happens only in the
/// executor's report archive use case so read-only tools stay side-effect free.
abstract final class ReportAgentTools {
  static const String name = 'report_monthly';

  static final JsonObject schema = agentToolSchema(
    name,
    'Open or create the canonical local monthly report archive for a target '
    'calendar month, returning verified local statistics, archive state and '
    'an in-app report entry link. Use when the user asks to review, summarize '
    'or open last month, this month or a specific YYYY-MM monthly report. '
    'Never triggers an AI prose summary or extra model request.',
    {
      'month': {
        'type': 'string',
        'description':
            'Target month in YYYY-MM format (e.g. 2026-12), or '
            '"previous_month" / "current_month" resolved from the device clock.',
      },
      'timezone': {
        'type': 'string',
        'description':
            'Optional IANA timezone (e.g. Asia/Shanghai). Defaults to the '
            'device IANA timezone.',
      },
    },
    required: const ['month'],
  );

  static void validateArgs(JsonObject args) {
    requireToolKeys(
      args,
      const {'month', 'timezone'},
      required: const {'month'},
    );
    final rawMonth = args['month'];
    if (rawMonth is! String ||
        (!const {'previous_month', 'current_month'}.contains(rawMonth) &&
            MonthlyReviewPeriod.tryParse(rawMonth) == null)) {
      throw const AgentFailure(AgentFailureCode.invalid);
    }
    final rawZone = args['timezone'];
    if (rawZone != null) {
      if (rawZone is! String || rawZone.trim().isEmpty) {
        throw const AgentFailure(AgentFailureCode.invalid);
      }
      try {
        RecurrenceTimeZones.location(rawZone);
      } on FormatException {
        throw const AgentFailure(AgentFailureCode.invalid);
      }
    }
  }

  static ResolvedMonthlyReportTarget resolve(
    JsonObject args, {
    required DateTime now,
    String? deviceZone,
    String zoneNameHint = '',
    required Duration localOffset,
  }) {
    validateArgs(args);
    final explicitZone = args['timezone'] as String?;
    final zone =
        explicitZone ??
        deviceZone ??
        AgentPrompt.ianaZone(zoneNameHint, localOffset);
    if (zone == null) {
      return (
        period: null,
        timezone: null,
        error: {
          'status': 'failed',
          'error': 'timezone_unavailable',
          'retryable': true,
          'hint':
              'Device IANA timezone is unavailable. Ask for the timezone or '
              'supply an explicit IANA timezone such as Asia/Shanghai.',
        },
      );
    }
    final civilNow = RecurrenceTimeZones.civil(now.toUtc(), zone);
    final rawMonth = args['month']! as String;
    final period = switch (rawMonth) {
      'previous_month' => MonthlyReviewPeriod.previousMonthOf(
        civilNow.year,
        civilNow.month,
      ),
      'current_month' => MonthlyReviewPeriod(civilNow.year, civilNow.month),
      _ => MonthlyReviewPeriod.tryParse(rawMonth)!,
    };
    if (period.isFutureAt(now, zone)) {
      return (
        period: period,
        timezone: zone,
        error: {
          'status': 'failed',
          'error': 'future_period',
          'target_month': period.ym,
          'retryable': false,
          'hint': 'Cannot open a monthly report for a future month.',
        },
      );
    }
    return (period: period, timezone: zone, error: null);
  }

  static JsonObject writeIntent({
    required String callId,
    required MonthlyReviewPeriod period,
    required String timezone,
    required bool isDraftRefresh,
  }) => {
    'tool_call_id': callId,
    'name': name,
    'operation': isDraftRefresh ? 'edit' : 'create',
    'after': {'title': '${period.ym} 月报'},
    'report_intent': {'target_month': period.ym, 'timezone': timezone},
  };

  static JsonObject successResult(ReportDocument doc) {
    final start = RecurrenceTimeZones.civil(
      DateTime.fromMicrosecondsSinceEpoch(doc.startAt, isUtc: true),
      doc.timezone,
    );
    final period = MonthlyReviewPeriod(start.year, start.month);
    final summaryReady =
        !doc.summaryStale &&
        doc.status == ReportDocumentStatus.summaryReady &&
        doc.summary?.trim().isNotEmpty == true;
    return {
      'status': 'completed',
      'report_id': doc.id,
      'period_key': period.periodKey,
      'target_month': period.ym,
      'timezone': doc.timezone,
      'period_state': doc.isDraft ? 'draft' : 'finalized',
      'revision': doc.revision,
      'summary_status': doc.summaryStale ? 'stale' : doc.status.name,
      'ai_summary_requested': false,
      'route': '/reports/${Uri.encodeComponent(doc.id)}',
      'metrics': {
        'created': doc.metrics.created,
        'completed': doc.metrics.completed,
        'cancelled': doc.metrics.cancelledInWindow,
        'open_at_end': doc.metrics.openAtEnd,
        'carried': doc.metrics.carried,
        'due_completion': {
          'numerator': doc.metrics.completion.numerator,
          'denominator': doc.metrics.completion.denominator,
          'percent': doc.metrics.completion.value,
        },
        if (doc.metrics.routines.isNotEmpty)
          'monthly_routines': [
            for (final routine in doc.metrics.routines) routine.toJson(),
          ],
      },
      'ui': ChatReportEntry(
        reportId: doc.id,
        targetMonth: period.ym,
        year: period.year,
        month: period.month,
        isDraft: doc.isDraft,
        revision: doc.revision,
        completed: doc.metrics.completed,
        created: doc.metrics.created,
        carried: doc.metrics.carried,
        dueNumerator: doc.metrics.completion.numerator,
        dueDenominator: doc.metrics.completion.denominator,
        summaryReady: summaryReady,
      ).toJson(),
    };
  }
}
