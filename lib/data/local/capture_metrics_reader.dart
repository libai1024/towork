import 'package:drift/drift.dart' show Variable;

import '../../domain/capture/capture_models.dart';
import 'app_database.dart';

class StagedCaptureDraft {
  const StagedCaptureDraft({
    required this.captureId,
    required this.operationId,
    required this.source,
    required this.rawText,
    required this.createdAt,
  });

  final String captureId;
  final String operationId;
  final CaptureSource source;
  final String rawText;
  final DateTime createdAt;
}

/// Sanitized telemetry and staged-draft maintenance for `capture_log` and
/// `capture_metric_events`. Metrics queries never project `raw_text`.
class CaptureMetricsReader {
  const CaptureMetricsReader(this.db, {required this.nowMicros});

  final AppDatabase db;
  final int Function() nowMicros;

  Future<void> recordNonCommitOutcome({
    required String captureId,
    required CaptureSource source,
    required CaptureFailureReason reason,
  }) async {
    final outcome = switch (reason) {
      CaptureFailureReason.cancelled => 'cancelled',
      CaptureFailureReason.interrupted => 'interrupted',
      _ => 'asr_failed',
    };
    await db.customStatement(
      'INSERT OR IGNORE INTO capture_metric_events ('
      'event_key, capture_id, entry_source, outcome, failure_code, recorded_at'
      ') VALUES (?, ?, ?, ?, ?, ?)',
      [
        '$captureId:$outcome',
        captureId,
        source.wire,
        outcome,
        outcome == 'asr_failed' ? reason.wire : null,
        nowMicros(),
      ],
    );
  }

  Future<int> purgeStagedBefore(DateTime cutoff) async {
    final cutoffUs = cutoff.toUtc().microsecondsSinceEpoch;
    final row = await db
        .customSelect(
          'SELECT COUNT(*) AS total FROM capture_log '
          'WHERE commit_state = ? AND created_at < ?',
          variables: [
            Variable(CaptureCommitState.staged.wire),
            Variable(cutoffUs),
          ],
        )
        .getSingle();
    final count = row.read<int>('total');
    if (count > 0) {
      await db.customStatement(
        'DELETE FROM capture_log WHERE commit_state = ? AND created_at < ?',
        [CaptureCommitState.staged.wire, cutoffUs],
      );
    }
    return count;
  }

  Future<List<StagedCaptureDraft>> loadStagedDrafts() async {
    final rows = await db
        .customSelect(
          "SELECT capture_id, operation_id, entry_source, raw_text, created_at "
          "FROM capture_log WHERE commit_state = 'staged' AND raw_text IS NOT NULL "
          'ORDER BY created_at DESC',
        )
        .get();
    return [
      for (final r in rows)
        StagedCaptureDraft(
          captureId: r.read<String>('capture_id'),
          operationId: r.read<String>('operation_id'),
          source: CaptureSource.fromWire(r.read<String>('entry_source')),
          rawText: r.read<String>('raw_text'),
          createdAt: DateTime.fromMicrosecondsSinceEpoch(
            r.read<int>('created_at'),
            isUtc: true,
          ),
        ),
    ];
  }

  Future<CaptureMetricsSummary> loadMetrics() async {
    final logs = await db
        .customSelect(
          'SELECT entry_source, commit_state, first_attempt_failed, '
          'latency_ms, committed_at, undone_at FROM capture_log',
        )
        .get();
    final events = await db
        .customSelect(
          'SELECT entry_source, outcome, failure_code FROM capture_metric_events',
        )
        .get();

    CaptureSourceMetrics aggregate(CaptureSource? filter) {
      var valid = 0;
      var firstPass = 0;
      var committed = 0;
      var undone = 0;
      final latencies = <int>[];
      var cancelled = 0;
      var interrupted = 0;
      final failures = <CaptureFailureReason, int>{};

      for (final row in logs) {
        final src = CaptureSource.fromWire(row.read<String>('entry_source'));
        if (filter != null && src != filter) continue;
        valid++;
        final committedAt = row.readNullable<int>('committed_at');
        final firstFailed = row.read<int>('first_attempt_failed') != 0;
        if (committedAt != null) {
          committed++;
          if (!firstFailed) firstPass++;
          if (row.readNullable<int>('undone_at') != null) undone++;
          final ms = row.readNullable<int>('latency_ms');
          if (ms != null && ms >= 0) latencies.add(ms);
        }
      }

      for (final ev in events) {
        final src = CaptureSource.fromWire(ev.read<String>('entry_source'));
        if (filter != null && src != filter) continue;
        final outcome = ev.read<String>('outcome');
        if (outcome == 'cancelled') {
          cancelled++;
        } else if (outcome == 'interrupted') {
          interrupted++;
        } else if (ev.readNullable<String>('failure_code') case final code?) {
          final reason = CaptureFailureReason.fromWire(code);
          failures[reason] = (failures[reason] ?? 0) + 1;
        }
      }

      return CaptureSourceMetrics(
        source: filter,
        validCaptures: valid,
        firstPassSucceeded: firstPass,
        committedOperations: committed,
        undoneOperations: undone,
        latenciesMs: latencies,
        cancelledCount: cancelled,
        interruptedCount: interrupted,
        failureCounts: failures,
      );
    }

    return CaptureMetricsSummary(
      overall: aggregate(null),
      bySource: {
        for (final source in CaptureSource.values) source: aggregate(source),
      },
    );
  }
}
