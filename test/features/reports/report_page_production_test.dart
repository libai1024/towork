import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart' show NativeDatabase;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/notification_coordinator.dart';
import 'package:towork/app/notification_provider.dart';
import 'package:towork/app/providers.dart'
    show categoryListProvider, todoListProvider;
import 'package:towork/app/report_generation.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/app/model_transmission.dart';
import 'package:towork/data/jobs/local_job_store.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/core/ai/brand_logos.dart';
import 'package:towork/core/widgets/app_button.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/features/reports/report_detail_page.dart';
import 'package:towork/features/reports/report_production.dart';
import 'package:towork/features/reports/reports_page.dart';
import 'package:towork/features/reports/widgets/production_reports_view.dart';
import 'package:towork/features/reports/widgets/production_report_summary.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

import '../../support/free/fake_model_gateway.dart';
import '../../support/free/fake_notifications.dart';

/// 只在 summarize 时被调用的假网关：返回固定文本，可注入一次失败。
class _ScriptedSummaryGateway implements ModelGateway {
  _ScriptedSummaryGateway(this.text);
  final String text;
  int calls = 0;
  bool failNext = false;
  Completer<void>? waitForReply;
  ModelRequest? lastRequest;

  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    calls++;
    lastRequest = request;
    if (waitForReply case final pending?) await pending.future;
    if (failNext) {
      failNext = false;
      throw const ModelFailure(ModelFailureCode.network);
    }
    yield ModelCompleted(
      assistantMessage: {'role': 'assistant', 'content': text},
      finishReason: 'stop',
    );
  }
}

class _Harness {
  _Harness({
    required this.directory,
    required this.db,
    required this.session,
    required this.settings,
    required this.service,
    required this.gateway,
  });

  final Directory directory;
  final AppDatabase db;
  final LocalWorkspaceSession session;
  final ModelSettingsService settings;
  final ReportGenerationService service;
  final _ScriptedSummaryGateway gateway;
  ProviderContainer? container;
}

/// 真库 + 真 session + 真生成服务（仅总结网关为假）。
/// 报告周期固定在 2026-09-21～09-27（Asia/Shanghai）那一周，
/// 造数时钟固定在 2026-09-22，保证待办落在周期内。
Future<_Harness> _createHarness(
  WidgetTester tester, {
  bool seedTodos = false,
}) async {
  // Real IO (file creation) needs the real zone; everything the widget tree
  // will await must be created in the FakeAsync zone so its futures settle
  // under pump(). The sync NativeDatabase executor makes drift usable here.
  final directory = (await tester.runAsync(
    () => Directory.systemTemp.createTemp('towork-report-page-'),
  ))!;
  final db = AppDatabase(NativeDatabase(File('${directory.path}/db.sqlite')));
  final gateway = _ScriptedSummaryGateway('进展：完成一项。\n待改进：一项未完成。\n关注：保持节奏。');
  final settings = ModelSettingsService(
    db,
    FakeKeyVault(),
    createPlatformModelGateway(),
  );
  await settings.save(
    profile: ModelProfile(
      model: 'report-fixture',
      product: ProviderKind.kimiCode,
    ),
    expectedVersion: 0,
    newKey: 'synthetic-report-key',
  );
  final store = SqliteWorkspaceCommandStore(
    db,
    clock: () => DateTime.utc(2026, 9, 22),
  );
  if (seedTodos) {
    await store.execute(
      WorkspaceCommand(
        operationId: 'seed_reports_page',
        actions: [
          WorkspaceMutation(
            actionId: 'category',
            kind: WorkspaceEntityKind.category,
            entityId: 'catwork',
            mutation: WorkspaceMutationKind.create,
            patch: const {
              'name': '工作',
              'color_value': 0xff3366cc,
              'icon_key': 'briefcase',
            },
          ),
          WorkspaceMutation(
            actionId: 'unused_category',
            kind: WorkspaceEntityKind.category,
            entityId: 'unused',
            mutation: WorkspaceMutationKind.create,
            patch: const {
              'name': '未使用的私人分类',
              'color_value': 0xff3366cc,
              'icon_key': 'briefcase',
            },
          ),
          // 周内创建、周内完成。
          WorkspaceMutation(
            actionId: 'done_in',
            kind: WorkspaceEntityKind.todo,
            entityId: 'done_in',
            mutation: WorkspaceMutationKind.create,
            patch: {
              'title': '周内完成',
              'due_at': '2026-09-24T10:00:00Z',
              'category_id': 'catwork',
              'status': 'done',
              'completed_at': DateTime.utc(2026, 9, 23, 10).toIso8601String(),
            },
          ),
          // 周内创建、期末仍未完成。
          WorkspaceMutation(
            actionId: 'open_new',
            kind: WorkspaceEntityKind.todo,
            entityId: 'open_new',
            mutation: WorkspaceMutationKind.create,
            patch: const {'title': '周内未完成', 'due_at': '2026-09-26T10:00:00Z'},
          ),
        ],
      ),
    );
  }
  final session = LocalWorkspaceSession(store, await store.load());
  final service = ReportGenerationService(
    db,
    settings,
    gateway: gateway,
    deviceTimezone: () async => 'Asia/Shanghai',
    clock: () => DateTime.utc(2026, 9, 25, 3),
  );
  return _Harness(
    directory: directory,
    db: db,
    session: session,
    settings: settings,
    service: service,
    gateway: gateway,
  );
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  _Harness harness, {
  String initialLocation = '/reports',
  Locale locale = const Locale('zh'),
  bool dark = false,
  Future<List<ReportDocument>> Function(Ref ref)? listOverride,
  Future<ReportGenerationService?> Function(Ref ref)? serviceOverride,
  ModelAccountsSnapshot? accounts,
}) async {
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/reports',
        builder: (_, _) => const ReportsPage(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, s) =>
                ReportDetailPage(reportId: s.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: SizedBox()),
      ),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer(
    overrides: [
      localDatabaseProvider.overrideWith((ref) async => harness.db),
      notificationServiceProvider.overrideWithValue(FakeNotifications()),
      modelSettingsServiceProvider.overrideWith(
        (ref) async => harness.settings,
      ),
      localWorkspaceSessionProvider.overrideWith((ref) => harness.session),
      reportGenerationProvider.overrideWith(
        serviceOverride ?? (ref) async => harness.service,
      ),
      if (accounts != null)
        modelAccountsProvider.overrideWith((ref) => Stream.value(accounts)),
      if (listOverride != null)
        productionReportListProvider.overrideWith(
          (ref) => Stream.fromFuture(listOverride(ref)),
        ),
    ],
  );
  harness.container = container;
  // 与生产装配一致：登记两个投影的所有权。
  container.read(todoListProvider);
  container.read(categoryListProvider);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: dark ? AppTheme.dark : AppTheme.light,
        routerConfig: router,
        locale: locale,
        localizationsDelegates: appLocalizationDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return container;
}

Future<void> _goBackToList(WidgetTester tester) async {
  // 列表页在路由栈下方保活，也带「返回」语义；取栈顶详情页的那一个。
  await tester.tap(find.bySemanticsLabel('返回').last);
  await tester.pump();
  await tester.pumpAndSettle();
}

/// 详情页在栈顶时的定向 finder：排除列表卡片在栈下的同名文案。
Finder _inDetail(Finder finder) => find.descendant(
  of: find.byKey(const ValueKey('production-report-detail')),
  matching: finder,
);

/// 详情内容较长且列表懒加载：逐步拖动主滚动直到目标恰好可见。
/// 目标出现多个实例时（海报与正文同名文案），取最后一个。
Future<void> _scrollDetailTo(WidgetTester tester, Finder finder) async {
  final scrollable = find
      .descendant(
        of: find.byKey(const ValueKey('production-report-detail')),
        matching: find.byType(Scrollable),
      )
      .first;
  for (var i = 0; i < 40 && finder.evaluate().length != 1; i++) {
    await tester.drag(scrollable, const Offset(0, -320));
    await tester.pumpAndSettle();
  }
  if (finder.evaluate().isNotEmpty) {
    await tester.ensureVisible(finder.last);
    await tester.pumpAndSettle();
  }
  expect(finder.evaluate(), isNotEmpty);
}

Future<ProviderContainer> _openSummary(
  WidgetTester tester,
  _Harness harness, {
  Future<ReportGenerationService?> Function(Ref ref)? serviceOverride,
  ModelAccountsSnapshot? accounts,
}) async {
  final doc = await harness.service.generate(
    kind: ReportPeriodKind.weekly,
    timezone: 'Asia/Shanghai',
  );
  final container = await _pump(
    tester,
    harness,
    initialLocation: '/reports/${doc.id}',
    serviceOverride: serviceOverride,
    accounts: accounts,
  );
  await _scrollDetailTo(tester, find.text('生成总结'));
  await tester.ensureVisible(find.text('生成总结').last);
  await tester.pump();
  return container;
}

void _reportTest(
  String name,
  Future<void> Function(WidgetTester, _Harness) run, {
  bool seedTodos = false,
}) {
  testWidgets(name, (tester) async {
    final harness = await _createHarness(tester, seedTodos: seedTodos);
    try {
      await run(tester, harness);
    } finally {
      // Release both subscriptions in the same fake clock used for listening.
      await tester.pumpWidget(const SizedBox.shrink());
      harness.container?.dispose();
      final cleanup = harness.session.dispose().then((_) => harness.db.close());
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 16));
      await cleanup;
      await tester.runAsync(() => harness.directory.delete(recursive: true));
    }
  });
}

void main() {
  _reportTest('B2 上周、上月和历史月份可直接选择，未来禁选', (tester, harness) async {
    await _pump(tester, harness);
    await tester.tap(find.byTooltip('生成报告'));
    await tester.pumpAndSettle();
    expect(find.text('上周'), findsOneWidget);
    expect(find.text('上月'), findsOneWidget);
    await tester.tap(find.text('选择月份'));
    await tester.pumpAndSettle();
    expect(find.text('2026年'), findsOneWidget);
    final future = find.byKey(const ValueKey('report-month-2026-10'));
    expect(tester.widget<AppButton>(future).enabled, isFalse);
    await tester.tap(find.byKey(const ValueKey('report-previous-year')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('report-month-2025-5')));
    await tester.pumpAndSettle();
    expect(find.textContaining('2025年5月'), findsWidgets);
    expect(find.textContaining('已定稿'), findsWidgets);
    expect(harness.gateway.calls, 0);
  });

  _reportTest('从历史版本切回定稿，旧版只读，未发起总结', (tester, harness) async {
    final original = await harness.service.generate(
      kind: ReportPeriodKind.monthly,
      previous: true,
    );
    await _pump(tester, harness, initialLocation: '/reports/${original.id}');
    await tester.pumpAndSettle();
    final revise = find.text('生成新版本');
    await tester.tap(revise);
    await tester.pumpAndSettle();
    expect(find.text('生成新版本？'), findsOneWidget);
    await tester.tap(revise.last);
    await tester.pumpAndSettle();
    expect(
      (await SqliteReportStore(harness.db).read(original.id))!.revision,
      2,
    );
    for (final version in [1, 2]) {
      await tester.tap(find.text('切换版本'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('第 $version 版').last);
      await tester.pumpAndSettle();
      expect(revise, version == 1 ? findsNothing : findsOneWidget);
    }
    expect(harness.gateway.calls, 0);
  });

  _reportTest('直达草稿重新读取待办，取消放弃时原待办和修订不变', (tester, harness) async {
    final original = await harness.service.generate(
      kind: ReportPeriodKind.monthly,
    );
    await harness.session.execute(
      WorkspaceCommand(
        operationId: 'add_after_report',
        actions: [
          WorkspaceMutation(
            actionId: 'new',
            kind: WorkspaceEntityKind.todo,
            entityId: 'due',
            mutation: WorkspaceMutationKind.create,
            patch: const {'title': '九月待办', 'due_at': '2026-09-23T06:00:00Z'},
          ),
        ],
      ),
    );
    await _pump(tester, harness, initialLocation: '/reports/${original.id}');
    await tester.pumpAndSettle();
    final drop = find.text('放弃');
    await _scrollDetailTo(tester, drop);
    await tester.tap(drop);
    await tester.pumpAndSettle();
    expect(find.text('放弃这项待办？'), findsOneWidget);
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();
    final saved = await SqliteReportStore(harness.db).read(original.id);
    expect(saved!.metrics.overdueAtEnd, 1);
    expect(saved.revision, original.revision);
    expect(
      (await harness.session.store.load()).todos.single.data['status'],
      'pending',
    );
    expect(harness.gateway.calls, 0);
  });

  for (final language in ['zh', 'ja', 'en']) {
    for (final dark in [false, true]) {
      _reportTest('月报大字版和按周明细 $language dark=$dark', (tester, harness) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        addTearDown(tester.view.reset);
        addTearDown(() async {
          await appLocalizationDelegates.first.load(const Locale('zh'));
        });
        final original = await harness.service.generate(
          kind: ReportPeriodKind.monthly,
          previous: true,
        );
        await harness.service.revise(original, 'revision_fixture');
        await _pump(
          tester,
          harness,
          initialLocation: '/reports/${original.id}',
          locale: Locale(language),
          dark: dark,
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining(strings.reportRevisionNumber(2)),
          findsWidgets,
        );
        for (final label in [
          strings.reportMonthlyRoutines,
          strings.reportWeekBreakdown,
          strings.byCategory,
          strings.copyMarkdown,
        ]) {
          await _scrollDetailTo(tester, find.text(label));
          expect(tester.takeException(), isNull);
        }
        expect(harness.gateway.calls, 0);
      });
    }
  }

  _reportTest('打开报告后离开，再收到总结时自动刷新列表', (tester, harness) async {
    final pending = harness.gateway.waitForReply = Completer<void>();
    final container = await _openSummary(tester, harness);
    await tester.tap(find.text('生成总结').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(harness.gateway.calls, 1);
    await _goBackToList(tester);
    expect(find.text('生成中'), findsOneWidget);
    pending.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('已总结'), findsOneWidget);
    expect(
      container.read(productionReportListProvider).value!.single.summary,
      harness.gateway.text,
    );
  });

  _reportTest('跨页返回仍能停止总结，取消保留快照，迟到结果不覆盖后续重试', (tester, harness) async {
    final late = harness.gateway.waitForReply = Completer<void>();
    final scope = await _openSummary(tester, harness);
    final original = scope.read(productionReportListProvider).value!.single;
    await tester.tap(find.text('生成总结').last);
    await tester.pumpAndSettle();
    await _goBackToList(tester);
    final spoken = tester
        .getSemantics(find.bySemanticsLabel(RegExp('生成中')).first)
        .label;
    expect('生成中'.allMatches(spoken), hasLength(1));
    expect(spoken, contains('期末结转'));
    await tester.tap(find.text('生成中'));
    await tester.pumpAndSettle();
    final stop = find.byKey(const ValueKey('report-summary-stop'));
    await _scrollDetailTo(tester, stop);
    await tester.ensureVisible(stop);
    expect(harness.gateway.calls, 1);
    expect(tester.getSemantics(stop).label, '停止生成');
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(find.text('生成总结'), findsOneWidget);
    expect(find.text('总结生成失败，可重试'), findsNothing);
    final retained = scope.read(productionReportListProvider).value!.single;
    expect(retained.snapshotId, original.snapshotId);
    expect(retained.status, ReportDocumentStatus.snapshotReady);
    expect(retained.updatedAt, original.updatedAt);
    harness.gateway.waitForReply = null;
    await tester.tap(find.text('生成总结'));
    await tester.pumpAndSettle();
    final saved = scope.read(productionReportListProvider).value!.single;
    expect(saved.summary, harness.gateway.text);
    expect(harness.gateway.calls, 2);
    // A transport is allowed to finish after cancellation, even with an error.
    harness.gateway.failNext = true;
    late.complete();
    await tester.pumpAndSettle();
    final current = scope.read(productionReportListProvider).value!.single;
    expect(current.updatedAt, saved.updatedAt);
    expect(current.status, ReportDocumentStatus.summaryReady);
    expect(tester.takeException(), isNull);
  });

  _reportTest('等待服务时立即显示忙碌，退出后不会再请求模型', (tester, harness) async {
    final pending = Completer<ReportGenerationService?>();
    await _openSummary(tester, harness, serviceOverride: (_) => pending.future);
    final button = find.widgetWithText(AppButton, '生成总结').last;
    final press = tester.widget<AppButton>(button).onPressed!;
    press();
    press();
    await tester.pump();
    expect(tester.widget<AppButton>(button).loading, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    pending.complete(harness.service);
    await tester.pumpAndSettle();
    expect(harness.gateway.calls, 0);
    expect(tester.takeException(), isNull);
  });

  _reportTest('总结服务暂不可用时有提示，点同一按钮可以重试', (tester, harness) async {
    var available = false;
    await _openSummary(
      tester,
      harness,
      serviceOverride: (_) async {
        if (!available) throw StateError('private details');
        return harness.service;
      },
    );
    await tester.tap(find.text('生成总结').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('报告服务不可用'), findsOneWidget);
    expect(find.textContaining('private details'), findsNothing);
    expect(harness.gateway.calls, 0);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
    available = true;
    await tester.tap(find.text('生成总结').last);
    await tester.pumpAndSettle();
    expect(harness.gateway.calls, 1);
    expect(
      _inDetail(find.byKey(const ValueKey('report-summary'))),
      findsOneWidget,
    );
  });

  Future<ModelAccountsSnapshot> customAccount(_Harness harness) async {
    final profile = ModelProfile(
      product: ProviderKind.custom,
      model: 'reasoner-01',
      baseUrl: 'https://example.invalid/v1',
    );
    final settings = await harness.settings.save(
      profile: profile,
      expectedVersion: 1,
      newKey: 'synthetic-account-key',
    );
    final account = ModelAccount(
      id: 'trial',
      profile: profile,
      credentialRef: settings.configuration.credentialRef,
      display: ModelDisplay(name: '设计组', icons: {'reasoner-01': 'claude'}),
    );
    return ModelAccountsSnapshot(
      configuration: settings.configuration,
      accounts: [account],
      activeId: account.id,
    );
  }

  _reportTest('总结使用当前自定义连接的名称和图标，只发送所需统计', (tester, harness) async {
    final accounts = await customAccount(harness);
    await _openSummary(tester, harness, accounts: accounts);
    expect(find.text('设计组 / reasoner-01'), findsOneWidget);
    expect(
      tester.widget<BrandLogo>(_inDetail(find.byType(BrandLogo)).first).brand,
      AiBrand.claude,
    );
    expect(_inDetail(find.textContaining('不含待办和记录原文')), findsOneWidget);
    expect(_inDetail(find.textContaining('可能消耗额度')), findsOneWidget);
    expect(harness.gateway.calls, 0);
    final pending = harness.gateway.waitForReply = Completer<void>();
    final button = find.text('生成总结').last;
    final before = tester.getCenter(button).dy;
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('设计组 / reasoner-01'), findsOneWidget);
    expect(tester.getCenter(find.text('停止生成')).dy, closeTo(before, 1));
    pending.complete();
    await tester.pumpAndSettle();
    final request = harness.gateway.lastRequest!;
    expect(request.profile.model, 'reasoner-01');
    final payload =
        jsonDecode(request.messages.last['content']! as String) as Map;
    expect(payload, isNot(contains('nickname')));
    final categories = payload['by_category'] as List;
    expect(
      categories,
      unorderedEquals([
        {'name': '工作', 'created': 1, 'completed': 1},
        {'name': '未分类', 'created': 1, 'completed': 0},
      ]),
    );
    for (final raw in categories) {
      expect(
        (raw as Map).keys,
        unorderedEquals(['name', 'created', 'completed']),
      );
    }
    expect(payload['created'], 2);
    expect(payload['completed'], 1);
    expect(payload.toString(), isNot(contains('周内完成')));
    expect(payload.toString(), isNot(contains('设计组')));
    expect(payload.toString(), isNot(contains('catwork')));
    expect(_inDetail(find.text('设计组 / reasoner-01')), findsNothing);
  }, seedTodos: true);

  _reportTest('其他窗口切换连接后，旧页面无法把总结误发给另一个模型', (tester, harness) async {
    final accounts = await customAccount(harness);
    await _openSummary(tester, harness, accounts: accounts);
    await harness.settings.save(
      profile: ModelProfile(
        product: ProviderKind.deepseek,
        model: 'deepseek-chat',
      ),
      expectedVersion: accounts.configuration.version,
      newKey: 'other-fixture-key',
    );
    await tester.tap(find.text('生成总结').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(harness.gateway.calls, 0);
    expect(find.textContaining('模型配置'), findsWidgets);
    await tester.pump(const Duration(seconds: 3));
  });

  _reportTest('无法识别时区时保留空态，修正后可重试', (tester, harness) async {
    var zone = 'unknown';
    final service = ReportGenerationService(
      harness.db,
      harness.settings,
      deviceTimezone: () async => zone,
      clock: () => DateTime.utc(2026, 11, 30, 23, 30),
    );
    await _pump(tester, harness, serviceOverride: (_) async => service);
    Future<void> generate() async {
      await tester.tap(find.byTooltip('生成报告'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('本月'));
      await tester.pumpAndSettle();
    }

    await generate();
    expect(find.textContaining('无法识别设备时区'), findsOneWidget);
    expect(find.text('还没有报告'), findsOneWidget);
    expect(await SqliteReportStore(harness.db).list(), isEmpty);
    await tester.pump(const Duration(seconds: 3));
    zone = 'Atlantic/Reykjavik';
    await generate();
    expect(find.textContaining('2026年11月'), findsWidgets);
    expect(find.textContaining('Atlantic/Reykjavik'), findsWidgets);
    expect(find.text('—'), findsWidgets);
  });

  _reportTest('生成本周周报：空态 → 卡片 → 详情；同周期重跑幂等', (tester, harness) async {
    final container = await _pump(tester, harness);

    // 空态保留现有风格，并给出两个生成入口。
    expect(find.text('还没有报告'), findsOneWidget);
    await tester.tap(find.byTooltip('生成报告'));
    await tester.pumpAndSettle();
    expect(find.text('本周'), findsOneWidget);
    expect(find.text('本月'), findsOneWidget);

    await tester.tap(find.text('本周'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 直接进入详情。
    expect(
      find.byKey(const ValueKey('production-report-detail')),
      findsOneWidget,
    );
    expect(find.textContaining('9月第4周'), findsWidgets);
    expect(find.textContaining('09/21–09/27'), findsWidgets);

    await _goBackToList(tester);

    // 列表出现卡片与「待总结」chip（详情页在栈下保活，断言限定列表内）。
    final listFinder = find.byKey(const ValueKey('production-report-list'));
    expect(listFinder, findsOneWidget);
    expect(
      find.descendant(of: listFinder, matching: find.text('9月第4周周报')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: listFinder, matching: find.text('09/21–09/27')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: listFinder, matching: find.text('待总结')),
      findsOneWidget,
    );
    final firstId = container
        .read(productionReportListProvider)
        .value!
        .single
        .id;

    // 同周期重跑幂等：仍是一份，且 id 不变。
    await tester.tap(find.byTooltip('生成报告'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本周'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey('production-report-detail')),
      findsOneWidget,
    );
    await _goBackToList(tester);
    final reports = container.read(productionReportListProvider).value!;
    expect(reports, hasLength(1));
    expect(reports.single.id, firstId);
  });

  for (final language in ['zh', 'ja', 'en']) {
    _reportTest('320 宽度双倍字号可读完报告与导出操作 $language', (tester, harness) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 620);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.reset);
      addTearDown(() async {
        await appLocalizationDelegates.first.load(const Locale('zh'));
      });
      final doc = await harness.service.generate(
        kind: ReportPeriodKind.weekly,
        timezone: 'Asia/Shanghai',
      );
      await _pump(
        tester,
        harness,
        locale: Locale(language),
        initialLocation: '/reports/${doc.id}',
      );
      await tester.pumpAndSettle();
      final action = find.text(strings.copyMarkdown);
      await _scrollDetailTo(tester, action);
      await tester.ensureVisible(action.last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final label in [
        strings.exportPosterPng,
        strings.exportMarkdown,
        strings.copyMarkdown,
      ]) {
        final para = tester.renderObject<RenderParagraph>(
          _inDetail(find.text(label)),
        );
        expect(para.didExceedMaxLines, isFalse, reason: label);
      }
      await tester.tap(find.bySemanticsLabel(strings.back).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final label in [
        productionNavTitle(doc),
        productionRangeLabel(doc),
      ]) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.text(label),
        );
        expect(paragraph.didExceedMaxLines, isFalse, reason: label);
      }
      final status = find.text(productionStatusChip(doc));
      expect(tester.getSize(status).height, greaterThan(22));
    }, seedTodos: true);
  }

  _reportTest('详情大数字与比率来自快照：两条待办 → 完成率 50%（1/2）', (tester, harness) async {
    await _pump(tester, harness);

    await tester.tap(find.byTooltip('生成报告'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本周'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 首屏：完成率值 + 分子分母 + 四张大数字（断言限定详情页；列表卡片在栈下保活）。
    expect(_inDetail(find.text('50%')), findsOneWidget);
    expect(_inDetail(find.text('到期完成率 1/2')), findsOneWidget);
    expect(_inDetail(find.text('2')), findsOneWidget, reason: '新增');
    expect(_inDetail(find.text('1')), findsNWidgets(3), reason: '完成、期末未完成与结转');
    expect(_inDetail(find.text('期末结转')), findsOneWidget);
    // 下方段落需滚动到可见后再断言（懒加载）。
    await _scrollDetailTo(tester, find.text('未分类'));
    // 分类名在分类区必有；海报预览是否懒加载视滚动位置而定。
    expect(_inDetail(find.text('工作')), findsWidgets);
    expect(_inDetail(find.text('创建 1 完成 1')), findsOneWidget);
    expect(_inDetail(find.text('未分类')), findsWidgets);
    await _scrollDetailTo(tester, find.text('上期无完成率'));
    expect(_inDetail(find.text('+1 项（上期 0 项）')), findsOneWidget);
    await _scrollDetailTo(tester, find.text('数据行 共 0 条'));
    expect(_inDetail(find.text('本期新增 0 条')), findsOneWidget);
    expect(_inDetail(find.textContaining('已冻结')), findsNothing);
  }, seedTodos: true);

  _reportTest('生成总结：主动触发后显示固定文本，且不重复调用模型', (tester, harness) async {
    await _pump(tester, harness);

    await tester.tap(find.byTooltip('生成报告'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本周'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await _scrollDetailTo(tester, find.text('生成总结'));
    expect(_inDetail(find.text('生成总结')), findsWidgets);
    await tester.tap(find.text('生成总结').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    final summary = find.byKey(const ValueKey('report-summary'));
    await _scrollDetailTo(tester, summary);
    expect(tester.widget<Text>(summary).data, contains('进展：完成一项'));
    expect(_inDetail(find.text('生成总结')), findsNothing);
    expect(harness.gateway.calls, 1);

    await _goBackToList(tester);
    final listFinder = find.byKey(const ValueKey('production-report-list'));
    expect(
      find.descendant(of: listFinder, matching: find.text('已总结')),
      findsOneWidget,
    );
  }, seedTodos: true);

  _reportTest('总结失败：toast 提示并给出重试入口，重试后成功', (tester, harness) async {
    harness.gateway.failNext = true;
    await _pump(tester, harness);

    await tester.tap(find.byTooltip('生成报告'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本周'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await _scrollDetailTo(tester, find.text('生成总结'));
    await tester.tap(find.text('生成总结').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // 失败提示 + 重试按钮（文档已标 failed）。
    expect(find.text('总结生成失败，可重试'), findsOneWidget);
    expect(_inDetail(find.text('重试总结')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ProductionReportSummary),
        matching: find.textContaining('总结生成失败，快照已保留'),
      ),
      findsOneWidget,
    );

    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.text('重试总结'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    final summary = find.byKey(const ValueKey('report-summary'));
    await _scrollDetailTo(tester, summary);
    expect(tester.widget<Text>(summary).data, contains('进展：完成一项'));
    expect(harness.gateway.calls, 2);
  }, seedTodos: true);

  testWidgets('演示模式回归：无本地工作区时仍是原演示列表', (tester) async {
    final router = GoRouter(
      initialLocation: '/reports',
      routes: [
        GoRoute(
          path: '/reports',
          builder: (_, _) => const ReportsPage(),
          routes: [
            GoRoute(
              path: ':id',
              builder: (_, s) =>
                  ReportDetailPage(reportId: s.pathParameters['id']!),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // 演示种子照常渲染，生产视图与生产入口不出现。
    expect(find.text('稳步前进的一周'), findsOneWidget);
    expect(find.byType(ProductionReportsView), findsNothing);
    expect(find.text('本周'), findsNothing);
    expect(find.byKey(const ValueKey('production-report-list')), findsNothing);
  });

  _reportTest('列表读取失败：错误态带重试，重试成功后恢复列表', (tester, harness) async {
    final doc = await harness.service.generate(
      kind: ReportPeriodKind.weekly,
      timezone: 'Asia/Shanghai',
    );
    var failNext = true;
    await _pump(
      tester,
      harness,
      listOverride: (ref) async {
        if (failNext) {
          failNext = false;
          throw Exception('模拟读取失败');
        }
        final stored = await SqliteReportStore(harness.db).read(doc.id);
        return [?stored];
      },
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // 明确错误态（区别于空态），已有数据不受影响的文案 + 重试入口。
    expect(find.text('报告读取失败'), findsOneWidget);
    expect(find.text('还没有报告'), findsNothing);
    expect(find.text('重试'), findsOneWidget);

    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('报告读取失败'), findsNothing);
    expect(find.textContaining('9月第4周'), findsWidgets);
  });

  _reportTest('详情读取失败：区别于不存在，可重试到正文', (tester, harness) async {
    final doc = await harness.service.generate(
      kind: ReportPeriodKind.weekly,
      timezone: 'Asia/Shanghai',
    );
    var failNext = true;
    await _pump(
      tester,
      harness,
      initialLocation: '/reports/${doc.id}',
      listOverride: (ref) async {
        if (failNext) {
          failNext = false;
          throw Exception('模拟读取失败');
        }
        final stored = await SqliteReportStore(harness.db).read(doc.id);
        return [?stored];
      },
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // 读取失败 ≠ 报告不存在：文案可区分，动作是重试而非返回列表。
    expect(find.text('报告读取失败'), findsOneWidget);
    expect(find.text('找不到这份报告'), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      find.byKey(const ValueKey('production-report-detail')),
      findsOneWidget,
    );
    expect(find.text('报告读取失败'), findsNothing);
  });

  _reportTest('详情报告不存在：提示返回列表，不误报读取失败', (tester, harness) async {
    await _pump(tester, harness, initialLocation: '/reports/r_missing');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('找不到这份报告'), findsOneWidget);
    expect(find.text('报告读取失败'), findsNothing);
    expect(find.text('返回列表'), findsOneWidget);
  });

  _reportTest('跨月回顾路由：消费有效通知任务并打开原定月份归档，错代次或撤权不误生成且不阻塞手动进入', (
    tester,
    harness,
  ) async {
    var now = DateTime.utc(2026, 8, 28, 2);
    final jobs = LocalJobStore(harness.db, clock: () => now, jitter: () => 0);
    final native = FakeNotifications();
    final prefsStore = SqliteAppPreferencesStore(harness.db);
    final initPrefs = await prefsStore.loadOrCreate();
    await prefsStore.update({
      'notify_due': false,
      'notify_morning': false,
      'notify_report': true,
    }, expectedVersion: initPrefs.version);
    final coordinator = NotificationCoordinator(
      jobs,
      native,
      onOpen: (_) {},
      clock: () => now,
      automatic: false,
      deviceTimezone: () async => 'Asia/Shanghai',
    );
    addTearDown(coordinator.dispose);
    await coordinator.refresh();

    // Pre-scheduling for 2026-09-01 (target_month 2026-08) creates 0 reports.
    expect(await SqliteReportStore(harness.db).list(), isEmpty);
    final rawPayload = native.notices.values.single.payload;
    final decoded = jsonDecode(rawPayload) as Map<String, Object?>;
    final jobId = decoded['job_id']! as String;
    final epoch = decoded['epoch']! as int;
    expect(decoded['target_month'], '2026-08');

    // Advance into October (delayed cross-month tap) and reconcile queue.
    now = DateTime.utc(2026, 10, 12, 2);
    await coordinator.refresh();
    expect(await SqliteReportStore(harness.db).list(), isEmpty);

    // 1. Wrong epoch on route is ignored: 0 reports generated, stays on list.
    await _pump(
      tester,
      harness,
      initialLocation: AppRoutes.monthlyReview(
        targetMonth: '2026-08',
        jobId: jobId,
        epoch: epoch + 99,
        timezone: 'Asia/Shanghai',
        noticeToken: 'bad_epoch',
      ),
    );
    await tester.pumpAndSettle();
    expect(await SqliteReportStore(harness.db).list(), isEmpty);
    expect(
      find.byKey(const ValueKey('production-report-detail')),
      findsNothing,
    );

    // 2. Valid delayed cross-month route opens 2026-08 report once with 0 AI summary calls.
    final container = await _pump(
      tester,
      harness,
      initialLocation: AppRoutes.monthlyReview(
        targetMonth: '2026-08',
        jobId: jobId,
        epoch: epoch,
        timezone: 'Asia/Shanghai',
        noticeToken: 'valid_aug',
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('production-report-detail')),
      findsOneWidget,
    );
    final savedReports = await SqliteReportStore(harness.db).list();
    expect(savedReports, hasLength(1));
    expect(
      productionNavTitle(savedReports.single),
      strings.monthlyReportProductionnavtitle(2026, 8),
    );
    expect(harness.gateway.calls, 0);

    // 3. Even after turning off report notifications, manual entry still works.
    final latestPrefs = await prefsStore.loadOrCreate();
    await prefsStore.update({
      'notify_report': false,
    }, expectedVersion: latestPrefs.version);
    final augAgain = await harness.service.generate(
      kind: ReportPeriodKind.monthly,
      date: DateTime.utc(2026, 8, 1),
      timezone: 'Asia/Shanghai',
    );
    expect(augAgain.id, savedReports.single.id);
    expect(container.read(productionReportListProvider).hasError, isFalse);
    expect(harness.gateway.calls, 0);
  });
}
