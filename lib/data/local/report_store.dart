import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../domain/reports/report_documents.dart';
import '../../domain/workspace/workspace_commands.dart';
import 'app_database.dart';
import 'report_archive_migration.dart';
import 'workspace_database_lock.dart';

class SqliteReportStore implements ReportDocumentStore {
  SqliteReportStore(this._db, {this.beforePublish});
  final AppDatabase _db;
  final void Function()? beforePublish;

  static Never _conflict() =>
      throw const WorkspaceFailure(WorkspaceFailureCode.versionConflict);

  /// Reserve the SQLite writer before establishing a read snapshot. Otherwise
  /// two engines can both try upgrading a WAL read transaction to a writer.
  Future<T> _write<T>(Future<T> Function() body) =>
      _db.transactionWithBusyRetry(() async {
        await _db.customStatement(
          'UPDATE report_periods SET report_id=report_id WHERE 0',
        );
        return body();
      });

  static const _archive =
      "SELECT r.*, (r.kind='custom' OR p.report_id IS NOT NULL) AS is_current "
      'FROM local_reports r LEFT JOIN report_periods p ON p.report_id=r.id';

  ReportDocument _decode(QueryRow row) => ReportDocument.fromJson(row.data);
  @override
  Future<ReportDocument?> read(String id) async {
    final row = await _db
        .customSelect('$_archive WHERE r.id=?', variables: [Variable(id)])
        .getSingleOrNull();
    return row == null ? null : _decode(row);
  }

  Future<ReportDocument?> current(String key) async {
    final row = await _db
        .customSelect(
          'SELECT r.* FROM local_reports r JOIN report_periods p ON r.id=p.report_id WHERE p.period_key=?',
          variables: [Variable(key)],
        )
        .getSingleOrNull();
    return row == null ? null : _decode(row);
  }

  @override
  Future<List<ReportDocument>> list({bool newestFirst = true}) async {
    final rows = await _db
        .customSelect(
          'SELECT * FROM local_reports ORDER BY start_at ${newestFirst ? "DESC" : "ASC"}, id DESC',
        )
        .get();
    return rows.map(_decode).toList();
  }

  Stream<List<ReportDocument>> watch() => _db
      .customSelect(
        '$_archive ORDER BY r.start_at DESC,r.id DESC',
        readsFrom: {_db.localReports, _db.reportPeriods},
      )
      .watch()
      .map((rows) => rows.map(_decode).toList());

  Future<List<ReportDocument>> revisions(String id) async {
    final rows = await _db
        .customSelect(
          'SELECT document FROM report_revisions WHERE report_id=? ORDER BY revision DESC',
          variables: [Variable(id)],
        )
        .get();
    return [
      for (final row in rows)
        ReportDocument.fromJson(
          jsonDecode(row.read<String>('document')) as Map<String, dynamic>,
        ),
    ];
  }

  Future<ReportDocument?> revision(String id, int revision) async {
    final doc = await read(id);
    if (doc?.revision == revision) return doc;
    final row = await _db
        .customSelect(
          'SELECT document FROM report_revisions WHERE report_id=? AND revision=?',
          variables: [Variable(id), Variable(revision)],
        )
        .getSingleOrNull();
    return row == null
        ? null
        : ReportDocument.fromJson(
            jsonDecode(row.read<String>('document')) as Map<String, dynamic>,
          );
  }

  String _key(ReportDocument d) =>
      reportPeriodKey(d.kind, d.startAt, d.timezone);
  int _nextTime(int prior) =>
      math.max(prior + 1, DateTime.now().microsecondsSinceEpoch);

  @override
  Future<ReportDocument> create(ReportDocument document) => _write(() async {
    if (await read(document.id) != null) _conflict();
    return _insert(document);
  });

  Future<ReportDocument> _insert(ReportDocument document) async {
    final now = _nextTime(0);
    final values = _values(document, now);
    await _db.into(_db.localReports).insert(values);
    if (document.kind != ReportPeriodKind.custom) {
      await _db
          .into(_db.reportPeriods)
          .insert(
            ReportPeriodsCompanion.insert(
              periodKey: _key(document),
              reportId: document.id,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
    return (await read(document.id))!;
  }

  LocalReportsCompanion _values(ReportDocument d, int now) {
    final snapshot = d.snapshotJson();
    final hash = reportSnapshotId(snapshot);
    return LocalReportsCompanion.insert(
      id: d.id,
      kind: d.kind.name,
      startAt: d.startAt,
      endAt: d.endAt,
      timezone: d.timezone,
      snapshot: jsonEncode(snapshot),
      status: d.status.name,
      summary: Value(d.summary),
      templateId: Value(d.templateId),
      createdAt: d.createdAt == 0 ? now : d.createdAt,
      updatedAt: now,
      periodState: Value(d.isDraft ? 'draft' : 'finalized'),
      revision: Value(d.revision),
      metricsHash: Value(hash),
      metricsVersion: Value(d.metrics.metricsVersion),
      summaryHash: Value(d.summaryHash ?? (d.summary == null ? null : hash)),
      summaryRevision: Value(
        d.summaryRevision ?? (d.summary == null ? null : d.revision),
      ),
    );
  }

  /// Idempotency belongs to the archived source revision, so a retry can
  /// return its exact result even after later revisions were published.
  Future<ReportDocument?> replay(
    String operationId,
    ReportDocument expected,
  ) async {
    final row = await (_db.select(
      _db.reportRevisions,
    )..where((r) => r.operationId.equals(operationId))).getSingleOrNull();
    if (row == null) return null;
    if (row.reportId != expected.id || row.revision != expected.revision) {
      throw const WorkspaceFailure(WorkspaceFailureCode.idempotencyMismatch);
    }
    return revision(row.reportId, row.revision + 1);
  }

  Future<ReportDocument> publish(
    ReportDocument next, {
    ReportDocument? expected,
    String? operationId,
  }) => _write(() async {
    if (operationId != null) {
      if (expected == null || expected.isDraft || operationId.isEmpty) {
        _conflict();
      }
      final prior = await replay(operationId, expected);
      if (prior != null) return prior;
    }
    final saved = await current(_key(next));
    if (expected == null) return saved ?? await _insert(next);
    if (saved == null ||
        !saved.matches(expected) ||
        saved.updatedAt != expected.updatedAt ||
        saved.id != next.id ||
        saved.startAt != next.startAt ||
        saved.endAt != next.endAt ||
        saved.timezone != next.timezone) {
      _conflict();
    }
    if (operationId != null) {
      if (next.revision != saved.revision + 1 || next.isDraft) _conflict();
      await _db
          .into(_db.reportRevisions)
          .insert(
            ReportRevisionsCompanion.insert(
              reportId: saved.id,
              revision: saved.revision,
              document: jsonEncode(saved.toJson()),
              operationId: operationId,
            ),
          );
    } else {
      if (!saved.isDraft || next.revision != saved.revision) _conflict();
      if (next.isDraft && saved.matches(next)) return saved;
    }
    beforePublish?.call();
    final n =
        await (_db.update(_db.localReports)..where(
              (r) =>
                  r.id.equals(saved.id) &
                  r.revision.equals(saved.revision) &
                  r.updatedAt.equals(saved.updatedAt),
            ))
            .write(_values(next, _nextTime(saved.updatedAt)));
    if (n != 1) _conflict();
    return (await read(saved.id))!;
  });

  Future<ReportDocument> _summary(
    String id,
    ReportDocument? expected,
    String? summary,
    String? template,
  ) => _write(() async {
    final doc = await read(id);
    if (doc == null) {
      throw const WorkspaceFailure(WorkspaceFailureCode.notFound);
    }
    if (expected != null &&
        (!doc.matches(expected) || doc.updatedAt != expected.updatedAt)) {
      _conflict();
    }
    await (_db.update(_db.localReports)..where((r) => r.id.equals(id))).write(
      LocalReportsCompanion(
        summary: summary == null ? const Value.absent() : Value(summary),
        summaryHash: summary == null
            ? const Value.absent()
            : Value(doc.metricsHash),
        summaryRevision: summary == null
            ? const Value.absent()
            : Value(doc.revision),
        templateId: Value(template ?? doc.templateId),
        status: Value(
          (summary == null
                  ? ReportDocumentStatus.failed
                  : ReportDocumentStatus.summaryReady)
              .name,
        ),
        updatedAt: Value(_nextTime(doc.updatedAt)),
      ),
    );
    return (await read(id))!;
  });

  @override
  Future<ReportDocument> saveSummary(
    String id, {
    required String summary,
    String? templateId,
    ReportDocument? expected,
  }) => _summary(id, expected, summary, templateId);
  @override
  Future<ReportDocument> markFailed(String id, {ReportDocument? expected}) =>
      _summary(id, expected, null, null);
}
