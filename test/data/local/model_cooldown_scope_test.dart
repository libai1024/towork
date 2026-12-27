import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/model_account_store.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/ai/model_router.dart';
import 'package:towork/domain/ai/quota.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings_service.dart';

import '../../support/free/fake_model_gateway.dart';

void main() {
  late AppDatabase db;
  late ModelAccountService service;
  late ModelAccount original;
  final now = DateTime.utc(2026, 12, 28);
  final corrected = ModelProfile(
    product: ProviderKind.custom,
    model: 'good-model',
    baseUrl: 'https://relay.example.com/v1',
  );
  final initial = corrected.copyWith(model: 'bad-model');
  final display = ModelDisplay(name: '写作', icons: {'good-model': 'kimi'});

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    service = ModelAccountService(
      ModelSettingsService(db, FakeKeyVault(), FakeKimiGateway()),
      SqliteModelAccountStore(db),
      clock: () => now,
    );
    original = (await service.save(
      profile: initial,
      newKey: 'fixture-key',
      display: display,
    )).active!;
    await service.store.recordQuota(
      original.id,
      QuotaSnapshot(fetchedAt: now, balance: 7, currency: 'CNY'),
    );
  });
  tearDown(() => db.close());

  Future<void> pause(ModelFailureCode code) async {
    await service.penalize(original.id, ModelRouter.adviceFor(code)!);
    expect(await service.route(), isNull);
  }

  for (final code in [
    ModelFailureCode.unavailableModel,
    ModelFailureCode.forbidden,
  ]) {
    for (final viaPicker in [false, true]) {
      test('${viaPicker ? "切换" : "修改"}模型后立即解除旧模型的 $code，保留额度、名称和图标', () async {
        await pause(code);
        final saved = viaPicker
            ? await service.activate(original.id, model: corrected.model)
            : await service.save(id: original.id, profile: corrected);
        final row = saved.active!;
        expect(row.cooldownUntil, isNull);
        expect(row.cooldownReason, isNull);
        expect(row.quota?.balance, 7);
        expect(row.display.matches(display), isTrue);
        expect(row.credentialRef, original.credentialRef);
        expect(
          (await service.route())?.credential.configuration.profile.model,
          corrected.model,
        );
      });
    }
  }

  for (final code in [
    ModelFailureCode.quota,
    ModelFailureCode.authentication,
    ModelFailureCode.rateLimited,
    ModelFailureCode.provider,
  ]) {
    test('换模型不会抹去账户级 $code 及额度', () async {
      await pause(code);
      final paused = (await service.load()).active!;
      final result = await service.save(id: original.id, profile: corrected);
      expect(result.active!.matchesCooldown(paused), isTrue);
      expect(result.active!.quota?.balance, 7);
      expect(await service.route(), isNull);
    });
  }

  test('仅改名称、图标、思考模式或自动换用设置不解除模型暂停', () async {
    await pause(ModelFailureCode.unavailableModel);
    final paused = (await service.load()).active!;
    await service.save(
      id: original.id,
      profile: initial,
      display: ModelDisplay(name: '办公'),
    );
    await service.activate(
      original.id,
      disableThinking: !initial.disableThinking,
    );
    await service.setAutoRoute(original.id, false);
    final result = await service.setAutoRoute(original.id, true);
    expect(result.active!.matchesCooldown(paused), isTrue);
    expect(result.active!.quota?.balance, 7);
    expect(await service.route(), isNull);
  });

  test('提交时以事务中新出现的账户暂停为准，不由过期编辑器清除', () async {
    await pause(ModelFailureCode.unavailableModel);
    final editor = await service.load();
    await pause(ModelFailureCode.authentication);
    final updated = (await service.load()).active!;
    final result = await service.store.saveAccount(
      editor.active!.copyWith(profile: corrected),
      expectedAccount: editor.active,
      activate: true,
      expectedVersion: editor.configuration.version,
    );
    expect(result.active!.matchesCooldown(updated), isTrue);
    expect(result.active!.quota?.balance, 7);
    expect(await service.route(), isNull);
  });

  test('换密钥后不继续应用旧额度与认证错误', () async {
    await pause(ModelFailureCode.authentication);
    final result = await service.save(
      id: original.id,
      profile: corrected,
      newKey: 'new-fixture-key',
    );
    expect(result.active!.cooldownReason, isNull);
    expect(result.active!.cooldownUntil, isNull);
    expect(result.active!.quota, isNull);
    expect((await service.route())?.account.id, original.id);
  });
}
