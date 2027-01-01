import 'package:drift/drift.dart';

import '../data/jobs/local_job_store.dart';
import '../data/local/app_preferences_store.dart';
import '../data/local/workspace_command_store.dart';
import '../domain/jobs/local_job.dart';
import '../domain/notifications/notification_service.dart';
import '../domain/notifications/reminder_plans.dart';
import '../domain/reports/monthly_review_target.dart';
import '../domain/workspace/workspace_commands.dart';
import 'notification_coordinator.dart';
import 'reminder_wording.dart';
import 'routes.dart';

enum NotificationOpenResult {
  openedTodo,
  openedMorning,
  openedMonthlyReview,
  missingTarget,
  ignoredInvalid,
  ignoredDuplicate,
  ignoredStale,
}

/// Validates cold-start and runtime notification taps against durable job
/// leases and current workspace records so each notification is consumed once.
class NotificationOpenHandler {
  NotificationOpenHandler(
    this.jobs, {
    required this.onNavigate,
    DateTime Function()? clock,
    bool Function()? isDisposed,
    this.inspectAccess,
  }) : clock = clock ?? DateTime.now,
       isDisposed = isDisposed ?? _neverDisposed;

  final LocalJobStore jobs;
  final void Function(String location) onNavigate;
  final DateTime Function() clock;
  final bool Function() isDisposed;
  final Future<NotificationAccess> Function()? inspectAccess;
  final _consumed = <String>{};

  static bool _neverDisposed() => false;

  /// Verifies that a route-level `(jobId, epoch, period)` tuple still belongs
  /// to a registered, uncancelled monthly review job.
  static Future<bool> verifyMonthlyReviewJob(
    LocalJobStore jobs, {
    required String jobId,
    required int epoch,
    required MonthlyReviewPeriod period,
    String? timezone,
    DateTime? now,
    NotificationAccess? access,
  }) async {
    if (access != null && (!access.supported || !access.enabled)) return false;
    final job = await jobs.read(jobId);
    if (job == null ||
        job.type != NotificationCoordinator.type ||
        job.payload['kind'] != 'monthly_review' ||
        job.payload['target_month'] != period.ym ||
        (timezone != null && job.payload['timezone'] != timezone)) {
      return false;
    }
    final attempt =
        await (jobs.db.select(
              jobs.db.notificationAttempts,
            )..where((r) => r.jobId.equals(jobId) & r.leaseEpoch.equals(epoch)))
            .getSingleOrNull();
    if (attempt == null || attempt.cancelled) return false;
    final prefs = await SqliteAppPreferencesStore(jobs.db).loadOrCreate();
    if (!prefs.notifyReport ||
        job.status != JobStatus.succeeded ||
        job.epoch != epoch ||
        job.outcome?['status'] != 'registered') {
      return false;
    }
    final checkZone = timezone ?? job.payload['timezone'] as String?;
    if (now != null && checkZone != null && period.isFutureAt(now, checkZone)) {
      return false;
    }
    return true;
  }

  Future<NotificationOpenResult> handle(String? raw) async {
    if (isDisposed()) return NotificationOpenResult.ignoredInvalid;
    final target = parseNotificationPayload(raw);
    if (target == null) return NotificationOpenResult.ignoredInvalid;

    final jobId = target.jobId;
    final epoch = target.epoch;
    final key = '$jobId#$epoch';
    if (_consumed.contains(key)) return NotificationOpenResult.ignoredDuplicate;

    // Claim a tap only after validation. An invalid or stale callback must
    // never prevent a later legitimate one with the same job and epoch.
    NotificationOpenResult claimAndNavigate(
      NotificationOpenResult result,
      String location,
    ) {
      if (isDisposed()) return NotificationOpenResult.ignoredStale;
      if (!_consumed.add(key)) return NotificationOpenResult.ignoredDuplicate;
      onNavigate(location);
      return result;
    }

    try {
      final job = await jobs.read(jobId);
      if (isDisposed()) return NotificationOpenResult.ignoredStale;
      if (job == null || job.type != NotificationCoordinator.type) {
        return NotificationOpenResult.ignoredInvalid;
      }

      switch (target) {
        case MonthlyReviewNotificationTarget(:final period, :final timezone):
          if (job.payload['kind'] != 'monthly_review' ||
              job.payload['target_month'] != period.ym ||
              job.payload['timezone'] != timezone) {
            return NotificationOpenResult.ignoredInvalid;
          }
          final attempt =
              await (jobs.db.select(jobs.db.notificationAttempts)..where(
                    (r) => r.jobId.equals(jobId) & r.leaseEpoch.equals(epoch),
                  ))
                  .getSingleOrNull();
          if (isDisposed()) return NotificationOpenResult.ignoredStale;
          if (attempt == null) return NotificationOpenResult.ignoredInvalid;
          if (inspectAccess != null) {
            final access = await inspectAccess!();
            if (isDisposed()) return NotificationOpenResult.ignoredStale;
            if (!access.supported || !access.enabled) {
              return NotificationOpenResult.ignoredStale;
            }
          }
          final preferences = await SqliteAppPreferencesStore(jobs.db)
              .loadOrCreate();
          if (isDisposed()) return NotificationOpenResult.ignoredStale;
          if (!preferences.notifyReport ||
              attempt.cancelled ||
              job.status != JobStatus.succeeded ||
              job.epoch != epoch ||
              job.outcome?['status'] != 'registered') {
            return NotificationOpenResult.ignoredStale;
          }
          if (timezone != null && period.isFutureAt(clock(), timezone)) {
            return NotificationOpenResult.ignoredInvalid;
          }
          return claimAndNavigate(
            NotificationOpenResult.openedMonthlyReview,
            AppRoutes.monthlyReview(
              targetMonth: period.ym,
              jobId: jobId,
              epoch: epoch,
              timezone: timezone,
              noticeToken: newWorkspaceId('open'),
            ),
          );

        case MorningNotificationTarget():
          if (job.payload['kind'] != 'morning' ||
              job.payload['todo_id'] != null) {
            return NotificationOpenResult.ignoredInvalid;
          }
          final attempt =
              await (jobs.db.select(jobs.db.notificationAttempts)..where(
                    (r) => r.jobId.equals(jobId) & r.leaseEpoch.equals(epoch),
                  ))
                  .getSingleOrNull();
          if (isDisposed()) return NotificationOpenResult.ignoredStale;
          if (attempt == null) return NotificationOpenResult.ignoredInvalid;
          final preferences = await SqliteAppPreferencesStore(jobs.db)
              .loadOrCreate();
          if (isDisposed()) return NotificationOpenResult.ignoredStale;
          final current =
              preferences.notifyMorning &&
              !attempt.cancelled &&
              job.status == JobStatus.succeeded &&
              job.epoch == epoch &&
              job.outcome?['status'] == 'registered';
          if (!current) return NotificationOpenResult.ignoredStale;
          return claimAndNavigate(
            NotificationOpenResult.openedMorning,
            Uri(
              path: AppRoutes.todos,
              queryParameters: {
                'notificationKind': 'morning',
                'notice': newWorkspaceId('open'),
              },
            ).toString(),
          );

        case TodoNotificationTarget(:final todoId):
          final storedKind = job.payload['kind'] ?? 'due';
          if (storedKind != 'due' || job.payload['todo_id'] != todoId) {
            return NotificationOpenResult.ignoredInvalid;
          }
          final attempt =
              await (jobs.db.select(jobs.db.notificationAttempts)..where(
                    (r) => r.jobId.equals(jobId) & r.leaseEpoch.equals(epoch),
                  ))
                  .getSingleOrNull();
          if (isDisposed()) return NotificationOpenResult.ignoredStale;
          if (attempt == null) return NotificationOpenResult.ignoredInvalid;
          final preferences = await SqliteAppPreferencesStore(jobs.db)
              .loadOrCreate();
          if (isDisposed()) return NotificationOpenResult.ignoredStale;
          final snapshot = await SqliteWorkspaceCommandStore(jobs.db).load();
          if (isDisposed()) return NotificationOpenResult.ignoredStale;
          final todo = snapshot.find(WorkspaceEntityKind.todo, todoId);
          final destination = Uri(
            path: AppRoutes.todos,
            queryParameters: {
              'notificationTodo': todoId,
              'notice': newWorkspaceId('open'),
            },
          ).toString();
          if (todo == null || todo.isDeleted) {
            return claimAndNavigate(
              NotificationOpenResult.missingTarget,
              destination,
            );
          }
          if (attempt.cancelled ||
              job.status != JobStatus.succeeded ||
              job.epoch != epoch ||
              job.outcome?['status'] != 'registered') {
            return NotificationOpenResult.ignoredStale;
          }
          final plans = reminderPlans(
            snapshot,
            preferences,
            clock(),
            reminderWording(preferences.language),
          );
          final matchesPlan = plans.any(
            (plan) =>
                plan.key == job.uniqueKey &&
                plan.at.toUtc().toIso8601String() == job.payload['at'] &&
                plan.payload['todo_id'] == todoId,
          );
          if (!matchesPlan) return NotificationOpenResult.ignoredStale;
          return claimAndNavigate(
            NotificationOpenResult.openedTodo,
            destination,
          );
      }
    } on Object {
      return NotificationOpenResult.ignoredStale;
    }
  }
}
