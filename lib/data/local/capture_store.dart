import 'dart:convert';

import '../../domain/capture/capture_command_planner.dart';
import '../../domain/capture/capture_models.dart';
import '../../domain/models/todo.dart';
import '../../domain/workspace/workspace_commands.dart';
import 'app_database.dart';
import 'capture_metrics_reader.dart';
import 'capture_schema.dart';
import 'capture_trace_reader.dart';
import 'workspace_command_store.dart';

export 'capture_metrics_reader.dart' show StagedCaptureDraft;

class CommittedCaptureRecord {
  CommittedCaptureRecord({
    required this.captureId,
    required this.operationId,
    required this.receipt,
    required this.trace,
    required List<Todo> primaryTodos,
    required List<CaptureTimeClarification> clarifications,
  }) : primaryTodos = List.unmodifiable(primaryTodos),
       clarifications = List.unmodifiable(clarifications);

  final String captureId;
  final String operationId;
  final WorkspaceReceipt receipt;
  final CaptureTrace trace;
  final List<Todo> primaryTodos;
  final List<CaptureTimeClarification> clarifications;
}

/// Persists `capture_log`, `capture_todo_links`, and sanitized on-device
/// `capture_metric_events` using raw SQLite statements and outer transactions
/// around [SqliteWorkspaceCommandStore.execute].
class SqliteCaptureStore {
  SqliteCaptureStore(
    this.db, {
    SqliteWorkspaceCommandStore? commandStore,
    DateTime Function()? clock,
    this.beforeFinalizeCommit,
  }) : _clock = clock ?? DateTime.now,
       commands =
           commandStore ?? SqliteWorkspaceCommandStore(db, clock: clock) {
    _metrics = CaptureMetricsReader(db, nowMicros: _nowMicros);
    _traces = CaptureTraceReader(db);
  }

  final AppDatabase db;
  final SqliteWorkspaceCommandStore commands;
  final DateTime Function() _clock;
  late final CaptureMetricsReader _metrics;
  late final CaptureTraceReader _traces;

  /// Synchronous fault-injection hook executed inside the outer transaction
  /// after [SqliteWorkspaceCommandStore.execute] and before finalizing
  /// `capture_log`, used to verify atomic rollback.
  final void Function()? beforeFinalizeCommit;

  Future<void>? _ready;
  Future<void> ensureReady() => _ready ??= installCaptureSchema(db);
  int _nowMicros() => _clock().toUtc().microsecondsSinceEpoch;

  Future<T> _writeTransaction<T>(Future<T> Function() action) =>
      db.transaction(() async {
        await db.customStatement(
          'UPDATE capture_log SET capture_id = capture_id WHERE 0',
        );
        return action();
      });

  Future<CommittedCaptureRecord> commitCapture({
    required CaptureSource source,
    required CaptureParseResult parsed,
    required PlannedCaptureBatch batch,
    int? latencyMs,
    int Function()? measureLatency,
  }) async {
    await ensureReady();
    final nowUs = _nowMicros();
    final primarySeriesId = batch.links
        .map((l) => l.seriesId)
        .whereType<String>()
        .firstOrNull;
    final stagedJson = jsonEncode({
      'command': batch.command.toJson(),
      'links': [
        for (final link in batch.links)
          {
            'i': link.itemIndex,
            't': link.todoId,
            's': link.seriesId,
            'p': link.isPrimaryOccurrence ? 1 : 0,
            'st': link.parseStatus.wire,
          },
      ],
    });

    await db.customStatement(
      'INSERT OR IGNORE INTO capture_log ('
      'capture_id, operation_id, entry_source, raw_text, parse_state, '
      'commit_state, item_count, series_id, attempt_count, '
      'first_attempt_failed, staged_command_json, created_at'
      ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, 0, ?, ?)',
      [
        batch.captureId,
        batch.operationId,
        source.wire,
        parsed.rawText,
        parsed.overallStatus.wire,
        CaptureCommitState.staged.wire,
        parsed.candidates.length,
        primarySeriesId,
        stagedJson,
        nowUs,
      ],
    );

    return _executeStagedCommit(
      captureId: batch.captureId,
      fallbackClarifications: batch.clarifications,
      latencyMs: latencyMs,
      measureLatency: measureLatency,
    );
  }

  Future<CommittedCaptureRecord> retryStagedCapture(
    String captureId, {
    int? latencyMs,
    int Function()? measureLatency,
  }) async {
    await ensureReady();
    return _executeStagedCommit(
      captureId: captureId,
      fallbackClarifications: const [],
      latencyMs: latencyMs,
      measureLatency: measureLatency,
    );
  }

  Future<CommittedCaptureRecord> _executeStagedCommit({
    required String captureId,
    required List<CaptureTimeClarification> fallbackClarifications,
    int? latencyMs,
    int Function()? measureLatency,
  }) async {
    try {
      return await _writeTransaction(() async {
        final row = await _traces.selectLogRow(captureId);
        if (row == null) {
          throw const WorkspaceFailure(WorkspaceFailureCode.notFound);
        }
        final operationId = row.read<String>('operation_id');
        final state = CaptureCommitState.fromWire(
          row.read<String>('commit_state'),
        );

        if (state != CaptureCommitState.staged) {
          final existingOp = await _traces.readReceipt(operationId);
          if (existingOp != null) {
            final primary = await _traces.loadPrimaryTodos(
              captureId,
              existingOp,
            );
            return CommittedCaptureRecord(
              captureId: captureId,
              operationId: operationId,
              receipt: existingOp,
              trace: (await _traces.traceByCaptureId(captureId))!,
              primaryTodos: primary,
              clarifications: _bindClarifications(
                fallbackClarifications,
                primary,
              ),
            );
          }
        }

        final rawStaged = row.readNullable<String>('staged_command_json');
        if (rawStaged == null) {
          throw const WorkspaceFailure(WorkspaceFailureCode.storageUnavailable);
        }
        final decoded = (jsonDecode(rawStaged) as Map).cast<String, Object?>();
        final command = decodeStagedWorkspaceCommand(
          jsonEncode(decoded['command']),
        );
        final rawLinks = (decoded['links']! as List)
            .cast<Map<dynamic, dynamic>>();

        final receipt = await commands.execute(command);
        beforeFinalizeCommit?.call();

        final committedUs = receipt.committedAt.toUtc().microsecondsSinceEpoch;
        for (final rawLink in rawLinks) {
          final link = rawLink.cast<String, Object?>();
          await db.customStatement(
            'INSERT OR IGNORE INTO capture_todo_links ('
            'capture_id, operation_id, todo_id, series_id, item_index, '
            'is_primary, parse_state, created_at'
            ') VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
            [
              captureId,
              operationId,
              link['t']! as String,
              link['s'] as String?,
              link['i']! as int,
              link['p']! as int,
              link['st']! as String,
              committedUs,
            ],
          );
        }

        await db.customStatement(
          'UPDATE capture_log '
          'SET commit_state = ?, '
          '    attempt_count = attempt_count + 1, '
          '    latency_ms = COALESCE(latency_ms, ?), '
          '    committed_at = COALESCE(committed_at, ?), '
          '    staged_command_json = NULL '
          'WHERE capture_id = ?',
          [
            CaptureCommitState.committed.wire,
            measureLatency?.call().clamp(0, 0x7fffffff) ?? latencyMs,
            committedUs,
            captureId,
          ],
        );

        final primary = await _traces.loadPrimaryTodos(captureId, receipt);
        return CommittedCaptureRecord(
          captureId: captureId,
          operationId: operationId,
          receipt: receipt,
          trace: (await _traces.traceByCaptureId(captureId))!,
          primaryTodos: primary,
          clarifications: _bindClarifications(fallbackClarifications, primary),
        );
      });
    } on Object catch (error) {
      final failure = switch (error) {
        WorkspaceFailure(code: WorkspaceFailureCode.versionConflict) ||
        WorkspaceFailure(
          code: WorkspaceFailureCode.idempotencyMismatch,
        ) => CaptureFailureReason.conflict,
        _ => CaptureFailureReason.storageFailure,
      };
      await _recordCommitFailure(captureId, failure);
      if (error is WorkspaceFailure) rethrow;
      throw const WorkspaceFailure(WorkspaceFailureCode.storageUnavailable);
    }
  }

  List<CaptureTimeClarification> _bindClarifications(
    List<CaptureTimeClarification> items,
    List<Todo> primary,
  ) => [
    for (final item in items)
      if (item.candidateIndex < primary.length)
        item.bindTodo(
          id: primary[item.candidateIndex].id,
          version: primary[item.candidateIndex].version,
        )
      else
        item,
  ];

  Future<void> _recordCommitFailure(
    String captureId,
    CaptureFailureReason reason,
  ) async {
    try {
      final row = await _traces.selectLogRow(captureId);
      if (row == null || row.readNullable<int>('committed_at') != null) return;
      final source = row.read<String>('entry_source');
      await db.customStatement(
        'UPDATE capture_log '
        'SET attempt_count = attempt_count + 1, '
        '    first_attempt_failed = 1, '
        '    last_failure_code = ? '
        'WHERE capture_id = ? AND committed_at IS NULL',
        [reason.wire, captureId],
      );
      await db.customStatement(
        'INSERT OR REPLACE INTO capture_metric_events ('
        'event_key, capture_id, entry_source, outcome, failure_code, recorded_at'
        ') VALUES (?, ?, ?, ?, ?, ?)',
        [
          '$captureId:commit_failure',
          captureId,
          source,
          'commit_failed',
          reason.wire,
          _nowMicros(),
        ],
      );
    } on Object {
      // Preserving the caller's original WorkspaceFailure takes precedence.
    }
  }

  Future<WorkspaceReceipt> resolveClarification({
    required String todoId,
    required int expectedVersion,
    required CaptureTimeClarification clarification,
    required CaptureTimeOption chosen,
    String? operationId,
  }) async {
    await ensureReady();
    final command = planClarificationResolution(
      operationId: operationId ?? newWorkspaceId('clarify'),
      todoId: todoId,
      expectedVersion: expectedVersion,
      clarification: clarification,
      chosen: chosen,
    );
    return _writeTransaction(() async {
      final receipt = await commands.execute(command);
      await _markTodoLinkResolved(todoId);
      return receipt;
    });
  }

  Future<void> markTodoReviewed(String todoId) async {
    await ensureReady();
    await _writeTransaction(() => _markTodoLinkResolved(todoId));
  }

  Future<void> _markTodoLinkResolved(String todoId) async {
    await db.customStatement(
      'UPDATE capture_todo_links SET parse_state = ? WHERE todo_id = ?',
      [CaptureParseStatus.resolved.wire, todoId],
    );
    await db.customStatement(
      'UPDATE capture_log '
      'SET parse_state = ? '
      'WHERE capture_id IN ('
      '  SELECT capture_id FROM capture_todo_links WHERE todo_id = ?'
      ') AND NOT EXISTS ('
      '  SELECT 1 FROM capture_todo_links '
      '  WHERE capture_todo_links.capture_id = capture_log.capture_id '
      '    AND capture_todo_links.deleted_at IS NULL '
      '    AND capture_todo_links.parse_state != ?'
      ") AND parse_state NOT IN ('undone', 'deleted')",
      [
        CaptureParseStatus.resolved.wire,
        todoId,
        CaptureParseStatus.resolved.wire,
      ],
    );
  }

  Future<void> clearRawText(String captureId) async {
    await ensureReady();
    await db.customStatement(
      'UPDATE capture_log '
      'SET raw_text = NULL, raw_cleared_at = COALESCE(raw_cleared_at, ?) '
      'WHERE capture_id = ?',
      [_nowMicros(), captureId],
    );
  }

  Future<void> discardStaged(String captureId) async {
    await ensureReady();
    await db.customStatement(
      'DELETE FROM capture_log WHERE capture_id = ? AND commit_state = ?',
      [captureId, CaptureCommitState.staged.wire],
    );
  }

  Future<int> purgeStagedBefore(DateTime cutoff) async {
    await ensureReady();
    return _metrics.purgeStagedBefore(cutoff);
  }

  Future<List<StagedCaptureDraft>> loadStagedDrafts() async {
    await ensureReady();
    return _metrics.loadStagedDrafts();
  }

  Future<void> recordNonCommitOutcome({
    required String captureId,
    required CaptureSource source,
    required CaptureFailureReason reason,
  }) async {
    await ensureReady();
    await _metrics.recordNonCommitOutcome(
      captureId: captureId,
      source: source,
      reason: reason,
    );
  }

  Future<CaptureMetricsSummary> loadMetrics() async {
    await ensureReady();
    return _metrics.loadMetrics();
  }

  Future<CaptureTrace?> traceForTodo(String todoId) async {
    await ensureReady();
    return _traces.traceForTodo(todoId);
  }

  Future<CaptureTrace?> traceByCaptureId(String captureId) async {
    await ensureReady();
    return _traces.traceByCaptureId(captureId);
  }
}
