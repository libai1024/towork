import 'dart:convert';

import 'package:timezone/timezone.dart' as tz;

import '../recurrence/recurrence_schedule.dart';

/// Recoverable report archive execution error surfaced as a retryable failure
/// without discarding committed workspace records.
class ReportArchiveFailure implements Exception {
  const ReportArchiveFailure([this.code = 'report_unavailable']);
  final String code;

  @override
  String toString() => 'ReportArchiveFailure($code)';
}

/// Canonical year-month target (`YYYY-MM`) shared by early-month cards,
/// pre-scheduled monthly reminders, deep links, and Agent report tools.
class MonthlyReviewPeriod {
  const MonthlyReviewPeriod(this.year, this.month)
    : assert(year >= 1970 && year <= 9999),
      assert(month >= 1 && month <= 12);

  final int year;
  final int month;

  static final RegExp _pattern = RegExp(r'^(\d{4})-(0[1-9]|1[0-2])$');

  String get ym =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

  String get periodKey => 'monthly:$ym';

  DateTime get firstDay => DateTime.utc(year, month, 1);

  static MonthlyReviewPeriod? tryParse(Object? raw) {
    if (raw is! String) return null;
    final match = _pattern.firstMatch(raw);
    if (match == null) return null;
    final parsedYear = int.tryParse(match.group(1)!);
    final parsedMonth = int.tryParse(match.group(2)!);
    if (parsedYear == null ||
        parsedMonth == null ||
        parsedYear < 1970 ||
        parsedYear > 9999 ||
        parsedMonth < 1 ||
        parsedMonth > 12) {
      return null;
    }
    return MonthlyReviewPeriod(parsedYear, parsedMonth);
  }

  static MonthlyReviewPeriod previousMonthOf(int year, int month) => month == 1
      ? MonthlyReviewPeriod(year - 1, 12)
      : MonthlyReviewPeriod(year, month - 1);

  /// Early-month review card window: local calendar days 1 through 7 inclusive.
  static bool isReviewCardWindow(DateTime civilDate) =>
      civilDate.day >= 1 && civilDate.day <= 7;

  ({int startAt, int endAt, int previousStartAt}) boundsInZone(
    String timezone,
  ) {
    final location = RecurrenceTimeZones.location(timezone);
    final start = tz.TZDateTime(location, year, month).microsecondsSinceEpoch;
    final end = tz.TZDateTime(location, year, month + 1).microsecondsSinceEpoch;
    final previous = tz.TZDateTime(
      location,
      year,
      month - 1,
    ).microsecondsSinceEpoch;
    return (startAt: start, endAt: end, previousStartAt: previous);
  }

  bool isFutureAt(DateTime now, String timezone) =>
      boundsInZone(timezone).startAt > now.toUtc().microsecondsSinceEpoch;

  @override
  bool operator ==(Object other) =>
      other is MonthlyReviewPeriod &&
      other.year == year &&
      other.month == month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => ym;
}

/// Validated notification tap target across legacy todo payloads, morning
/// digests, and pre-scheduled monthly review reminders (FC3 / FC5).
sealed class ParsedNotificationTarget {
  const ParsedNotificationTarget({required this.jobId, required this.epoch});

  final String jobId;
  final int epoch;
}

final class TodoNotificationTarget extends ParsedNotificationTarget {
  const TodoNotificationTarget({
    required super.jobId,
    required super.epoch,
    required this.todoId,
  });

  final String todoId;
}

final class MorningNotificationTarget extends ParsedNotificationTarget {
  const MorningNotificationTarget({required super.jobId, required super.epoch});
}

final class MonthlyReviewNotificationTarget extends ParsedNotificationTarget {
  const MonthlyReviewNotificationTarget({
    required super.jobId,
    required super.epoch,
    required this.period,
    this.timezone,
  });

  final MonthlyReviewPeriod period;
  final String? timezone;
}

bool _isValidTimeZone(String value) {
  if (value.isEmpty || value.length > 120) return false;
  try {
    RecurrenceTimeZones.location(value);
    return true;
  } on FormatException {
    return false;
  }
}

/// Strictly parses an OS notification callback payload. Returns `null` for
/// malformed JSON, unknown schema versions, negative/non-int epochs, invalid
/// target months, invalid timezones, or mismatched target fields.
ParsedNotificationTarget? parseNotificationPayload(String? raw) {
  if (raw == null || raw.isEmpty || raw.length > 8192) return null;
  final Map<Object?, Object?> payload;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    payload = decoded;
  } on FormatException {
    return null;
  }
  if (payload['towork'] != 1) return null;
  final jobId = payload['job_id'];
  final epoch = payload['epoch'];
  if (jobId is! String || jobId.isEmpty || jobId.length > 200) return null;
  if (epoch is! int || epoch < 0) return null;

  final rawKind = payload['kind'];
  final todoId = payload['todo_id'];
  // Backward compatibility: older due notifications may omit `kind` while
  // carrying a valid `todo_id`, whereas unknown explicit kinds fail closed.
  final kind = rawKind ?? (todoId is String ? 'due' : null);

  switch (kind) {
    case 'due':
      if (todoId is! String || todoId.isEmpty || todoId.length > 200) {
        return null;
      }
      if (payload['target_month'] != null) return null;
      return TodoNotificationTarget(jobId: jobId, epoch: epoch, todoId: todoId);
    case 'morning':
      if (todoId != null || payload['target_month'] != null) return null;
      return MorningNotificationTarget(jobId: jobId, epoch: epoch);
    case 'monthly_review':
      if (todoId != null) return null;
      final period = MonthlyReviewPeriod.tryParse(payload['target_month']);
      if (period == null) return null;
      final zone = payload['timezone'];
      if (zone != null && (zone is! String || !_isValidTimeZone(zone))) {
        return null;
      }
      return MonthlyReviewNotificationTarget(
        jobId: jobId,
        epoch: epoch,
        period: period,
        timezone: zone as String?,
      );
    default:
      return null;
  }
}

/// Validated route request for opening a monthly report by target period.
class MonthlyReviewRouteRequest {
  const MonthlyReviewRouteRequest({
    required this.period,
    this.jobId,
    this.epoch,
    this.timezone,
    this.noticeToken,
  });

  final MonthlyReviewPeriod period;
  final String? jobId;
  final int? epoch;
  final String? timezone;
  final String? noticeToken;

  String get dedupeKey =>
      noticeToken ?? '${period.ym}#${jobId ?? ''}#${epoch ?? ''}';

  Uri toUri(String reportsPath) => Uri(
    path: reportsPath,
    queryParameters: {
      'reviewMonth': period.ym,
      'jobId': ?jobId,
      if (epoch != null) 'epoch': '$epoch',
      'timezone': ?timezone,
      'notice': ?noticeToken,
    },
  );

  static MonthlyReviewRouteRequest? tryParseUri(Uri uri) {
    final qp = uri.queryParameters;
    if (!qp.containsKey('reviewMonth')) return null;
    final period = MonthlyReviewPeriod.tryParse(qp['reviewMonth']);
    if (period == null) return null;

    final hasJob = qp.containsKey('jobId');
    final hasEpoch = qp.containsKey('epoch');
    if (hasJob != hasEpoch) return null;
    String? jobId;
    int? epoch;
    if (hasJob) {
      final rawJob = qp['jobId'];
      final rawEpoch = qp['epoch'];
      final parsedEpoch = rawEpoch == null ? null : int.tryParse(rawEpoch);
      if (rawJob == null ||
          rawJob.isEmpty ||
          rawJob.length > 200 ||
          parsedEpoch == null ||
          parsedEpoch < 0) {
        return null;
      }
      jobId = rawJob;
      epoch = parsedEpoch;
    }

    final rawZone = qp['timezone'];
    if (rawZone != null && !_isValidTimeZone(rawZone)) return null;

    final rawNotice = qp['notice'];
    if (rawNotice != null && (rawNotice.isEmpty || rawNotice.length > 200)) {
      return null;
    }

    return MonthlyReviewRouteRequest(
      period: period,
      jobId: jobId,
      epoch: epoch,
      timezone: rawZone,
      noticeToken: rawNotice,
    );
  }
}
