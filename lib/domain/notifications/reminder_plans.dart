import 'package:timezone/timezone.dart' as tz;

import '../recurrence/recurrence_schedule.dart';
import '../recurrence/routine_policy.dart';
import '../reports/monthly_review_target.dart';
import '../settings/app_preferences.dart';
import '../workspace/workspace_commands.dart';
import 'daily_digest.dart';

typedef MonthlyReviewBodyFormatter = String Function(int year, int month);

class ReminderWording {
  const ReminderWording(
    this.language,
    this.task,
    this.digest,
    this.format, {
    this.monthlyReviewTitle = '',
    this.monthlyReviewBody,
  });
  final String language, task, digest, monthlyReviewTitle;
  final DigestFormatter format;
  final MonthlyReviewBodyFormatter? monthlyReviewBody;
}

class ReminderPlan {
  ReminderPlan({
    required this.key,
    required this.at,
    required Map<String, Object?> payload,
  }) : payload = freezeWorkspaceJson(payload);
  final String key;
  final DateTime at;
  final Map<String, Object?> payload;
}

/// All configured rules are candidates, including past ones for reconciliation.
/// Only future candidates are newly scheduled; missed alerts are never blasted.
List<ReminderPlan> reminderPlans(
  WorkspaceSnapshot snapshot,
  AppPreferences prefs,
  DateTime now,
  ReminderWording wording, {
  String? timezone,
}) {
  final plans = <ReminderPlan>[];
  if (prefs.notifyDue) {
    for (final todo in snapshot.todos.where(
      (e) =>
          {'pending', 'inProgress'}.contains(e.data['status']) &&
          !isExcludedOrPausedTodoEntity(snapshot, e),
    )) {
      final times = <String, DateTime>{};
      final due = todo.data['due_at'] == null
          ? null
          : DateTime.parse(todo.data['due_at']! as String);
      for (final rule
          in (todo.data['remind_rules']! as List)
              .cast<Map<String, Object?>>()) {
        DateTime? at;
        if (rule['absolute_at'] is String) {
          at = DateTime.parse(rule['absolute_at'] as String);
        } else if (due != null && rule['offset_minutes'] is int) {
          // Multiplication inside Duration can wrap a large imported integer.
          // Check the DateTime range before narrowing back to a native int.
          final micros =
              BigInt.from(due.microsecondsSinceEpoch) -
              BigInt.from(rule['offset_minutes'] as int) *
                  BigInt.from(Duration.microsecondsPerMinute);
          if (micros.abs() > BigInt.parse('8640000000000000000')) continue;
          at = DateTime.fromMicrosecondsSinceEpoch(micros.toInt(), isUtc: true);
        }
        if (at != null) times['rule:${rule['id']}'] = at;
      }
      if (times.isEmpty && todo.data['remind_at'] is String) {
        times['legacy'] = DateTime.parse(todo.data['remind_at']! as String);
      }
      final seen = <int>{};
      for (final entry in times.entries) {
        if (!seen.add(entry.value.millisecondsSinceEpoch)) continue;
        final key = 'todo:${todo.id}:${entry.key}';
        plans.add(
          ReminderPlan(
            key: key,
            at: entry.value.toUtc(),
            payload: {
              'schema': 1,
              'key': key,
              'todo_id': todo.id,
              'todo_version': todo.version,
              'rule_id': entry.key,
              'at': entry.value.toUtc().toIso8601String(),
              'title': wording.task,
              'language': wording.language,
              'body': todo.data['title'],
              'kind': 'due',
            },
          ),
        );
      }
    }
  }
  if (prefs.notifyMorning) {
    final local = now.toLocal();
    for (var i = 0; i < 7; i++) {
      final at = DateTime(
        local.year,
        local.month,
        local.day + i,
        prefs.morningHour,
        prefs.morningMinute,
      );
      final key = 'morning:${at.year}-${at.month}-${at.day}';
      plans.add(
        ReminderPlan(
          key: key,
          at: at.toUtc(),
          payload: {
            'schema': 1,
            'key': key,
            'at': at.toUtc().toIso8601String(),
            'kind': 'morning',
            'title': wording.digest,
            'language': wording.language,
            'body': dailyDigest(snapshot, at, wording.format),
          },
        ),
      );
    }
  }
  if (prefs.notifyReport) {
    tz.Location? location;
    String? resolvedZone;
    if (timezone != null && timezone.isNotEmpty) {
      try {
        location = RecurrenceTimeZones.location(timezone);
        resolvedZone = timezone;
      } on FormatException {
        location = null;
      }
    }
    final utcNow = now.toUtc();
    final local = location == null
        ? now.toLocal()
        : tz.TZDateTime.from(utcNow, location);
    DateTime firstOfMonthMorning(int year, int month) => location == null
        ? DateTime(year, month, 1, 9).toUtc()
        : tz.TZDateTime(location, year, month, 1, 9).toUtc();

    void addMonthlyPlan(int schedYear, int schedMonth) {
      final at = firstOfMonthMorning(schedYear, schedMonth);
      final target = MonthlyReviewPeriod.previousMonthOf(schedYear, schedMonth);
      final key = 'monthly_review:${target.ym}';
      final title = wording.monthlyReviewTitle.isNotEmpty
          ? wording.monthlyReviewTitle
          : wording.digest;
      final body =
          wording.monthlyReviewBody?.call(target.year, target.month) ??
          target.ym;
      plans.add(
        ReminderPlan(
          key: key,
          at: at,
          payload: {
            'schema': 1,
            'key': key,
            'at': at.toIso8601String(),
            'kind': 'monthly_review',
            'target_month': target.ym,
            'timezone': ?resolvedZone,
            'title': title,
            'language': wording.language,
            'body': body,
          },
        ),
      );
    }

    // Retain past delivered monthly review cycles for reconciliation and
    // cross-month delayed taps without consuming any future OS queue slot.
    for (var offset = -12; offset <= 0; offset++) {
      final month = DateTime.utc(local.year, local.month + offset, 1);
      if (!firstOfMonthMorning(month.year, month.month).isAfter(utcNow)) {
        addMonthlyPlan(month.year, month.month);
      }
    }
    // Pre-schedule only the single next upcoming 1st-of-month reminder; it
    // enters the shared 30-day / 60-item window without generating any report.
    final thisMonthAt = firstOfMonthMorning(local.year, local.month);
    if (thisMonthAt.isAfter(utcNow)) {
      addMonthlyPlan(local.year, local.month);
    } else {
      final nextMonth = DateTime.utc(local.year, local.month + 1, 1);
      addMonthlyPlan(nextMonth.year, nextMonth.month);
    }
  }
  plans.sort(
    (a, b) => a.at == b.at ? a.key.compareTo(b.key) : a.at.compareTo(b.at),
  );
  return plans;
}
