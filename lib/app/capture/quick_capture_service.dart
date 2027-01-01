import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local/capture_store.dart';
import '../../data/local/workspace_command_store.dart';
import '../../data/local/workspace_model_codec.dart';
import '../../data/platform/device_time_zone.dart';
import '../../domain/capture/capture_command_planner.dart';
import '../../domain/capture/capture_models.dart';
import '../../domain/capture/capture_utterance_parser.dart';
import '../../domain/models/todo.dart';
import '../../domain/workspace/workspace_commands.dart';
import '../local_database_provider.dart';
import '../local_workspace_session.dart';
import '../providers.dart';
import '../workspace_clock.dart';
import '../workspace_ui_commands.dart';
import 'quick_capture_memory_store.dart';

final captureTimeZoneProvider = Provider<Future<String> Function()>(
  (_) => readDeviceTimeZone,
);

/// Optional V2.2 model-refinement bridge. Null in V1 and V2.1 so offline quick
/// capture never initiates model transmission unless V2.2 is explicitly wired.
final captureRefinementGatewayProvider = Provider<CaptureRefinementGateway?>(
  (_) => null,
);

final captureRevisionProvider = StateProvider<int>((_) => 0);

final captureStoreProvider = Provider<SqliteCaptureStore?>((ref) {
  final db = ref.watch(localDatabaseProvider).valueOrNull;
  if (db == null) return null;
  final clock = ref.watch(workspaceNowProvider);
  return SqliteCaptureStore(
    db,
    commandStore: SqliteWorkspaceCommandStore(db, clock: clock),
    clock: clock,
  );
});

final quickCaptureServiceProvider = Provider<QuickCaptureService>((ref) {
  return QuickCaptureService(
    store: ref.watch(captureStoreProvider),
    session: ref.watch(localWorkspaceSessionProvider),
    uiCommands: ref.watch(workspaceUiCommandsProvider),
    todoReader: ref.watch(todoListProvider.notifier),
    clock: ref.watch(workspaceNowProvider),
    readTimeZone: ref.watch(captureTimeZoneProvider),
    bumpRevision: () => ref.read(captureRevisionProvider.notifier).state++,
  );
});

final todoCaptureTraceProvider = FutureProvider.autoDispose
    .family<CaptureTrace?, String>((ref, todoId) async {
      ref.watch(captureRevisionProvider);
      ref.watch(todoListProvider);
      return ref.watch(quickCaptureServiceProvider).traceForTodo(todoId);
    });

final captureMetricsSummaryProvider =
    FutureProvider.autoDispose<CaptureMetricsSummary>((ref) async {
      ref.watch(captureRevisionProvider);
      return ref.watch(quickCaptureServiceProvider).loadMetrics();
    });

class QuickCaptureCommitResult {
  QuickCaptureCommitResult({
    required this.captureId,
    required this.operationId,
    required this.source,
    required List<Todo> todos,
    required this.trace,
    required List<CaptureTimeClarification> clarifications,
    required this.undo,
    this.receipt,
  }) : todos = List.unmodifiable(todos),
       clarifications = List.unmodifiable(clarifications);

  final String captureId;
  final String operationId;
  final CaptureSource source;
  final List<Todo> todos;
  final CaptureTrace trace;
  final List<CaptureTimeClarification> clarifications;
  final WorkspaceReceipt? receipt;
  final Future<void> Function() undo;

  /// Narrow refinement payload for V2.2: never exposes `trace.rawText`.
  CaptureRefinementTarget get refinementTarget => CaptureRefinementTarget(
    captureId: captureId,
    operationId: operationId,
    items: [
      for (final todo in todos)
        CaptureRefinementItem(
          todoId: todo.id,
          expectedVersion: todo.version,
          title: todo.title,
          dueAt: todo.dueAt,
          categoryId: todo.categoryId,
        ),
    ],
  );
}

class QuickCaptureService {
  QuickCaptureService({
    required this.store,
    required this.session,
    required this.uiCommands,
    required this.todoReader,
    required this.clock,
    required this.readTimeZone,
    required this.bumpRevision,
    this._parser = const CaptureUtteranceParser(),
  });

  final SqliteCaptureStore? store;
  final LocalWorkspaceSession? session;
  final WorkspaceUiCommands uiCommands;
  final TodoReadStore todoReader;
  final DateTime Function() clock;
  final Future<String> Function() readTimeZone;
  final void Function() bumpRevision;
  final CaptureUtteranceParser _parser;
  final InMemoryCaptureLedger _memory = InMemoryCaptureLedger();

  Future<String> _safeTimeZone() async {
    try {
      return await readTimeZone();
    } on Object {
      return '';
    }
  }

  Future<CaptureParseResult> parsePreview(
    String text, {
    String? captureId,
    int sequence = 0,
    bool isTemporary = true,
  }) async => _parser.parse(
    text,
    now: clock(),
    timeZoneName: await _safeTimeZone(),
    captureId: captureId,
    sequence: sequence,
    isTemporary: isTemporary,
  );

  CaptureParseResult parsePreviewSync(
    String text, {
    String timeZoneName = '',
    String? captureId,
    int sequence = 0,
    bool isTemporary = true,
  }) => _parser.parse(
    text,
    now: clock(),
    timeZoneName: timeZoneName,
    captureId: captureId,
    sequence: sequence,
    isTemporary: isTemporary,
  );

  Future<QuickCaptureCommitResult> commit({
    required String captureId,
    required CaptureSource source,
    required String text,
    String? categoryId,
    int? latencyMs,
    int Function()? measureLatency,
  }) async {
    final now = clock();
    final zone = await _safeTimeZone();
    final parsed = _parser.parse(
      text,
      now: now,
      timeZoneName: zone,
      captureId: captureId,
      isTemporary: false,
    );
    if (parsed.isEmpty) {
      await recordOutcome(
        captureId: captureId,
        source: source,
        reason: CaptureFailureReason.noResult,
      );
      throw const WorkspaceFailure(WorkspaceFailureCode.validation);
    }

    final batch = planCaptureBatch(
      captureId: captureId,
      parsed: parsed,
      now: now,
      categoryId: categoryId,
    );

    final sqlite = store;
    final localSession = session;
    if (sqlite != null) {
      Future<CommittedCaptureRecord> runCommit() async {
        final committed = await sqlite.commitCapture(
          source: source,
          parsed: parsed,
          batch: batch,
          latencyMs: latencyMs,
          measureLatency: measureLatency,
        );
        localSession?.accept(WorkspaceSnapshot(committed.receipt.affected));
        return committed;
      }

      try {
        final committed = localSession == null
            ? await runCommit()
            : await localSession.foreground(runCommit);
        bumpRevision();
        return _wrapCommitted(source, committed);
      } on Object {
        bumpRevision();
        rethrow;
      }
    }

    if (localSession != null) {
      throw const WorkspaceFailure(WorkspaceFailureCode.storageUnavailable);
    }
    final (todos, trace, clarifications, undo) = await _memory.commit(
      uiCommands: uiCommands,
      clock: clock,
      bumpRevision: bumpRevision,
      captureId: captureId,
      source: source,
      parsed: parsed,
      batch: batch,
      latencyMs: latencyMs,
    );
    bumpRevision();
    return QuickCaptureCommitResult(
      captureId: captureId,
      operationId: batch.operationId,
      source: source,
      todos: todos,
      trace: trace,
      clarifications: clarifications,
      undo: undo,
    );
  }

  Future<QuickCaptureCommitResult> retry({
    required String captureId,
    required CaptureSource source,
    int? latencyMs,
    int Function()? measureLatency,
  }) async {
    final sqlite = store;
    final localSession = session;
    if (sqlite == null) {
      throw const WorkspaceFailure(WorkspaceFailureCode.notFound);
    }
    Future<CommittedCaptureRecord> runRetry() async {
      final committed = await sqlite.retryStagedCapture(
        captureId,
        latencyMs: latencyMs,
        measureLatency: measureLatency,
      );
      localSession?.accept(WorkspaceSnapshot(committed.receipt.affected));
      return committed;
    }

    final committed = localSession == null
        ? await runRetry()
        : await localSession.foreground(runRetry);
    bumpRevision();
    return _wrapCommitted(source, committed);
  }

  QuickCaptureCommitResult _wrapCommitted(
    CaptureSource source,
    CommittedCaptureRecord record,
  ) {
    final sqlite = store!;
    final localSession = session;
    var undone = false;
    return QuickCaptureCommitResult(
      captureId: record.captureId,
      operationId: record.operationId,
      source: source,
      todos: record.primaryTodos,
      trace: record.trace,
      clarifications: record.clarifications,
      receipt: record.receipt,
      undo: () async {
        if (undone) return;
        final undoId = newWorkspaceId('undo');
        if (localSession != null) {
          await localSession.undo(record.receipt.changesetId, undoId);
        } else {
          await sqlite.commands.undo(
            record.receipt.changesetId,
            operationId: undoId,
          );
        }
        undone = true;
        bumpRevision();
      },
    );
  }

  Future<Todo?> resolveClarification({
    required CaptureTimeClarification clarification,
    required CaptureTimeOption chosen,
  }) async {
    final todoId = clarification.todoId;
    if (todoId == null) return null;
    final current = todoReader.byId(todoId);
    final expectedVersion = current?.version ?? clarification.expectedVersion;
    if (expectedVersion == null) return null;

    final sqlite = store;
    final localSession = session;
    if (sqlite != null) {
      Future<WorkspaceReceipt> apply() async {
        final receipt = await sqlite.resolveClarification(
          todoId: todoId,
          expectedVersion: expectedVersion,
          clarification: clarification,
          chosen: chosen,
        );
        localSession?.accept(WorkspaceSnapshot(receipt.affected));
        return receipt;
      }

      final receipt = localSession == null
          ? await apply()
          : await localSession.foreground(apply);
      bumpRevision();
      final updated = receipt.affected.firstOrNull;
      return updated == null ? todoReader.byId(todoId) : workspaceTodo(updated);
    }

    if (current == null) return null;
    final reminders = clarification.remindOffsetMinutes == null
        ? const <RemindRule>[]
        : [
            RemindRule(
              id: '${todoId}_r0',
              offsetMinutes: clarification.remindOffsetMinutes,
            ),
          ];
    await uiCommands.updateTodo(
      current.copyWith(
        title: clarification.resolvedTitle,
        dueAt: chosen.resolvedDueAt.toLocal(),
        remindRules: reminders,
      ),
    );
    _memory.markResolved(todoId);
    bumpRevision();
    return todoReader.byId(todoId);
  }

  Future<void> markTodoReviewed(String todoId) async {
    if (store != null) {
      await store!.markTodoReviewed(todoId);
    } else {
      _memory.markResolved(todoId);
    }
    bumpRevision();
  }

  Future<void> clearTranscript(String captureId) async {
    if (store != null) {
      await store!.clearRawText(captureId);
    } else {
      _memory.clearRawText(captureId, clock());
    }
    bumpRevision();
  }

  Future<void> discardStaged(String captureId) async {
    await store?.discardStaged(captureId);
    bumpRevision();
  }

  Future<void> recordOutcome({
    required String captureId,
    required CaptureSource source,
    required CaptureFailureReason reason,
  }) async {
    if (store != null) {
      await store!.recordNonCommitOutcome(
        captureId: captureId,
        source: source,
        reason: reason,
      );
    } else {
      _memory.recordFailure(source, reason);
    }
    bumpRevision();
  }

  Future<CaptureTrace?> traceForTodo(String todoId) async {
    if (store != null) return store!.traceForTodo(todoId);
    return todoReader.byId(todoId) == null
        ? null
        : _memory.traceForTodo(todoId);
  }

  Future<CaptureMetricsSummary> loadMetrics() async =>
      store != null ? store!.loadMetrics() : _memory.loadMetrics();
}
