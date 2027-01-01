import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/model_account_store.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/ai/quota.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings.dart';
import 'package:towork/domain/settings/model_settings_service.dart';

import '../../support/free/fake_model_gateway.dart';

class _DelayedWrite extends FakeKeyVault {
  Future<void> Function()? whileSaving;
  @override
  Future<void> write(String reference, String secret) async {
    await super.write(reference, secret);
    final action = whileSaving;
    whileSaving = null;
    await action?.call();
  }
}

void main() {
  late Directory directory;
  late AppDatabase db, second;
  late _DelayedWrite vault;
  late ModelAccountService service, peer;
  late ModelAccountsSnapshot original;
  late String a, b, c;

  ModelAccountService open(AppDatabase connection) => ModelAccountService(
    ModelSettingsService(connection, vault, FakeKimiGateway()),
    SqliteModelAccountStore(connection),
  );

  Future<ModelAccountsSnapshot> add(ModelAccountService owner, String name) =>
      owner.save(
        profile: ModelProfile(
          product: ProviderKind.custom,
          model: 'same-id',
          baseUrl: 'https://$name.example.test/v1',
        ),
        display: ModelDisplay(name: name),
        newKey: 'test-fixture-$name',
      );

  Matcher failure(SettingsFailureCode code) =>
      throwsA(isA<SettingsFailure>().having((e) => e.code, 'code', code));
  final previous = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(
    () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = previous,
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('towork-priority-');
    final file = File('${directory.path}/app.sqlite');
    db = AppDatabase.background(file);
    vault = _DelayedWrite();
    service = open(db);
    for (final name in ['alpha', 'beta', 'gamma']) {
      await add(service, name);
    }
    second = AppDatabase.background(file);
    peer = open(second);
    original = await peer.load();
    [a, b, c] = original.accounts.map((row) => row.id).toList();
  });
  tearDown(() async {
    await second.close();
    await db.close();
    await directory.delete(recursive: true);
  });

  Future<void> verifyOrder(
    List<String> ids, {
    String? active,
    int revisions = 0,
  }) async {
    final current = await peer.load();
    expect(
      current.accounts.map((e) => e.position),
      List.generate(ids.length, (i) => i),
    );
    expect(current.accounts.map((e) => e.id), ids);
    expect(current.activeId, active ?? a);
    expect(
      current.configuration.version,
      original.configuration.version + revisions,
    );
    expect(current.configuration.credentialRef, current.active!.credentialRef);
    expect(
      current.configuration.profile.baseUrl,
      current.active!.profile.baseUrl,
    );
  }

  test('重排中途失败，另一连接看到的优先级和当前配置完整保留', () async {
    await db.customStatement('''
      CREATE TRIGGER interrupt_reorder BEFORE UPDATE OF position ON provider_accounts
      WHEN NEW.position = 1 BEGIN SELECT RAISE(ABORT, 'second position failed'); END;
    ''');
    await expectLater(
      service.reorder([c]),
      failure(SettingsFailureCode.storage),
    );
    await verifyOrder([a, b, c]);
    await db.customStatement('DROP TRIGGER interrupt_reorder');
    await service.reorder([c]);
    await verifyOrder([c, a, b]);
  });

  test('只改优先级或自动切换资格，正在生成的回复仍可使用原配置', () async {
    await service.reorder([b]);
    await verifyOrder([b, a, c]);
    await service.setAutoRoute(a, false);
    expect((await peer.load()).active!.autoRoute, isFalse);
    await verifyOrder([b, a, c]);
  });

  test('删除并新增不会让两个账户拥有相同的优先级', () async {
    await service.remove(b);
    final next = await add(service, 'delta');
    final d = next.accounts.singleWhere((row) => row.display.name == 'delta');
    await verifyOrder([a, c, d.id]);
  });

  test('新增等待系统存储时另一端删除了账户，仍追加到最新列表末尾', () async {
    vault.whileSaving = () async {
      await peer.remove(b);
    };
    final after = await add(service, 'outer');
    final d = after.accounts.singleWhere((e) => e.display.name == 'outer');
    await verifyOrder([a, c, d.id]);
  });

  test('旧数据中已有空位和同位，新增会先按当前顺序整理', () async {
    await db.customStatement('UPDATE provider_accounts SET position=7');
    final before = await peer.load();
    final after = await add(service, 'extra');
    final d = after.accounts.singleWhere((e) => e.display.name == 'extra');
    await verifyOrder([...before.accounts.map((row) => row.id), d.id]);
  });

  test('顺序参数在进入写入队列时固定，不受外部数组复用影响', () async {
    final order = [c, b];
    final pending = service.reorder(order);
    order.clear();
    await pending;
    await verifyOrder([c, b, a]);
  });

  test('重复或已删除的目标不能挤乱剩余的排序', () async {
    await expectLater(
      service.reorder([c, c]),
      failure(SettingsFailureCode.validation),
    );
    await expectLater(
      service.reorder(['missing']),
      failure(SettingsFailureCode.conflict),
    );
    await verifyOrder([a, b, c]);
  });

  test('备用配置写入失败时保留原账户、名称和密钥，重试只切换一次', () async {
    await db.customStatement('''
      CREATE TRIGGER interrupt_fallback BEFORE UPDATE OF account_id ON provider_configurations
      WHEN NEW.account_id IS NOT NULL BEGIN SELECT RAISE(ABORT, 'fallback failed'); END;
    ''');
    await expectLater(service.remove(a), failure(SettingsFailureCode.storage));
    await verifyOrder([a, b, c]);
    expect((await peer.load()).active!.display.name, 'alpha');
    expect(vault.values.values, hasLength(3));
    expect(await db.pendingCleanup(), isEmpty);
    await db.customStatement('DROP TRIGGER interrupt_fallback');
    await service.remove(a);
    await verifyOrder([b, c], active: b, revisions: 1);
    expect(
      vault.values.values,
      unorderedEquals(['test-fixture-beta', 'test-fixture-gamma']),
    );
  });

  test('确认删除时另一端改过非当前账户，旧菜单不能修改或删除它', () async {
    final target = original.byId(b)!;
    await peer.save(
      id: b,
      profile: target.profile,
      newKey: 'test-fixture-replaced',
      display: ModelDisplay(name: '替换的线路', icons: {'same-id': 'qwen'}),
    );
    final rejected = failure(SettingsFailureCode.conflict);
    await expectLater(service.remove(b, expected: original), rejected);
    await expectLater(service.reorder([c], expected: original), rejected);
    await expectLater(
      service.setAutoRoute(b, false, expectedAccount: target),
      rejected,
    );
    await verifyOrder([a, b, c]);
    final updated = (await service.load()).byId(b)!;
    expect(updated.display.name, '替换的线路');
    expect(updated.display.icons, {'same-id': 'qwen'});
    expect(updated.autoRoute, isTrue);
    expect(vault.values[updated.credentialRef], 'test-fixture-replaced');
    expect(vault.values.containsKey(target.credentialRef), isFalse);
  });

  test('确认过程中另一端更改优先级，旧菜单不能覆盖新顺序或选错备用账户', () async {
    await peer.reorder([c]);
    final rejected = failure(SettingsFailureCode.conflict);
    await expectLater(service.reorder([b], expected: original), rejected);
    await expectLater(service.remove(a, expected: original), rejected);
    await verifyOrder([c, a, b]);
    await service.remove(a, expected: await service.load());
    await verifyOrder([c, b], active: c, revisions: 1);
  });

  test('后台额度和冷却更新不打断优先级操作，也不会被保存中的旧快照覆盖', () async {
    final now = DateTime.utc(2026, 12, 28);
    final until = now.add(const Duration(hours: 1));
    await peer.store.recordQuota(b, QuotaSnapshot(fetchedAt: now, balance: 42));
    await peer.store.recordCooldown(b, until: until, reason: 'quota');
    final previous = original.byId(b)!;
    final saved = await service.store.saveAccount(
      previous.copyWith(autoRoute: false),
      expectedAccount: previous,
      activate: false,
      expectedVersion: original.configuration.version,
    );
    final target = saved.byId(b)!;
    expect(target.quota?.balance, 42);
    expect(target.cooldownUntil, until);
    await peer.store.recordQuota(
      b,
      QuotaSnapshot(fetchedAt: until, balance: 37),
    );
    await service.reorder([c], expected: saved);
    final moved = (await peer.load()).byId(b)!;
    expect(moved.quota?.balance, 37);
    expect(moved.cooldownReason, 'quota');
    await verifyOrder([c, a, b]);
  });

  test('最后一个自定义账户删除后，当前配置不再残留它的地址和模型', () async {
    await service.remove(b);
    await service.remove(c);
    await service.remove(a);
    final empty = await peer.load();
    expect(empty.accounts, isEmpty);
    expect(empty.activeId, isNull);
    expect(empty.configuration.profile.baseUrl, isNull);
    expect(empty.configuration.profile.model, isNot('same-id'));
    expect(empty.configuration.credentialRef, isNull);
    expect(empty.configuration.version, original.configuration.version + 1);
    expect(vault.values, isEmpty);
  });
}
