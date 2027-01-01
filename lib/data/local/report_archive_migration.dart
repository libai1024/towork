import 'dart:convert';

import '../../domain/recurrence/recurrence_schedule.dart';
import '../../domain/reports/report_documents.dart';
import 'app_database.dart';

String reportPeriodKey(ReportPeriodKind kind, int start, String zone) {
  final local = RecurrenceTimeZones.civil(
    DateTime.fromMicrosecondsSinceEpoch(start, isUtc: true),
    zone,
  );
  final date = local.toIso8601String().substring(
    0,
    kind == ReportPeriodKind.monthly ? 7 : 10,
  );
  return '${kind.name}:$date';
}

/// Rebuild only the index. Duplicate legacy IDs stay addressable.
Future<void> rebuildReportPeriods(AppDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT * FROM local_reports ORDER BY updated_at DESC, id DESC',
      )
      .get();
  await db.customStatement('DELETE FROM report_periods');
  for (final row in rows) {
    final id = row.read<String>('id');
    final snapshot =
        jsonDecode(row.read<String>('snapshot')) as Map<String, dynamic>;
    final hash = reportSnapshotId(snapshot);
    final metrics = snapshot['metrics'] as Map;
    if (row.read<String>('metrics_hash').isEmpty) {
      await db.customStatement(
        'UPDATE local_reports SET metrics_hash=?, metrics_version=?, '
        'summary_hash=CASE WHEN summary IS NOT NULL THEN ? END, '
        'summary_revision=CASE WHEN summary IS NOT NULL THEN revision END WHERE id=?',
        [hash, metrics['metrics_version'] ?? 1, hash, id],
      );
    }
    final kind = ReportPeriodKind.values.byName(row.read<String>('kind'));
    if (kind == ReportPeriodKind.custom) continue;
    final key = reportPeriodKey(
      kind,
      row.read<int>('start_at'),
      row.read<String>('timezone'),
    );
    await db.customStatement(
      'INSERT OR IGNORE INTO report_periods (period_key, report_id) VALUES(?, ?)',
      [key, id],
    );
  }
}
