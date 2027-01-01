import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/ai/model_account_labels.dart';
import 'package:towork/core/ai/quota_widgets.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/ai/model_router.dart';
import 'package:towork/domain/ai/quota.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  final now = DateTime.utc(2026, 12, 28, 7, 30, 35);
  final expiry = now.add(const Duration(minutes: 15));

  ModelAccount account(List<QuotaWindow> windows, {double? balance}) =>
      ModelAccount(
        id: 'a',
        profile: ModelProfile(
          product: ProviderKind.kimiCode,
          model: 'kimi-for-coding',
        ),
        credentialRef: 'fixture',
        quota: QuotaSnapshot(
          fetchedAt: now,
          windows: windows,
          balance: balance,
        ),
      );
  final spent = QuotaWindow(label: '5 小时', usedRatio: 1, resetAt: now);
  final weekly = QuotaWindow(label: '每周', usedRatio: .2, resetAt: expiry);

  Future<void> locale(String language) async {
    await appLocalizationDelegates.first.load(Locale(language));
  }

  tearDown(() => locale('zh'));

  test('重置瞬间仅保留尚未到期的条目，全部到期后不再显示用尽警告', () {
    final row = account([spent, weekly]);
    final before = now.subtract(const Duration(milliseconds: 1));
    expect(quotaResetLabel(now, now), isNull);
    expect(quotaResetLabel(now, before), strings.resetsSoon);
    expect(accountNeedsAttention(row, before), isTrue);
    expect(accountStatusLabel(row, before), '5 小时剩余 0%');
    expect(accountStatusLabel(row, now), '每周剩余 80%');
    expect(accountNeedsAttention(row, now), isFalse);
    expect(accountStatusLabel(row, expiry), strings.quotaPeriodEnded);
    expect(accountNeedsAttention(row, expiry), isFalse);
    expect(row.quota!.windows, hasLength(2));
  });

  test('最后一点额度不显示为零，余额耗尽优先于窗口，独立工具不影响状态', () {
    final low = account([const QuotaWindow(label: '每周', usedRatio: .9998)]);
    expect(accountStatusLabel(low, now), '每周剩余 <1%');
    expect(accountNeedsAttention(low, now), isTrue);
    expect(quotaPercent(.9998), '>99');
    expect(quotaPercent(.99), '99');
    expect(quotaPercent(1), '100');
    final zero = account([weekly], balance: 0);
    expect(accountStatusLabel(zero, now), strings.balance('¥0.00'));
    expect(accountNeedsAttention(zero, expiry), isTrue);
    expect(balanceLabel(.0008, 'CNY'), isNot('¥0.00'));
    expect(balanceLabel(-.0008, 'CNY'), isNot('¥-0.00'));
    final tools = account([
      const QuotaWindow(
        label: '联网工具 每月',
        usedRatio: 1,
        resource: QuotaResource.webTools,
      ),
      weekly,
    ]);
    expect(accountNeedsAttention(tools, now), isFalse);
    expect(accountStatusLabel(tools, now), '每周剩余 80%');
    expect(accountStatusLabel(tools, expiry), strings.quotaPeriodEnded);
  });

  test('中英日冷却原因与时长跟随窗口语言，未知原因不显示原文', () async {
    final row = account([weekly]).copyWith(
      cooldownReason: ModelRouter.adviceFor(ModelFailureCode.rateLimited)!
          .reason,
      cooldownUntil: now.add(const Duration(hours: 1, minutes: 2)),
    );
    for (final (language, expected, reset) in [
      (
        'en',
        'Too many requests. Pause ends in 1 hour 2 minutes.',
        'Resets in 15 minutes',
      ),
      ('ja', 'リクエストが多すぎます。1時間2分後に一時停止を解除', '15分後にリセット'),
      ('zh', '请求过于频繁，1 小时 2 分钟后解除暂停', '15 分钟后重置'),
    ]) {
      await locale(language);
      expect(accountStatusLabel(row, now), expected);
      expect(quotaResetLabel(expiry, now), reset);
      expect(modelPauseReason('untrusted-server-text'), strings.unavailable);
      expect(modelPauseReason(null), strings.unavailable);
      expect(modelPauseReason('额度已用尽'), strings.quotaExhausted);
      expect(modelPauseReason('没有访问权限'), strings.accessDenied);
      expect(modelPauseReason('Key 无效'), strings.invalidKey);
    }
  });

  for (final language in ['zh', 'en', 'ja']) {
    testWidgets('大字号窄面板的剩余用量与长余额可以完整阅读 $language', (tester) async {
      await locale(language);
      final row = account([
        QuotaWindow(label: '5 小时', usedRatio: .9992, resetAt: expiry),
        weekly,
      ], balance: 1234567.89);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.2)),
              child: SingleChildScrollView(
                child: SizedBox(
                  width: 182,
                  child: AccountQuotaBlock(account: row, now: now),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text(strings.used('>99')), findsOneWidget);
      expect(find.text('¥1234567.89'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('详情和读屏暴露相同的当前额度，过期窗口均不朗读', (tester) async {
    Future<void> show(DateTime date) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: AccountQuotaBlock(account: account([spent, weekly]), now: date),
        ),
      ),
    );
    await show(now);
    expect(find.text('5 小时'), findsNothing);
    expect(find.text('每周'), findsOneWidget);
    expect(find.text('已用 20%'), findsOneWidget);
    expect(find.bySemanticsLabel('每周额度已用 20% 15 分钟后重置'), findsOneWidget);
    await show(expiry);
    expect(find.text(strings.quotaPeriodEnded), findsOneWidget);
    expect(find.byType(QuotaMeter), findsNothing);
    expect(find.bySemanticsLabel(RegExp('每周额度')), findsNothing);
  });
}
