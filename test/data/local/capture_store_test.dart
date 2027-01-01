import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/agent/agent_prompt.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/capture_schema.dart';
import 'package:towork/data/local/capture_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/capture/capture_command_planner.dart';
import 'package:towork/domain/capture/capture_models.dart';
import 'package:towork/domain/capture/capture_utterance_parser.dart';
import 'package:towork/domain/diagnostics/error_log_sanitizer.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

void main() {
  final fixedNow = DateTime.utc(2026, 11, 2, 1, 30);
  const zone = 'Asia/Shanghai';
  const parser = CaptureUtteranceParser();

  late Directory tempDir;
  late File dbFile;
  late AppDatabase db;
  late SqliteWorkspaceCommandStore commandStore;
  late SqliteCaptureStore captureStore;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('capture-store-test');
    dbFile = File('${tempDir.path}/workspace.sqlite');
    db = AppDatabase.background(dbFile);
    await installCaptureSchema(db);
    commandStore = SqliteWorkspaceCommandStore(db, clock: () => fixedNow);
    captureStore = SqliteCaptureStore(
      db,
      commandStore: commandStore,
      clock: () => fixedNow,
    );
  });

  tearDown(() async {
    await db.close();
    await tempDir.delete(recursive: true);
  });

  PlannedCaptureBatch plan(String captureId, String text) {
    final parsed = parser.parse(
      text,
      now: fixedNow,
      timeZoneName: zone,
      captureId: captureId,
    );
    return planCaptureBatch(
      captureId: captureId,
      parsed: parsed,
      now: fixedNow,
    );
  }

  test('V1 2.1 installs schema and triggers without audio columns and supports dual connections', () async {
    final cols = await db
        .customSelect("PRAGMA table_info('capture_log')")
        .get();
    final names = cols.map((r) => r.read<String>('name')).toSet();
    expect(
      names,
      containsAll([
        'capture_id',
        'operation_id',
        'entry_source',
        'raw_text',
        'parse_state',
        'commit_state',
        'latency_ms',
      ]),
    );
    expect(
      names.any(
        (n) => n.contains('audio') || n.contains('pcm') || n.contains('wav'),
      ),
      isFalse,
    );

    final triggers = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'trigger'")
        .get();
    expect(
      triggers.map((r) => r.read<String>('name')).toSet(),
      containsAll(captureSchemaTriggers),
    );

    final db2 = AppDatabase.background(dbFile);
    try {
      await installCaptureSchema(db2);
      final store2 = SqliteCaptureStore(db2, clock: () => fixedNow);
      final parsed = parser.parse(
        '明天下午三点开会',
        now: fixedNow,
        timeZoneName: zone,
      );
      final committed = await captureStore.commitCapture(
        source: CaptureSource.quickAskVoice,
        parsed: parsed,
        batch: plan('dual_1', '明天下午三点开会'),
        latencyMs: 32,
      );
      final fromPeer = await store2.traceForTodo(
        committed.primaryTodos.single.id,
      );
      expect(fromPeer?.rawText, '明天下午三点开会');
    } finally {
      await db2.close();
    }
  });

  test('V1 2.2 stages before commit, rolls back atomically on failure, and deduplicates peer-window retries', () async {
    var shouldFail = true;
    final flakyStore = SqliteCaptureStore(
      db,
      commandStore: commandStore,
      clock: () => fixedNow,
      beforeFinalizeCommit: () {
        if (shouldFail) throw StateError('injected mid-transaction fault');
      },
    );

    final parsed = parser.parse('下周五交稿', now: fixedNow, timeZoneName: zone);
    final batch = plan('cap_retry_1', '下周五交稿');

    await expectLater(
      flakyStore.commitCapture(
        source: CaptureSource.todoVoice,
        parsed: parsed,
        batch: batch,
        latencyMs: 25,
      ),
      throwsA(isA<WorkspaceFailure>()),
    );

    // FC1 entity table rolled back cleanly while staged draft remained recoverable.
    expect((await commandStore.load()).todos, isEmpty);
    final staged = await flakyStore.loadStagedDrafts();
    expect(staged, hasLength(1));
    expect(staged.single.captureId, 'cap_retry_1');
    expect(staged.single.rawText, '下周五交稿');

    shouldFail = false;
    final db2 = AppDatabase.background(dbFile);
    try {
      final peerStore = SqliteCaptureStore(db2, clock: () => fixedNow);
      final results = await Future.wait([
        flakyStore.retryStagedCapture('cap_retry_1', latencyMs: 28),
        peerStore.retryStagedCapture('cap_retry_1', latencyMs: 35),
      ]);
      expect(results[0].operationId, results[1].operationId);
      expect((await commandStore.load()).todos, hasLength(1));
      expect(await flakyStore.loadStagedDrafts(), isEmpty);
    } finally {
      await db2.close();
    }
  });

  test('V1 2.3 preserves raw text across title edits, blocks SQL mutation/revival, and propagates source deletion', () async {
    const secretUtterance = '明天下午三点跟客户核对星河合同';
    final parsed = parser.parse(
      secretUtterance,
      now: fixedNow,
      timeZoneName: zone,
    );
    final committed = await captureStore.commitCapture(
      source: CaptureSource.quickTile,
      parsed: parsed,
      batch: plan('cap_trace_1', secretUtterance),
      latencyMs: 18,
    );
    final todo = committed.primaryTodos.single;

    // Editing task title via FC1 never alters raw_text.
    await commandStore.execute(
      WorkspaceCommand(
        operationId: 'edit_title_1',
        actions: [
          WorkspaceMutation(
            actionId: 'a_0',
            kind: WorkspaceEntityKind.todo,
            entityId: todo.id,
            mutation: WorkspaceMutationKind.update,
            expectedVersion: todo.version,
            patch: {'title': '修改后的新标题'},
          ),
        ],
      ),
    );
    final afterEdit = await captureStore.traceForTodo(todo.id);
    expect(afterEdit?.rawText, secretUtterance);

    // Trigger rejects overwriting non-null raw_text.
    await expectLater(
      db.customStatement(
        "UPDATE capture_log SET raw_text = '篡改文本' WHERE capture_id = 'cap_trace_1'",
      ),
      throwsA(anything),
    );

    // Default Agent prompt, sanitizer, and metrics exclude raw_text.
    final promptText = AgentPrompt.turn(
      AgentPromptContext(
        now: fixedNow,
        offset: const Duration(hours: 8),
        zoneName: zone,
        openTodos: [PromptTodo(id: todo.id, version: 2, title: '修改后的新标题')],
        openTodoCount: 1,
      ),
    );
    expect(promptText, isNot(contains(secretUtterance)));
    final sanitized = ErrorLogSanitizer.sanitizeErrorType(
      Exception('failed saving $secretUtterance'),
    );
    expect(sanitized, isNot(contains(secretUtterance)));

    // User explicitly clears raw_text -> task survives, raw_text is NULL and unrevivable.
    await captureStore.clearRawText('cap_trace_1');
    final afterClear = await captureStore.traceForTodo(todo.id);
    expect(afterClear?.rawText, isNull);
    expect(afterClear?.isRawCleared, isTrue);
    expect((await commandStore.load()).todos, hasLength(1));
    await expectLater(
      db.customStatement(
        "UPDATE capture_log SET raw_text = '恢复原话' WHERE capture_id = 'cap_trace_1'",
      ),
      throwsA(anything),
    );

    // Second item: deleting source todo automatically purges raw_text via trigger.
    const secondUtterance = '后天寄保密协议原件';
    final second = await captureStore.commitCapture(
      source: CaptureSource.todoVoice,
      parsed: parser.parse(secondUtterance, now: fixedNow, timeZoneName: zone),
      batch: plan('cap_trace_2', secondUtterance),
    );
    final secondTodo = second.primaryTodos.single;
    await commandStore.execute(
      WorkspaceCommand(
        operationId: 'del_source_2',
        actions: [
          WorkspaceMutation(
            actionId: 'a_0',
            kind: WorkspaceEntityKind.todo,
            entityId: secondTodo.id,
            mutation: WorkspaceMutationKind.delete,
            expectedVersion: secondTodo.version,
          ),
        ],
      ),
    );
    expect(await captureStore.traceForTodo(secondTodo.id), isNull);
    final rawRow = await db
        .customSelect(
          'SELECT raw_text, deleted_at FROM capture_log WHERE capture_id = ?',
          variables: [const Variable('cap_trace_2')],
        )
        .getSingle();
    expect(rawRow.readNullable<String>('raw_text'), isNull);
    expect(rawRow.readNullable<int>('deleted_at'), isNotNull);
  });

  test('V2 1.3 & 1.4 multi-item self-correction undo and targeted time clarification update', () async {
    const multiText = '周三交稿，不对，改到周四，再买牛奶';
    final parsedMulti = parser.parse(
      multiText,
      now: fixedNow,
      timeZoneName: zone,
    );
    final committedMulti = await captureStore.commitCapture(
      source: CaptureSource.quickAskVoice,
      parsed: parsedMulti,
      batch: plan('cap_multi_1', multiText),
    );
    expect(committedMulti.primaryTodos.map((t) => t.title).toList(), [
      '交稿',
      '买牛奶',
    ]);
    for (final item in committedMulti.primaryTodos) {
      final trace = await captureStore.traceForTodo(item.id);
      expect(trace?.rawText, multiText);
    }

    // Whole batch undo via single FC1 changesetId triggers capture_log undo state & raw wipe.
    await commandStore.undo(
      committedMulti.receipt.changesetId,
      operationId: 'undo_multi_1',
    );
    expect((await commandStore.load()).todos, isEmpty);
    final undoneTrace = await captureStore.traceByCaptureId('cap_multi_1');
    expect(undoneTrace?.commitState, CaptureCommitState.undone);
    expect(undoneTrace?.undoneAt, isNotNull);
    expect(undoneTrace?.rawText, isNull);

    // Ambiguous time clarification updates ONLY the target todo without touching raw_text.
    const ambText = '明天三点开会';
    final parsedAmb = parser.parse(ambText, now: fixedNow, timeZoneName: zone);
    final committedAmb = await captureStore.commitCapture(
      source: CaptureSource.todoVoice,
      parsed: parsedAmb,
      batch: plan('cap_amb_1', ambText),
    );
    final ambTodo = committedAmb.primaryTodos.single;
    expect(ambTodo.dueAt, isNull);
    expect(
      (await captureStore.traceForTodo(ambTodo.id))?.effectiveItemStatus,
      CaptureParseStatus.ambiguousTime,
    );

    final clarification = committedAmb.clarifications.single;
    final pmOption = clarification.options.firstWhere((o) => o.hour == 15);
    await captureStore.resolveClarification(
      todoId: ambTodo.id,
      expectedVersion: ambTodo.version,
      clarification: clarification,
      chosen: pmOption,
    );

    final updatedEntity = (await commandStore.load()).find(
      WorkspaceEntityKind.todo,
      ambTodo.id,
    )!;
    expect(updatedEntity.version, 2);
    expect(updatedEntity.data['title'], '开会');
    expect(
      updatedEntity.data['due_at'],
      pmOption.resolvedDueAt.toUtc().toIso8601String(),
    );
    final resolvedTrace = await captureStore.traceForTodo(ambTodo.id);
    expect(resolvedTrace?.effectiveItemStatus, CaptureParseStatus.resolved);
    expect(resolvedTrace?.rawText, ambText);
  });

  test('V1 3.2 records 9/10 first-pass rate and 1/10 undo rate across 10 valid captures', () async {
    var failNext = false;
    final store = SqliteCaptureStore(
      db,
      commandStore: commandStore,
      clock: () => fixedNow,
      beforeFinalizeCommit: () {
        if (failNext) throw StateError('disk busy');
      },
    );

    final receipts = <WorkspaceReceipt>[];
    for (var i = 1; i <= 9; i++) {
      final text = '样本任务 $i';
      final res = await store.commitCapture(
        source: i.isOdd ? CaptureSource.todoVoice : CaptureSource.quickAskVoice,
        parsed: parser.parse(text, now: fixedNow, timeZoneName: zone),
        batch: plan('metric_$i', text),
        latencyMs: 20 + i,
      );
      receipts.add(res.receipt);
    }

    // 10th capture fails first try, then succeeds on retry (must count as 1 sample, 0 first-pass).
    failNext = true;
    await expectLater(
      store.commitCapture(
        source: CaptureSource.todoVoice,
        parsed: parser.parse('样本任务 10', now: fixedNow, timeZoneName: zone),
        batch: plan('metric_10', '样本任务 10'),
        latencyMs: 40,
      ),
      throwsA(isA<WorkspaceFailure>()),
    );
    failNext = false;
    final tenth = await store.retryStagedCapture('metric_10', latencyMs: 35);
    receipts.add(tenth.receipt);

    // Undo 1 of the 10 succeeded captures.
    await commandStore.undo(
      receipts.first.changesetId,
      operationId: 'undo_metric_1',
    );

    // Separate cancel and interrupt outcomes do not inflate validCaptures (10).
    await store.recordNonCommitOutcome(
      captureId: 'cancel_only',
      source: CaptureSource.todoVoice,
      reason: CaptureFailureReason.cancelled,
    );
    await store.recordNonCommitOutcome(
      captureId: 'interrupt_only',
      source: CaptureSource.quickAskVoice,
      reason: CaptureFailureReason.interrupted,
    );

    final metrics = await store.loadMetrics();
    expect(metrics.overall.validCaptures, 10);
    expect(metrics.overall.firstPassSucceeded, 9);
    expect(metrics.overall.committedOperations, 10);
    expect(metrics.overall.undoneOperations, 1);
    expect(metrics.overall.cancelledCount, 1);
    expect(metrics.overall.interruptedCount, 1);
    expect(
      metrics.overall.failureCounts[CaptureFailureReason.storageFailure],
      1,
    );
    expect(metrics.overall.medianLatencyMs, isNotNull);
  });
}
