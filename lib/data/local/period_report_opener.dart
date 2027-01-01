import 'package:timezone/timezone.dart' as tz;

import '../../domain/recurrence/recurrence_schedule.dart';
import '../../domain/reports/report_documents.dart';
import '../../domain/workspace/workspace_commands.dart';
import 'app_database.dart';
import 'report_archive_migration.dart';
import 'report_snapshot_builder.dart';
import 'report_store.dart';
import 'workspace_command_store.dart';
import 'workspace_database_lock.dart';

/// Civil period boundaries in an explicit IANA timezone.
class ReportPeriodCalendar {
  ReportPeriodCalendar(this.kind, this.zone, DateTime day) {
    final location = RecurrenceTimeZones.location(zone);
    if (kind == ReportPeriodKind.custom) {
      throw const FormatException('Unsupported report period');
    }
    tz.TZDateTime boundary(int i) => kind == ReportPeriodKind.monthly
        ? tz.TZDateTime(location, day.year, day.month + i)
        : tz.TZDateTime(
            location,
            day.year,
            day.month,
            day.day - day.weekday + 1 + 7 * i,
          );
    start = boundary(0).microsecondsSinceEpoch;
    end = boundary(1).microsecondsSinceEpoch;
    previous = boundary(-1).microsecondsSinceEpoch;
  }

  final ReportPeriodKind kind;
  final String zone;
  late final int start, end, previous;
  String get key => reportPeriodKey(kind, start, zone);
}

/// Canonical SQLite period report archive operations shared by UI views,
/// notification/card deep links, and Agent report tools.
class SqlitePeriodReports {
  SqlitePeriodReports(this.db) : store = SqliteReportStore(db);

  final AppDatabase db;
  final SqliteReportStore store;

  Future<ReportDocument> open(
    ReportPeriodKind kind, {
    required String timezone,
    required DateTime now,
    DateTime? date,
    bool previous = false,
    Set<String>? categoryIds,
  }) async {
    RecurrenceTimeZones.location(timezone);
    final local = RecurrenceTimeZones.civil(now, timezone);
    final calendar = ReportPeriodCalendar(kind, timezone, date ?? local);
    final selected = previous
        ? ReportPeriodCalendar(
            kind,
            timezone,
            RecurrenceTimeZones.civil(
              DateTime.fromMicrosecondsSinceEpoch(
                calendar.previous,
                isUtc: true,
              ),
              timezone,
            ),
          )
        : calendar;
    if (selected.start > now.microsecondsSinceEpoch) {
      throw const WorkspaceFailure(WorkspaceFailureCode.validation);
    }
    for (var attempt = 0; ; attempt++) {
      final current = await store.current(selected.key);
      if (current != null && !current.isDraft) return current;
      try {
        return await _publish(selected, current, now, categoryIds: categoryIds);
      } on WorkspaceFailure catch (error) {
        if (error.code != WorkspaceFailureCode.versionConflict ||
            attempt >= 2) {
          rethrow;
        }
      }
    }
  }

  ReportPeriodCalendar _original(ReportDocument d) => ReportPeriodCalendar(
    d.kind,
    d.timezone,
    RecurrenceTimeZones.civil(
      DateTime.fromMicrosecondsSinceEpoch(d.startAt, isUtc: true),
      d.timezone,
    ),
  );

  Future<ReportDocument> reopen(String id, {required DateTime now}) async {
    final saved = await store.read(id);
    if (saved == null) {
      throw const WorkspaceFailure(WorkspaceFailureCode.notFound);
    }
    if (!saved.isDraft) return saved;
    return open(
      saved.kind,
      timezone: saved.timezone,
      now: now,
      date: RecurrenceTimeZones.civil(
        DateTime.fromMicrosecondsSinceEpoch(saved.startAt, isUtc: true),
        saved.timezone,
      ),
    );
  }

  Future<ReportDocument> revise(
    ReportDocument expected,
    String operationId, {
    required DateTime now,
  }) async {
    if (!expected.isCurrent || expected.isDraft || operationId.trim().isEmpty) {
      throw const WorkspaceFailure(WorkspaceFailureCode.validation);
    }
    final replay = await store.replay(operationId, expected);
    if (replay != null) return replay;
    return _publish(
      _original(expected),
      expected,
      now,
      operationId: operationId,
    );
  }

  Future<ReportDocument> _publish(
    ReportPeriodCalendar requested,
    ReportDocument? saved,
    DateTime now, {
    Set<String>? categoryIds,
    String? operationId,
  }) async {
    final calendar = saved != null ? _original(saved) : requested;
    final start = saved?.startAt ?? calendar.start;
    final end = saved?.endAt ?? calendar.end;
    final scope = saved != null
        ? saved.categoryScope
        : (categoryIds?.toList()?..sort());
    await db.loadOrCreateProfile();
    final metrics = await db.transactionWithBusyRetry(() async {
      final profile = await db.select(db.localProfiles).getSingle();
      final snapshot = await SqliteWorkspaceCommandStore(db).load();
      final rows = snapshot.dataRows
          .where((r) => r.createdAt.microsecondsSinceEpoch < end)
          .toList();
      return ReportSnapshotBuilder.build(
        snapshot: snapshot,
        nickname: profile.nickname,
        startAt: start,
        endAt: end,
        previousStartAt: calendar.previous,
        timezone: calendar.zone,
        categoryIds: scope ?? snapshot.categories.map((c) => c.id),
        dataRowsTotal: rows.length,
        dataRowsCreated: rows
            .where((r) => r.createdAt.microsecondsSinceEpoch >= start)
            .length,
      );
    });
    final revision = (saved?.revision ?? 1) + (operationId == null ? 0 : 1);
    final next = ReportDocument(
      id: saved?.id ?? 'report_${calendar.kind.name}_$start',
      kind: calendar.kind,
      startAt: start,
      endAt: end,
      timezone: calendar.zone,
      categoryScope: scope,
      metrics: metrics,
      snapshotId: '',
      isDraft: operationId == null && now.microsecondsSinceEpoch < end,
      revision: revision,
      createdAt: saved?.createdAt ?? 0,
      updatedAt: 0,
      status: saved?.status ?? ReportDocumentStatus.snapshotReady,
      summary: saved?.summary,
      summaryHash: saved?.summaryHash,
      summaryRevision: saved?.summaryRevision,
      templateId: saved?.templateId,
    );
    return store.publish(next, expected: saved, operationId: operationId);
  }
}
