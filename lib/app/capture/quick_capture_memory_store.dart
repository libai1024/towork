import '../../domain/capture/capture_command_planner.dart';
import '../../domain/capture/capture_models.dart';
import '../../domain/models/todo.dart';
import '../workspace_ui_commands.dart';

/// Lightweight in-memory trace and metric ledger used only when running isolated
/// UI widget fixtures that do not mount an [AppDatabase].
class InMemoryCaptureLedger {
  final Map<String, CaptureTrace> _tracesByTodo = {};
  final Map<String, CaptureTrace> _tracesByCapture = {};
  final List<(CaptureSource, bool, bool, int?)> _captures = [];
  final List<(CaptureSource, CaptureFailureReason)> _failures = [];

  Future<
    (
      List<Todo>,
      CaptureTrace,
      List<CaptureTimeClarification>,
      Future<void> Function(),
    )
  >
  commit({
    required WorkspaceUiCommands uiCommands,
    required DateTime Function() clock,
    required void Function() bumpRevision,
    required String captureId,
    required CaptureSource source,
    required CaptureParseResult parsed,
    required PlannedCaptureBatch batch,
    int? latencyMs,
  }) async {
    final created = <Todo>[];
    final undos = <UiWorkspaceChange<Todo>>[];
    final categoryId =
        batch.command.actions.first.patch['category_id'] as String?;
    for (final candidate in parsed.candidates) {
      final change = await uiCommands.appendTodo(
        title: candidate.title,
        dueAt: candidate.dueAt?.toLocal(),
        remindRules: candidate.buildRemindRules(
          '${batch.operationId}_${candidate.index}',
        ),
        categoryId: categoryId,
        operationId: '${batch.operationId}_${candidate.index}',
        clock: clock,
      );
      created.add(change.value);
      undos.add(change);
    }
    final now = clock();
    final trace = CaptureTrace(
      captureId: captureId,
      operationId: batch.operationId,
      source: source,
      parseStatus: parsed.overallStatus,
      commitState: CaptureCommitState.committed,
      itemCount: created.length,
      createdAt: now,
      committedAt: now,
      rawText: parsed.rawText,
      latencyMs: latencyMs,
    );
    _tracesByCapture[captureId] = trace;
    for (var i = 0; i < created.length; i++) {
      _tracesByTodo[created[i].id] = CaptureTrace(
        captureId: captureId,
        operationId: batch.operationId,
        source: source,
        parseStatus: parsed.overallStatus,
        todoParseStatus: parsed.candidates[i].parseStatus,
        commitState: CaptureCommitState.committed,
        itemCount: created.length,
        createdAt: now,
        committedAt: now,
        rawText: parsed.rawText,
        latencyMs: latencyMs,
      );
    }
    final entryIndex = _captures.length;
    _captures.add((source, true, false, latencyMs));
    final clarifications = [
      for (final c in parsed.candidates)
        if (c.clarification != null && c.index < created.length)
          c.clarification!.bindTodo(
            id: created[c.index].id,
            version: created[c.index].version,
          ),
    ];
    return (
      created,
      trace,
      clarifications,
      () async {
        for (final u in undos.reversed) {
          await u.undo();
        }
        for (final t in created) {
          _tracesByTodo.remove(t.id);
        }
        _tracesByCapture.remove(captureId);
        _captures[entryIndex] = (source, true, true, latencyMs);
        bumpRevision();
      },
    );
  }

  void markResolved(String todoId) {
    final old = _tracesByTodo[todoId];
    if (old == null) return;
    final resolved = CaptureTrace(
      captureId: old.captureId,
      operationId: old.operationId,
      source: old.source,
      parseStatus: CaptureParseStatus.resolved,
      todoParseStatus: CaptureParseStatus.resolved,
      commitState: old.commitState,
      itemCount: old.itemCount,
      createdAt: old.createdAt,
      rawText: old.rawText,
      rawClearedAt: old.rawClearedAt,
      committedAt: old.committedAt,
      latencyMs: old.latencyMs,
    );
    _tracesByTodo[todoId] = resolved;
    _tracesByCapture[old.captureId] = resolved;
  }

  void clearRawText(String captureId, DateTime clearedAt) {
    final old = _tracesByCapture[captureId];
    if (old == null) return;
    final cleared = CaptureTrace(
      captureId: old.captureId,
      operationId: old.operationId,
      source: old.source,
      parseStatus: old.parseStatus,
      todoParseStatus: old.todoParseStatus,
      commitState: old.commitState,
      itemCount: old.itemCount,
      createdAt: old.createdAt,
      rawText: null,
      rawClearedAt: clearedAt,
      committedAt: old.committedAt,
      latencyMs: old.latencyMs,
    );
    _tracesByCapture[captureId] = cleared;
    for (final entry in _tracesByTodo.entries.toList()) {
      if (entry.value.captureId == captureId) {
        _tracesByTodo[entry.key] = cleared;
      }
    }
  }

  void recordFailure(CaptureSource source, CaptureFailureReason reason) {
    _failures.add((source, reason));
  }

  CaptureTrace? traceForTodo(String todoId) => _tracesByTodo[todoId];

  CaptureMetricsSummary loadMetrics() {
    CaptureSourceMetrics build(CaptureSource? filter) {
      final caps = _captures
          .where((e) => filter == null || e.$1 == filter)
          .toList();
      final fails = _failures
          .where((e) => filter == null || e.$1 == filter)
          .toList();
      final counts = <CaptureFailureReason, int>{};
      var cancelled = 0;
      var interrupted = 0;
      for (final (_, r) in fails) {
        if (r == CaptureFailureReason.cancelled) {
          cancelled++;
        } else if (r == CaptureFailureReason.interrupted) {
          interrupted++;
        } else {
          counts[r] = (counts[r] ?? 0) + 1;
        }
      }
      return CaptureSourceMetrics(
        source: filter,
        validCaptures: caps.length,
        firstPassSucceeded: caps.where((e) => e.$2).length,
        committedOperations: caps.length,
        undoneOperations: caps.where((e) => e.$3).length,
        latenciesMs: [
          for (final c in caps)
            if (c.$4 != null) c.$4!,
        ],
        cancelledCount: cancelled,
        interruptedCount: interrupted,
        failureCounts: counts,
      );
    }

    return CaptureMetricsSummary(
      overall: build(null),
      bySource: {for (final s in CaptureSource.values) s: build(s)},
    );
  }
}
