import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/model_account_store.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/ai/model_router.dart';
import 'package:towork/domain/ai/quota.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings.dart';
import 'package:towork/domain/settings/model_settings_service.dart';

import '../../support/free/fake_model_gateway.dart';

class _OverlappingQuota implements QuotaGateway {
  double balance = 9;
  QuotaSnapshot? response;
  Future<void> Function()? beforeResponse;
  @override
  Future<QuotaSnapshot> fetch(
    ModelProfile profile, {
    required String apiKey,
    required DateTime now,
  }) async {
    final result =
        response ??
        QuotaSnapshot(fetchedAt: now, balance: balance, currency: 'CNY');
    final action = beforeResponse;
    beforeResponse = null;
    await action?.call();
    return result;
  }
}

class _InterleavedRead extends FakeKeyVault {
  Future<void> Function()? beforeReturn;
  @override
  Future<String?> read(String reference) async {
    final value = await super.read(reference);
    final action = beforeReturn;
    beforeReturn = null;
    await action?.call();
    return value;
  }
}

void main() {
  late Directory directory;
  late AppDatabase db;
  late _InterleavedRead vault;
  late _OverlappingQuota gateway;
  late ModelAccountService service, peer;
  late ModelAccount account;
  late DateTime now;
  final profile = ModelProfile(
    product: ProviderKind.deepseek,
    model: 'deepseek-flash',
  );
  final conflict = throwsA(
    isA<SettingsFailure>().having(
      (e) => e.code,
      'code',
      SettingsFailureCode.conflict,
    ),
  );

  ModelAccountService open() => ModelAccountService(
    ModelSettingsService(db, vault, FakeKimiGateway()),
    SqliteModelAccountStore(db),
    quotas: gateway,
    clock: () => now,
  );

  setUp(() async {
    now = DateTime.utc(2026, 12, 27, 12);
    gateway = _OverlappingQuota();
    vault = _InterleavedRead();
    directory = await Directory.systemTemp.createTemp('towork-quota-');
    db = AppDatabase.background(File('${directory.path}/app.sqlite'));
    service = open();
    peer = open();
    account = (await service.save(
      profile: profile,
      newKey: 'original-fixture',
    )).active!;
  });
  tearDown(() async {
    await db.close();
    await directory.delete(recursive: true);
  });

  test('刷新期间更换密钥，旧额度不能写入新连接', () async {
    gateway.beforeResponse = () async {
      await peer.save(
        id: account.id,
        profile: profile,
        newKey: 'rotated-fixture',
      );
    };
    await expectLater(service.refreshQuota(account.id), conflict);
    final after = (await peer.load()).active!;
    expect(after.quota, isNull);
    expect(after.credentialRef, isNot(account.credentialRef));
    expect(after.cooldownUntil, isNull);
  });

  test('刷新期间删除账户，旧响应不能提示更新成功', () async {
    gateway.beforeResponse = () async {
      await peer.remove(account.id);
    };
    await expectLater(service.refreshQuota(account.id), conflict);
    expect((await service.load()).accounts, isEmpty);
  });

  test('较新的额度先返回，迟到的旧余额不会覆盖它', () async {
    gateway.beforeResponse = () async {
      now = now.add(const Duration(seconds: 1));
      gateway.balance = 0;
      await peer.refreshQuota(account.id);
    };
    final result = await service.refreshQuota(account.id);
    expect((await peer.load()).active!.quota?.balance, 0);
    expect(result.balance, 0);
    expect(await service.route(), isNull);
  });

  test('刷新请求回来时周期已经结束，保留上次有效的余额和冷却', () async {
    gateway.balance = 0;
    await service.refreshQuota(account.id);
    final quotaReason = ModelRouter.adviceFor(ModelFailureCode.quota)!;
    await service.penalize(account.id, quotaReason);
    final expiry = now.add(const Duration(seconds: 2));
    gateway.response = QuotaSnapshot(
      fetchedAt: now,
      windows: [QuotaWindow(label: '5 小时', usedRatio: .2, resetAt: expiry)],
    );
    gateway.beforeResponse = () async {
      now = expiry;
    };
    await expectLater(
      service.refreshQuota(account.id),
      throwsA(
        isA<ModelFailure>().having(
          (f) => f.code,
          'code',
          ModelFailureCode.protocol,
        ),
      ),
    );
    final after = (await peer.load()).active!;
    expect(after.quota?.balance, 0);
    expect(after.cooldownReason, quotaReason.reason);
    expect(await service.route(), isNull);
  });

  test('只返回工具次数时不把模型余额归零的账户当成已恢复', () async {
    gateway.balance = 0;
    await service.refreshQuota(account.id);
    final limit = ModelRouter.adviceFor(ModelFailureCode.quota)!;
    await service.penalize(account.id, limit);
    gateway.response = QuotaSnapshot(
      fetchedAt: now,
      windows: const [
        QuotaWindow(
          label: '联网工具 每月',
          resource: QuotaResource.webTools,
          usedRatio: .05,
        ),
      ],
    );
    await expectLater(
      service.refreshQuota(account.id),
      throwsA(isA<ModelFailure>()),
    );
    final after = (await peer.load()).active!;
    expect(after.quota?.balance, 0);
    expect(after.cooldownReason, limit.reason);
    expect(await service.route(), isNull);
  });

  test('刷新期间只改顺序不影响额度缓存', () async {
    await peer.save(profile: profile, newKey: 'other-fixture');
    gateway.beforeResponse = () async {
      await peer.reorder([(await peer.load()).accounts.last.id]);
    };
    await service.refreshQuota(account.id);
    final after = (await service.load()).active!;
    expect(after.position, 1);
    expect(after.quota?.balance, 9);
  });

  for (final code in [
    ModelFailureCode.authentication,
    ModelFailureCode.forbidden,
    ModelFailureCode.rateLimited,
    ModelFailureCode.provider,
    ModelFailureCode.unavailableModel,
  ]) {
    test('余额存在也不代表 $code 已经恢复', () async {
      final advice = ModelRouter.adviceFor(code)!;
      await service.penalize(account.id, advice);
      await service.refreshQuota(account.id);
      final after = (await peer.load()).active!;
      expect(after.cooldownUntil, now.add(advice.cooldown));
      expect(after.cooldownReason, advice.reason);
      expect(await service.route(), isNull);
    });
  }

  test('等待余额期间已出现新的鉴权错误，旧结果不能解除冷却', () async {
    await service.penalize(
      account.id,
      ModelRouter.adviceFor(ModelFailureCode.quota)!,
    );
    final auth = ModelRouter.adviceFor(ModelFailureCode.authentication)!;
    gateway.beforeResponse = () async {
      await peer.penalize(account.id, auth);
    };
    await service.refreshQuota(account.id);
    final after = (await peer.load()).active!;
    expect(after.cooldownUntil, now.add(auth.cooldown));
    expect(after.cooldownReason, auth.reason);
    expect(after.quota?.balance, 9);
  });

  test('读取凭据期间出现冷却时，旧候选不能继续发出请求', () async {
    vault.beforeReturn = () async {
      await peer.penalize(
        account.id,
        ModelRouter.adviceFor(ModelFailureCode.rateLimited)!,
      );
    };
    expect(await service.route(), isNull);
    expect((await peer.load()).activeId, account.id);
  });

  test('读取凭据期间另一端收到余额归零结果，不能继续使用旧候选', () async {
    vault.beforeReturn = () async {
      gateway.balance = 0;
      await peer.refreshQuota(account.id);
    };
    expect(await service.route(), isNull);
    expect((await peer.load()).activeId, account.id);
  });

  for (final depleted in [true, false]) {
    test('等待首选账户时${depleted ? '余额归零' : '进入冷却'}，改选仍然可用的备用账户', () async {
      final fallback = (await peer.save(
        profile: profile.copyWith(model: 'deepseek-v4-pro'),
        newKey: 'fallback-fixture',
      )).accounts.last;
      vault.beforeReturn = () async {
        if (depleted) {
          gateway.balance = 0;
          await peer.refreshQuota(account.id);
        } else {
          await peer.penalize(
            account.id,
            ModelRouter.adviceFor(ModelFailureCode.rateLimited)!,
          );
        }
      };
      final result = await service.route();
      expect(result?.account.id, fallback.id);
      expect(result?.credential.secret, 'fallback-fixture');
      expect((await peer.load()).activeId, fallback.id);
    });
  }

  test('重新排序后备用凭据缺失，仍能使用有少量剩余额度的首选账户', () async {
    final fallback = (await peer.save(
      profile: profile,
      newKey: 'fallback-fixture',
    )).accounts.last;
    await vault.delete(fallback.credentialRef!);
    var calls = 0;
    vault.beforeReturn = () async {
      calls++;
      await peer.store.recordQuota(
        account.id,
        QuotaSnapshot(
          fetchedAt: now,
          windows: const [QuotaWindow(label: '5 小时', usedRatio: .95)],
        ),
      );
      vault.beforeReturn = () async {
        calls++;
      };
    };
    final result = await service.route();
    expect(result?.account.id, account.id);
    expect(calls, 2);
  });

  test('额度重置窗口不决定密钥失效时长', () async {
    await service.store.recordQuota(
      account.id,
      QuotaSnapshot(
        fetchedAt: now,
        windows: [
          QuotaWindow(
            label: '5h',
            usedRatio: 1,
            resetAt: now.add(const Duration(seconds: 30)),
          ),
        ],
      ),
    );
    final auth = ModelRouter.adviceFor(ModelFailureCode.authentication)!;
    await service.penalize(account.id, auth);
    expect((await peer.load()).active?.cooldownUntil, now.add(auth.cooldown));
  });

  test('切换失败后用户已经手选了其他模型，旧运行不能再改当前账户', () async {
    final version = (await service.load()).configuration.version;
    await peer.save(
      profile: profile.copyWith(model: 'deepseek-v4-pro'),
      newKey: 'other-fixture',
      activate: true,
    );
    final manual = await peer.load();
    await expectLater(service.route(expectedVersion: version), conflict);
    expect((await service.load()).activeId, manual.activeId);
    expect(
      (await service.load()).configuration.version,
      manual.configuration.version,
    );
  });

  test('旧菜单的恢复按钮不能解除后来出现的鉴权冷却', () async {
    await service.penalize(
      account.id,
      ModelRouter.adviceFor(ModelFailureCode.rateLimited)!,
    );
    final previous = (await service.load()).active!;
    final auth = ModelRouter.adviceFor(ModelFailureCode.authentication)!;
    await peer.penalize(account.id, auth);
    await expectLater(
      service.clearCooldown(account.id, expectedAccount: previous),
      conflict,
    );
    expect((await peer.load()).active?.cooldownReason, auth.reason);
    await service.clearCooldown(
      account.id,
      expectedAccount: (await service.load()).active,
    );
    expect((await service.load()).active?.cooldownReason, isNull);
  });

  test('旧连接刚失败时若用户已更新密钥，则新连接不会被冷却', () async {
    await peer.save(
      id: account.id,
      profile: profile,
      newKey: 'changed-fixture',
    );
    await expectLater(
      service.penalize(
        account.id,
        ModelRouter.adviceFor(ModelFailureCode.authentication)!,
        expectedAccount: account,
      ),
      conflict,
    );
    expect((await service.load()).active?.cooldownUntil, isNull);
    expect((await service.route())!.credential.secret, 'changed-fixture');
  });

  test('旧凭据已缺失时仍能顺位选用第二个有凭据的账户', () async {
    final next = (await peer.save(
      profile: profile,
      newKey: 'working-fixture',
    )).accounts.last;
    await vault.delete(account.credentialRef!);
    expect((await service.route())?.account.id, next.id);
  });
}
