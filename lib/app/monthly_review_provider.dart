import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../agent/agent_prompt.dart';
import '../data/jobs/local_job_store.dart';
import '../domain/models/todo.dart';
import '../domain/recurrence/recurrence_schedule.dart';
import '../domain/recurrence/routine_policy.dart';
import '../domain/reports/monthly_review_target.dart';
import '../domain/reports/report_documents.dart';
import '../domain/reports/todo_period.dart';
import '../domain/workspace/workspace_commands.dart';
import 'app_preferences_provider.dart';
import 'local_database_provider.dart';
import 'local_workspace_session.dart';
import 'notification_open_handler.dart';
import 'notification_provider.dart';
import 'report_generation.dart';
import 'routines_provider.dart' show workspaceEventsTickProvider;
import 'workspace_clock.dart';

class MonthlyReviewBannerState {
  const MonthlyReviewBannerState({
    required this.target,
    required this.currentYear,
    required this.currentMonth,
    required this.lastMonthCompleted,
    required this.thisMonthRoutines,
    this.timezone,
  });

  final MonthlyReviewPeriod target;
  final int currentYear;
  final int currentMonth;
  final int lastMonthCompleted;
  final int thisMonthRoutines;
  final String? timezone;
}

final _resolvedReviewTimeZoneProvider = FutureProvider.autoDispose<String?>((
  ref,
) async {
  final reader = ref.watch(workspaceTimeZoneProvider);
  try {
    final name = (await reader()).trim();
    if (name.isEmpty) return null;
    RecurrenceTimeZones.location(name);
    return name;
  } on Object {
    return null;
  }
});

DateTime? _parseStoredUtc(Object? raw) =>
    raw is String ? DateTime.tryParse(raw)?.toUtc() : null;

int _computeLastMonthCompleted(
  WorkspaceSnapshot snapshot,
  MonthlyReviewPeriod target,
  String? timezone,
) {
  final int startAt;
  final int endAt;
  if (timezone != null) {
    final bounds = target.boundsInZone(timezone);
    startAt = bounds.startAt;
    endAt = bounds.endAt;
  } else {
    startAt = DateTime(target.year, target.month, 1).microsecondsSinceEpoch;
    endAt = DateTime(target.year, target.month + 1, 1).microsecondsSinceEpoch;
  }
  final period = TodoPeriod(startAt: startAt, endAt: endAt);
  for (final todo in snapshot.todos) {
    if (isExcludedOrPausedTodoEntity(snapshot, todo)) continue;
    final data = todo.data;
    final statusName = data['status'] as String? ?? 'pending';
    final status = TodoStatus.values.any((s) => s.name == statusName)
        ? TodoStatus.values.byName(statusName)
        : TodoStatus.pending;
    period.add(
      TodoEvents(
        createdAt: todo.createdAt,
        status: status,
        dueAt: _parseStoredUtc(data['due_at']),
        completedAt: _parseStoredUtc(data['completed_at']),
        cancelledAt: _parseStoredUtc(data['cancelled_at']),
        recurring: data['series_id'] != null,
      ),
    );
  }
  return period.completed;
}

/// Validates route-level `(jobId, epoch, period)` parameters from app layer
/// so feature pages never import data-layer job stores directly.
Future<bool> verifyMonthlyReviewRoute(
  WidgetRef ref,
  MonthlyReviewRouteRequest request,
) async {
  if (request.jobId == null || request.epoch == null) return true;
  final database = ref.read(localDatabaseProvider.future);
  final clock = ref.read(workspaceNowProvider);
  // Check permission at navigation time, even during a cold launch where
  // the coordinator has not completed its first reconciliation.
  final access = await ref.read(notificationServiceProvider).inspect();
  final db = await database;
  return NotificationOpenHandler.verifyMonthlyReviewJob(
    LocalJobStore(db, clock: clock),
    jobId: request.jobId!,
    epoch: request.epoch!,
    period: request.period,
    timezone: request.timezone,
    now: clock(),
    access: access,
  );
}

/// Projects the early-month (days 1-7) review banner state without writing
/// any report archive or triggering any model request.
final monthlyReviewBannerStateProvider =
    Provider.autoDispose<MonthlyReviewBannerState?>((ref) {
      final session = ref.watch(localWorkspaceSessionProvider);
      if (session == null) return null;

      final now = ref.watch(workspaceClockProvider).now;
      final asyncZone = ref.watch(_resolvedReviewTimeZoneProvider).valueOrNull;
      final zone =
          asyncZone ??
          AgentPrompt.ianaZone(now.timeZoneName, now.timeZoneOffset);

      final civilNow = zone != null
          ? RecurrenceTimeZones.civil(now.toUtc(), zone)
          : now.toLocal();
      if (!MonthlyReviewPeriod.isReviewCardWindow(civilNow)) return null;

      final target = MonthlyReviewPeriod.previousMonthOf(
        civilNow.year,
        civilNow.month,
      );
      final dismissed = ref.watch(
        appPreferencesSnapshotProvider.select((p) => p.dismissedMonthlyReview),
      );
      if (dismissed == target.ym) return null;

      // Active projections include all series and 90 days of closed todos.
      // A previous-month review on days 1–7 fits entirely inside that window.
      ref.watch(workspaceEventsTickProvider);
      final snapshot = session.snapshot;

      ReportDocument? archived;
      final reports = ref.watch(productionReportListProvider).valueOrNull;
      if (reports != null) {
        for (final doc in reports) {
          if (doc.isDraft ||
              !doc.isCurrent ||
              doc.kind != ReportPeriodKind.monthly) {
            continue;
          }
          final startCivil = RecurrenceTimeZones.civil(
            DateTime.fromMicrosecondsSinceEpoch(doc.startAt, isUtc: true),
            doc.timezone,
          );
          if (startCivil.year == target.year &&
              startCivil.month == target.month) {
            archived = doc;
            break;
          }
        }
      }

      final completed =
          archived?.metrics.completed ??
          _computeLastMonthCompleted(snapshot, target, zone);
      final routines = countMonthlyRoutinesForMonth(
        snapshot,
        year: civilNow.year,
        month: civilNow.month,
        timezone: zone,
      ).dueInMonthCount;

      return MonthlyReviewBannerState(
        target: target,
        currentYear: civilNow.year,
        currentMonth: civilNow.month,
        lastMonthCompleted: completed,
        thisMonthRoutines: routines,
        timezone: zone,
      );
    });
