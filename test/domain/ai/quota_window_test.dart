import 'package:flutter_test/flutter_test.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/ai/model_router.dart';
import 'package:towork/domain/ai/quota.dart';
import 'package:towork/domain/settings/model_accounts.dart';

void main() {
  final now = DateTime.utc(2026, 12, 28, 7, 30, 45);
  final past = now.subtract(const Duration(seconds: 1));
  final future = now.add(const Duration(minutes: 20));
  QuotaWindow window(DateTime? reset, {double used = 1}) =>
      QuotaWindow(label: '5 小时', usedRatio: used, resetAt: reset);
  ModelAccount account(QuotaSnapshot? quota, {int position = 0}) =>
      ModelAccount(
        id: 'route-$position',
        position: position,
        credentialRef: 'local-fixture',
        profile: ModelProfile(
          model: 'kimi-for-coding',
          product: ProviderKind.kimiCode,
        ),
        quota: quota,
      );

  for (final balance in [0.0, -1.5]) {
    test('重置时间已到，已知余额 $balance 的账户仍不可用', () {
      final quota = QuotaSnapshot(
        fetchedAt: past,
        balance: balance,
        windows: [window(past), window(now)],
      );
      expect(ModelRouter.candidates([account(quota)], now: now), isEmpty);
      expect(quota.recoversAt, isNull);
    });
  }

  test('任一未恢复的模型限额仍阻止路由，不让旧窗口延长冷却', () {
    final first = account(
      QuotaSnapshot(fetchedAt: past, windows: [window(past), window(future)]),
    );
    final second = account(
      QuotaSnapshot(fetchedAt: past, windows: [window(now), window(null)]),
      position: 1,
    );
    expect(ModelRouter.candidates([first, second], now: now), isEmpty);
    expect(ModelRouter.candidates([first, second], now: future), [first]);
  });

  test('过期或空的返回值不是额度已恢复的证据', () {
    final previous = account(null).copyWith(
      cooldownUntil: future,
      cooldownReason: ModelRouter.adviceFor(ModelFailureCode.quota)!.reason,
    );
    for (final windows in <List<QuotaWindow>>[
      [],
      [window(now, used: .1)],
      [
        const QuotaWindow(
          label: '联网工具 每月',
          resource: QuotaResource.webTools,
          usedRatio: .2,
        ),
      ],
    ]) {
      final updated = previous.withObservedQuota(
        QuotaSnapshot(fetchedAt: now, windows: windows),
        queried: previous,
        releaseQuotaCooldown: true,
      );
      expect(updated.coolingAt(now), isTrue);
    }
  });

  test('已用九成九以上但还有一次请求时，仍可作为备用账户', () {
    final quota = QuotaSnapshot(
      fetchedAt: now,
      windows: [window(future, used: .9999)],
    );
    final first = account(quota);
    final second = account(null, position: 1);
    expect(quota.exhausted, isFalse);
    expect(quota.recoversAt, isNull);
    expect(ModelRouter.candidates([first], now: now), [first]);
    expect(ModelRouter.candidates([first, second], now: now), [second, first]);
  });

  test('新旧缓存都保留工具用量，但工具耗尽不降低模型优先级或延迟恢复', () {
    const tools = QuotaWindow(
      label: '联网工具 每月',
      resource: QuotaResource.webTools,
      usedRatio: 1,
    );
    for (final old in [false, true]) {
      final raw = tools.toJson();
      if (old) raw.remove('resource');
      final restored = QuotaWindow.fromJson(raw);
      final snapshot = QuotaSnapshot(
        fetchedAt: now,
        windows: [restored, window(future, used: .25)],
      );
      expect(restored.resource, QuotaResource.webTools);
      expect(restored.exhausted, isTrue);
      expect(snapshot.tightest?.usedRatio, .25);
      expect(snapshot.exhausted, isFalse);
      final first = account(snapshot);
      final other = account(null, position: 1);
      expect(ModelRouter.candidates([first, other], now: now), [first, other]);
      final blocked = QuotaSnapshot(
        fetchedAt: now,
        windows: [restored, window(future)],
      );
      expect(blocked.recoversAt, future);
      final later = blocked.currentAt(future);
      expect(later.hasReading, isTrue);
      expect(later.hasModelReading, isFalse);
      expect(later.exhausted, isFalse);
    }
  });
  test('当前视图保留独立窗口和余额，跨时区边界不改变原始缓存', () {
    final cached = QuotaSnapshot(
      fetchedAt: past,
      currency: 'USD',
      balance: 3,
      plan: 'test',
      windows: [
        window(now),
        window(future, used: .12),
        window(null, used: .35),
      ],
    );
    expect(cached.currentAt(past), same(cached));
    final current = cached.currentAt(now.toLocal());
    expect(current.windows, cached.windows.skip(1));
    expect(current.fetchedAt, past);
    expect(current.plan, 'test');
    expect(current.currency, 'USD');
    expect(current.balance, 3);
    expect(current.tightest, cached.windows.last);
    expect(current.exhausted, isFalse);
    expect(current.hasReading, isTrue);
    expect(cached.windows, hasLength(3));
    expect(cached.exhausted, isTrue);
    expect(cached.currentAt(future).windows, [cached.windows.last]);
  });

  test('到期瞬间不再因旧额度降级，也不会推算出新的用量', () {
    final quota = QuotaSnapshot(
      fetchedAt: past,
      windows: [window(now, used: .95)],
    );
    final first = account(quota);
    final other = account(null, position: 1);
    expect(ModelRouter.candidates([first, other], now: past), [other, first]);
    expect(ModelRouter.candidates([first, other], now: now), [first, other]);
    expect(quota.currentAt(now).hasReading, isFalse);
    expect(quota.currentAt(now).tightest, isNull);
  });
}
