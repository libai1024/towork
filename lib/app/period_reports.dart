import '../data/local/app_database.dart';
import '../data/local/period_report_opener.dart';
import '../data/local/report_store.dart';
import '../domain/recurrence/recurrence_schedule.dart';
import '../domain/reports/report_documents.dart';

class ReportTimezoneUnavailable implements Exception {
  const ReportTimezoneUnavailable();
}

class PeriodReports {
  PeriodReports(this.db, this.clock, this.deviceZone)
    : _archives = SqlitePeriodReports(db);

  final AppDatabase db;
  final DateTime Function() clock;
  final Future<String> Function() deviceZone;
  final SqlitePeriodReports _archives;

  SqliteReportStore get store => _archives.store;

  Future<String> _zone() async {
    try {
      final name = await deviceZone();
      RecurrenceTimeZones.location(name);
      return name;
    } on Object {
      throw const ReportTimezoneUnavailable();
    }
  }

  Future<DateTime> today() async =>
      RecurrenceTimeZones.civil(clock(), await _zone());

  Future<ReportDocument> open(
    ReportPeriodKind kind, {
    String? timezone,
    DateTime? date,
    bool previous = false,
    Set<String>? categoryIds,
  }) async => _archives.open(
    kind,
    timezone: timezone ?? await _zone(),
    now: clock(),
    date: date,
    previous: previous,
    categoryIds: categoryIds,
  );

  Future<ReportDocument> reopen(String id) =>
      _archives.reopen(id, now: clock());

  Future<ReportDocument> revise(ReportDocument expected, String operationId) =>
      _archives.revise(expected, operationId, now: clock());
}
