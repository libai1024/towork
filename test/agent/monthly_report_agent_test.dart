import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/agent/agent_runner.dart';
import 'package:towork/agent/report_agent_tools.dart';
import 'package:towork/agent/tools/local_recall_tool.dart';
import 'package:towork/app/navigation_requests.dart';
import 'package:towork/app/report_generation.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/core/agent/agent_report_results.dart';
import 'package:towork/data/local/agent_run_store.dart';
import 'package:towork/data/local/agent_tool_executor.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/period_report_opener.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/ai/permission_policy.dart';
import 'package:towork/domain/chat/local_chat.dart';
import 'package:towork/domain/chat/recall.dart';
import 'package:towork/domain/chat/record_target.dart';
import 'package:towork/domain/chat/report_entry.dart';
import 'package:towork/domain/reports/monthly_review_target.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

import '../support/free/fake_model_gateway.dart';

const _apiKey = 'synthetic-m4-agent-key';

JsonObject _toolCall(String id, String name, Map<String, Object?> args) => {
  'id': id,
  'type': 'function',
  'function': {'name': name, 'arguments': jsonEncode(args)},
};

ModelCompleted _toolTurn(List<JsonObject> calls) => ModelCompleted(
  assistantMessage: {'role': 'assistant', 'content': null, 'tool_calls': calls},
  finishReason: 'tool_calls',
  usage: const {'total_tokens': 12},
);

ModelCompleted _previousMonth(String id) => _toolTurn([
  _toolCall(id, ReportAgentTools.name, const {'month': 'previous_month'}),
]);

ModelCompleted _textTurn(String text) => ModelCompleted(
  assistantMessage: {'role': 'assistant', 'content': text},
  finishReason: 'stop',
  usage: const {'total_tokens': 10},
);

class _ScriptedGateway implements ModelGateway {
  _ScriptedGateway(this.responses);
  final List<ModelEvent> responses;
  final requests = <ModelRequest>[];

  Map<String, JsonObject> toolResultsInRequest(int index) => {
    for (final msg in requests[index].messages)
      if (msg['role'] == 'tool')
        msg['tool_call_id']! as String: (jsonDecode(
          msg['content']! as String,
        ) as Map).cast<String, Object?>(),
  };

  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    requests.add(request);
    yield responses[requests.length - 1];
  }
}

class _ForbiddenSummaryGateway implements ModelGateway {
  int calls = 0;

  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    calls++;
    throw StateError('AI report summary must never run automatically');
  }
}

AgentRun _newRun({
  String id = 'run_m4',
  String prompt = '总结一下上个月',
  List<JsonObject>? extraHistory,
}) => AgentRun(
  id: id,
  sessionId: 'sess_m4',
  inputId: 'in_$id',
  profile: ModelProfile(model: 'fixture', product: ProviderKind.kimiCode),
  history: [
    ...?extraHistory,
    {'role': 'user', 'content': prompt},
  ],
);

void main() {
  late Directory dir;
  late File dbFile;
  late AppDatabase db;
  late SqliteAgentRunStore runs;
  late SqliteWorkspaceCommandStore workspace;
  late DateTime now;

  setUp(() async {
    now = DateTime.utc(2027, 1, 3, 2); // 2027-01-03 10:00 Asia/Shanghai
    dir = await Directory.systemTemp.createTemp('monthly-report-agent-');
    dbFile = File('${dir.path}/workspace.sqlite');
    db = AppDatabase.background(dbFile);
    runs = SqliteAgentRunStore(db);
    workspace = SqliteWorkspaceCommandStore(
      db,
      clock: () => DateTime.utc(2026, 12, 10, 2),
    );
    await workspace.execute(
      WorkspaceCommand(
        operationId: 'seed_december',
        actions: [
          WorkspaceMutation(
            actionId: 'a1',
            kind: WorkspaceEntityKind.todo,
            entityId: 'dec_done',
            mutation: WorkspaceMutationKind.create,
            patch: const {
              'title': '完成12月结算',
              'status': 'done',
              'due_at': '2026-12-18T10:00:00Z',
              'completed_at': '2026-12-18T08:00:00Z',
            },
          ),
          WorkspaceMutation(
            actionId: 'a2',
            kind: WorkspaceEntityKind.todo,
            entityId: 'dec_carry',
            mutation: WorkspaceMutationKind.create,
            patch: const {
              'title': '跨年合同归档',
              'status': 'pending',
              'due_at': '2026-12-28T10:00:00Z',
            },
          ),
        ],
      ),
    );
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('「总结一下上个月」经 Agent 月报工具返回真实本地进度和链接，失败可重试且零 AI 小结请求', () async {
    // LocalRecallTool hands "总结一下上个月" to the Agent model loop (not local recall).
    final routed = LocalRecallTool.route('总结一下上个月', DateTime(2027, 1, 3));
    expect(routed.intent, RecallIntent.monthlyReview);
    expect(routed.local, isFalse);

    var failFirstOpen = true;
    final executor = SqliteAgentToolExecutor(
      db,
      clock: () => now,
      deviceTimezone: () async => 'Asia/Shanghai',
      beforeReportOpen: () async {
        if (failFirstOpen) {
          failFirstOpen = false;
          throw const ReportArchiveFailure('transient_io');
        }
      },
    );
    final gateway = _ScriptedGateway([
      _previousMonth('c1'),
      _previousMonth('c2'),
      _textTurn('2026年12月完成 1 项，结转 1 项，可打开月报查看详情。'),
    ]);
    final runner = AgentRunner(
      gateway: gateway,
      store: runs,
      tools: executor,
      maxCorrections: 2,
    );

    // First attempt fails recoverably: never claims completion, 0 reports persisted.
    final failed = await runner.start(_newRun(), apiKey: _apiKey);
    expect(failed.status, AgentRunStatus.failed);
    expect(await SqliteReportStore(db).list(), isEmpty);

    // Retry succeeds, commits the canonical 2026-12 archive, and emits link + UI card.
    final succeeded = await runner.retry(
      failed.id,
      expectedRevision: failed.revision,
      apiKey: _apiKey,
    );
    expect(succeeded.status, AgentRunStatus.succeeded);
    final toolResult = gateway.toolResultsInRequest(2)['c2']!;
    expect(toolResult['status'], 'completed');
    expect(toolResult['target_month'], '2026-12');
    expect(toolResult['period_state'], 'finalized');
    expect(toolResult['summary_status'], 'snapshotReady');
    expect(toolResult['ai_summary_requested'], isFalse);
    final saved = (await SqliteReportStore(db).list()).single;
    expect(toolResult['report_id'], saved.id);
    expect(toolResult['route'], AppRoutes.report(saved.id));
    expect(saved.summary, isNull);
    expect((toolResult['metrics']! as Map)['completed'], 1);
    expect((toolResult['metrics']! as Map)['carried'], 1);

    final entries = reportEntriesFromHistory(succeeded.history, 0);
    expect(entries, hasLength(1));
    expect(entries.single.reportId, saved.id);
    expect(entries.single.targetMonth, '2026-12');
  });

  test(
    '遵守权限与作用域：askAll 需确认或可拒绝，已定稿月报只读返回，RecordToolScope 及非法/未来月份受控处理',
    () async {
      final prefs = SqliteAppPreferencesStore(db);
      final p0 = await prefs.loadOrCreate();
      await prefs.update({
        'permission': AiWritePermission.askAll.name,
      }, expectedVersion: p0.version);

      final executor = SqliteAgentToolExecutor(
        db,
        clock: () => now,
        deviceTimezone: () async => 'Asia/Shanghai',
      );

      // 1. Under askAll, creating an unarchived monthly report pauses for confirmation.
      final rejectGateway = _ScriptedGateway([
        _toolTurn([
          _toolCall('r1', ReportAgentTools.name, const {'month': '2026-12'}),
        ]),
        _textTurn('已按你的决定取消创建月报。'),
      ]);
      final rejectRunner = AgentRunner(
        gateway: rejectGateway,
        store: runs,
        tools: executor,
      );
      final waiting = await rejectRunner.start(
        _newRun(id: 'run_reject'),
        apiKey: _apiKey,
      );
      expect(waiting.status, AgentRunStatus.awaitingConfirmation);
      expect(await SqliteReportStore(db).list(), isEmpty);

      // Rejecting leaves 0 reports and records user_rejected.
      final rejected = await rejectRunner.resume(
        waiting.id,
        apiKey: _apiKey,
        approval: AgentApproval(
          runRevision: waiting.revision,
          proposalId: waiting.proposal!['id']! as String,
          digest: waiting.proposal!['digest']! as String,
          reject: true,
        ),
      );
      expect(rejected.status, AgentRunStatus.succeeded);
      expect(
        rejectGateway.toolResultsInRequest(1)['r1']!['reason'],
        'user_rejected',
      );
      expect(await SqliteReportStore(db).list(), isEmpty);

      // 2. Approving under askAll commits the archive; subsequent read of the
      //    already-finalized archive requires no second write confirmation.
      final approveGateway = _ScriptedGateway([
        _toolTurn([
          _toolCall('a1', ReportAgentTools.name, const {'month': '2026-12'}),
        ]),
        _textTurn('已生成 2026 年 12 月月报。'),
      ]);
      final approveRunner = AgentRunner(
        gateway: approveGateway,
        store: runs,
        tools: executor,
      );
      final waitingApprove = await approveRunner.start(
        _newRun(id: 'run_approve'),
        apiKey: _apiKey,
      );
      expect(waitingApprove.status, AgentRunStatus.awaitingConfirmation);
      final approved = await approveRunner.resume(
        waitingApprove.id,
        apiKey: _apiKey,
        approval: AgentApproval(
          runRevision: waitingApprove.revision,
          proposalId: waitingApprove.proposal!['id']! as String,
          digest: waitingApprove.proposal!['digest']! as String,
          reject: false,
        ),
      );
      expect(approved.status, AgentRunStatus.succeeded);
      expect(await SqliteReportStore(db).list(), hasLength(1));

      // Second query on already-finalized 2026-12 returns immediately even under askAll.
      final readGateway = _ScriptedGateway([
        _toolTurn([
          _toolCall('q1', ReportAgentTools.name, const {'month': '2026-12'}),
        ]),
        _textTurn('已打开现有 2026 年 12 月月报。'),
      ]);
      final readRun = await AgentRunner(
        gateway: readGateway,
        store: runs,
        tools: executor,
      ).start(_newRun(id: 'run_readonly'), apiKey: _apiKey);
      expect(readRun.status, AgentRunStatus.succeeded);
      expect(await SqliteReportStore(db).list(), hasLength(1));

      // 3. Future month returns structured future_period error without writing.
      final futureGateway = _ScriptedGateway([
        _toolTurn([
          _toolCall('f1', ReportAgentTools.name, const {'month': '2027-05'}),
        ]),
        _textTurn('2027 年 5 月尚未开始。'),
      ]);
      final futureRun = await AgentRunner(
        gateway: futureGateway,
        store: runs,
        tools: executor,
      ).start(_newRun(id: 'run_future'), apiKey: _apiKey);
      expect(futureRun.status, AgentRunStatus.succeeded);
      expect(
        futureGateway.toolResultsInRequest(1)['f1']!['error'],
        'future_period',
      );
      expect(await SqliteReportStore(db).list(), hasLength(1));

      // 4. RecordToolScope blocks report_monthly when a single todo record is selected.
      final scopedGateway = _ScriptedGateway([
        _toolTurn([
          _toolCall('s1', ReportAgentTools.name, const {'month': '2026-12'}),
        ]),
      ]);
      final scopedRun =
          await AgentRunner(
            gateway: scopedGateway,
            store: runs,
            tools: executor,
          ).start(
            _newRun(
              id: 'run_scoped',
              extraHistory: [recordContext((id: 'dec_carry', tableId: null))],
            ),
            apiKey: _apiKey,
          );
      expect(scopedRun.status, AgentRunStatus.failed);
      expect(scopedRun.failureCode, 'agent_invalid');
    },
  );

  _ScriptedGateway quickReport() =>
      _ScriptedGateway([_previousMonth('qa1'), _textTurn('上个月完成 1 项，结转 1 项。')]);

  test('快问读取设备时区期间主应用定稿，提案复用已提交的月报', () async {
    final peer = AppDatabase.background(dbFile);
    addTearDown(peer.close);
    final gateway = quickReport();
    ReportDocument? published;
    final runner = AgentRunner(
      gateway: gateway,
      store: SqliteAgentRunStore(peer),
      tools: SqliteAgentToolExecutor(
        peer,
        clock: () => now,
        deviceTimezone: () async {
          published = await SqlitePeriodReports(db).open(
            ReportPeriodKind.monthly,
            now: now,
            timezone: 'Asia/Shanghai',
            previous: true,
          );
          return 'Asia/Shanghai';
        },
      ),
    );
    final run = await runner.start(_newRun(), apiKey: _apiKey);
    expect(run.status, AgentRunStatus.succeeded);
    expect(published, isNotNull);
    expect(gateway.toolResultsInRequest(1)['qa1']!['report_id'], published!.id);
    expect(
      (await SqliteReportStore(db).list()).single.revision,
      published!.revision,
    );
  });

  testWidgets('双入口并发与快问跳转：快问「总结一下上个月」与主应用同时打开指向同一份报告，零额外 AI 小结请求', (
    tester,
  ) async {
    final (mainDoc, entries, summarySpy) = (await tester.runAsync(() async {
      final peerDb = AppDatabase.background(dbFile);
      addTearDown(peerDb.close);

      final summarySpy = _ForbiddenSummaryGateway();
      final mainSettings = ModelSettingsService(db, FakeKeyVault(), summarySpy);
      final mainService = ReportGenerationService(
        db,
        mainSettings,
        gateway: summarySpy,
        clock: () => now,
        deviceTimezone: () async => 'Asia/Shanghai',
      );

      final assistExecutor = SqliteAgentToolExecutor(
        peerDb,
        clock: () => now,
        deviceTimezone: () async => 'Asia/Shanghai',
      );
      final assistRunner = AgentRunner(
        gateway: quickReport(),
        store: SqliteAgentRunStore(peerDb),
        tools: assistExecutor,
      );

      // Concurrent execution across Quick Assist connection and Main App connection.
      final results = await Future.wait<Object>([
        assistRunner.start(_newRun(id: 'assist_run'), apiKey: _apiKey),
        mainService.generate(
          kind: ReportPeriodKind.monthly,
          date: DateTime.utc(2026, 12, 1),
          timezone: 'Asia/Shanghai',
        ),
      ]);
      final assistRun = results[0] as AgentRun;
      final mainDoc = results[1] as ReportDocument;
      expect(assistRun.status, AgentRunStatus.succeeded);

      // Only one canonical report row exists across both connections, zero summary calls.
      final allReports = await SqliteReportStore(db).list();
      expect(allReports, hasLength(1));
      expect(allReports.single.id, mainDoc.id);
      expect(summarySpy.calls, 0);

      final turn = LocalChatTurn(
        inputId: assistRun.inputId,
        sessionId: assistRun.sessionId,
        content: '总结一下上个月',
        position: 0,
        historyStart: 0,
        createdAt: now,
        agentEnabled: true,
        run: assistRun,
      );
      final entries = reportEntriesFromTurn(turn);
      expect(entries.single.reportId, mainDoc.id);

      return (mainDoc, entries, summarySpy);
    }))!;
    // In Quick Assist (no GoRouter), tapping the report result card forwards
    // the exact report route through AppNavigationRequests.
    final nav = AppNavigationRequests();
    final forwarded = <String>[];
    nav.attach(forwarded.add);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appNavigationRequestsProvider.overrideWithValue(nav),
          productionReportListProvider.overrideWith(
            (ref) => Stream.value([mainDoc]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          locale: const Locale('zh'),
          localizationsDelegates: appLocalizationDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: AgentReportResults(entries: entries)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('result-report-${mainDoc.id}')));
    await tester.pumpAndSettle();
    expect(forwarded, [AppRoutes.report(mainDoc.id)]);
    expect(summarySpy.calls, 0);
  });
}
