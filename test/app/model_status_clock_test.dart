import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/core/ai/quota_widgets.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/ai/quota.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/features/chat/widgets/sidebar_quota_strip.dart';
import 'package:towork/features/settings/model_accounts_page.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

import '../support/free/fake_model_gateway.dart';

void main() {
  late DateTime now;
  late FakeKimiConfigurationStore store;
  late ModelAccountService service;
  late String id;
  late ProviderContainer scope;

  Future<void> show(
    WidgetTester tester, {
    bool page = false,
    bool cooldown = false,
    bool cached = true,
    double drawerWidth = 300,
  }) async {
    now = DateTime.utc(2026, 12, 28, 7, 32, 10);
    store = FakeKimiConfigurationStore();
    service = ModelAccountService(
      ModelSettingsService(store, FakeKeyVault(), FakeKimiGateway()),
      store,
      clock: () => now,
    );
    id = (await service.save(
      profile: ModelProfile(
        product: ProviderKind.zhipuCoding,
        model: 'glm-5.3',
      ),
      newKey: 'local-fixture',
    )).active!.id;
    if (cached) {
      await store.recordQuota(
        id,
        QuotaSnapshot(
          fetchedAt: now,
          windows: [
            QuotaWindow(
              label: '5 小时',
              usedRatio: 1,
              resetAt: now.add(const Duration(seconds: 12)),
            ),
            QuotaWindow(
              label: '每周',
              usedRatio: .55,
              resetAt: now.add(const Duration(seconds: 70)),
            ),
            const QuotaWindow(
              label: '联网工具 每月',
              usedRatio: 1,
              resource: QuotaResource.webTools,
            ),
          ],
        ),
      );
    }
    if (cooldown) {
      await store.recordCooldown(
        id,
        until: now.add(const Duration(seconds: 6)),
        reason: '请求过于频繁',
      );
    }
    final snapshot = await service.load();
    scope = ProviderContainer(
      overrides: [
        workspaceNowProvider.overrideWithValue(() => now),
        liveModelAccountsProvider.overrideWithValue(snapshot),
        modelAccountServiceProvider.overrideWith((_) async => service),
      ],
    );
    addTearDown(scope.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          theme: AppTheme.light,
          home: page
              ? const ModelAccountsPage()
              : Scaffold(
                  body: SizedBox(
                    width: drawerWidth,
                    child: SidebarQuotaStrip(onNavigate: (_) {}),
                  ),
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> advance(WidgetTester tester, Duration elapsed) async {
    now = now.add(elapsed);
    await tester.pump(elapsed);
    await tester.pump();
    await tester.pump();
  }

  for (final page in [true, false]) {
    testWidgets('英文大字号时在窄${page ? "账户卡" : "侧栏"}仍可看到供应商和额度', (tester) async {
      final delegate = appLocalizationDelegates.first;
      await delegate.load(const Locale('en'));
      addTearDown(() async {
        await delegate.load(const Locale('zh'));
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 820);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2.2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await show(tester, page: page, drawerWidth: 230);
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(CompactQuotaWindows)).width,
        greaterThan(100),
      );
      expect(find.text('45%'), findsOneWidget);
    });
  }

  testWidgets('侧栏跨秒依次移除已重置的窗口，最后一个到期后停止计时', (tester) async {
    await show(tester);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('45%'), findsOneWidget);
    expect(find.text(strings.webToolsMonthly), findsNothing);
    expect(scope.exists(workspaceClockProvider), isTrue);
    await advance(tester, const Duration(milliseconds: 11999));
    expect(find.text('5h'), findsOneWidget);
    await advance(tester, const Duration(milliseconds: 1));
    expect(find.text('0%'), findsNothing);
    expect(find.text('5h'), findsNothing);
    expect(find.text('45%'), findsOneWidget);
    await advance(tester, const Duration(seconds: 38));
    await advance(tester, const Duration(seconds: 20));
    expect(find.byType(CompactQuotaWindows), findsNothing);
    expect(find.text(strings.quotaPeriodEnded), findsOneWidget);
    expect(scope.exists(workspaceClockProvider), isFalse);
    expect((await service.load()).active!.quota!.windows, hasLength(3));
  });

  testWidgets('没有将来重置时间的账户不需要每分钟重建', (tester) async {
    await show(tester, cached: false);
    expect(scope.exists(workspaceClockProvider), isFalse);
    expect(find.text('plan'), findsOneWidget);
  });

  testWidgets('应用从后台恢复时立即更新，时间更改不需要重新打开抽屉', (tester) async {
    await show(tester, cooldown: true);
    expect(find.textContaining('请求过于频繁'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    try {
      await tester.pump();
      now = now.add(const Duration(minutes: 5));
    } finally {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('请求过于频繁'), findsNothing);
    expect(find.text(strings.quotaPeriodEnded), findsOneWidget);
    expect(find.text('0%'), findsNothing);
  });

  testWidgets('账户页和已打开的菜单一起响应暂停、过期及新的额度观测', (tester) async {
    await show(tester, page: true, cooldown: true);
    await tester.tap(find.byTooltip(strings.moreActions));
    await tester.pumpAndSettle();
    expect(find.text(strings.resumeAccount), findsOneWidget);
    expect(find.text('5 小时'), findsOneWidget);
    expect(find.text(strings.webToolsMonthly), findsOneWidget);
    await advance(tester, const Duration(seconds: 6));
    expect(find.text(strings.resumeAccount), findsNothing);
    expect(find.text('5 小时'), findsOneWidget);
    await advance(tester, const Duration(seconds: 6));
    expect(find.text('5 小时'), findsNothing);
    expect(find.text('每周'), findsOneWidget);
    await store.recordQuota(
      id,
      QuotaSnapshot(
        fetchedAt: now,
        windows: const [QuotaWindow(label: '每日', usedRatio: .08)],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('每周'), findsNothing);
    expect(find.text('已用 8%'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('92%'), findsOneWidget);
    expect(find.text('45%'), findsNothing);
  });
}
