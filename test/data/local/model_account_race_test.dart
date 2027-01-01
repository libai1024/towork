import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/model_account_store.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings.dart';
import 'package:towork/domain/settings/model_settings_service.dart';

import '../../support/free/fake_model_gateway.dart';

/// Simulate the other engine making a change while the vault is open.
class _InterleavedVault extends FakeKeyVault {
  Future<void> Function()? afterRead;
  Future<void> Function()? afterWrite;

  @override
  Future<String?> read(String reference) async {
    final value = await super.read(reference);
    final action = afterRead;
    afterRead = null;
    await action?.call();
    return value;
  }

  @override
  Future<void> write(String reference, String secret) async {
    await super.write(reference, secret);
    final action = afterWrite;
    afterWrite = null;
    await action?.call();
  }
}

void main() {
  late Directory dir;
  late AppDatabase db;
  late _InterleavedVault vault;
  late ModelAccountService first, peer;
  final conflict = throwsA(
    isA<SettingsFailure>().having(
      (failure) => failure.code,
      'code',
      SettingsFailureCode.conflict,
    ),
  );
  ModelProfile relay(String name) => ModelProfile(
    model: 'same-model',
    product: ProviderKind.custom,
    baseUrl: 'https://$name.example.com/v1',
  );
  ModelAccountService open() => ModelAccountService(
    ModelSettingsService(db, vault, FakeKimiGateway()),
    SqliteModelAccountStore(db),
  );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('towork-account-race-');
    db = AppDatabase.background(File('${dir.path}/app.sqlite'));
    vault = _InterleavedVault();
    first = open();
    peer = open();
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('另一端打开账户列表时，不会把正在写入的凭据当成遗留项清理', () async {
    vault.afterWrite = () async {
      await peer.load();
    };
    final saved = await first.save(
      profile: relay('fresh'),
      newKey: 'fresh-local-fixture',
    );
    expect(vault.values[saved.active!.credentialRef], 'fresh-local-fixture');
    expect((await first.route())?.credential.secret, 'fresh-local-fixture');
    expect(await db.pendingCleanup(), isEmpty);
  });

  test('同时写入由第一个窗口完成，第二个窗口可在提交后重试', () async {
    vault.afterWrite = () async {
      await expectLater(
        peer.save(profile: relay('second'), newKey: 'other-fixture'),
        conflict,
      );
    };
    final firstSave = await first.save(
      profile: relay('first'),
      newKey: 'first-fixture',
    );
    expect(firstSave.accounts, hasLength(1));
    final retry = await peer.save(
      profile: relay('second'),
      newKey: 'other-fixture',
    );
    expect(retry.accounts, hasLength(2));
    expect(
      vault.values.values,
      unorderedEquals(['first-fixture', 'other-fixture']),
    );
    expect(await db.pendingCleanup(), isEmpty);
  });

  test('保护过期，清理结束后才返回的写入不得发布失效配置', () async {
    final original = (await first.save(
      profile: relay('original'),
      newKey: 'original-fixture',
    )).active!;
    vault.afterWrite = () async {
      await db.customStatement(
        'UPDATE app_preference_rows SET version = 0 WHERE singleton_id = 4',
      );
      await peer.load();
      expect(vault.values.values, ['original-fixture']);
    };
    await expectLater(
      first.save(
        id: original.id,
        profile: original.profile,
        newKey: 'late-fixture',
      ),
      conflict,
    );
    expect((await first.load()).active!.credentialRef, original.credentialRef);
    expect(await db.pendingCleanup(), isEmpty);
    expect(
      (await first.settings.runtimeCredential()).secret,
      'original-fixture',
    );
  });

  test('显示名称、图标和优先级修改无需创建写入保护', () async {
    final original = (await first.save(
      profile: relay('original'),
      newKey: 'original-fixture',
    )).active!;
    await first.save(profile: relay('backup'), newKey: 'backup-fixture');
    await peer.reorder([(await peer.load()).accounts.last.id]);
    final saved = await first.save(
      id: original.id,
      expectedAccount: original,
      profile: original.profile,
      display: ModelDisplay(name: '自己的连接', icons: {'same-model': 'kimi'}),
    );
    expect(saved.byId(original.id)!.position, 1);
    expect(saved.byId(original.id)!.display.name, '自己的连接');
    expect(await db.pendingCleanup(), isEmpty);
    expect(
      await db
          .customSelect(
            'SELECT 1 FROM app_preference_rows WHERE singleton_id = 4',
          )
          .get(),
      isEmpty,
    );
  });

  test('单账户设置和多账户界面共用写入保护', () async {
    vault.afterWrite = () async {
      await peer.load();
    };
    final saved = await first.settings.save(
      profile: relay('fresh'),
      newKey: 'fresh-local-fixture',
      expectedVersion: 0,
    );
    expect(saved.hasKey, isTrue);
    expect(
      vault.values[saved.configuration.credentialRef],
      'fresh-local-fixture',
    );
    expect(await db.pendingCleanup(), isEmpty);
  });

  test('读取凭据时另一端已修改连接，不能将旧凭据配给新网关', () async {
    final account = (await first.save(
      profile: relay('old'),
      newKey: 'old-local-fixture',
    )).active!;
    vault.afterRead = () async {
      await peer.save(
        id: account.id,
        profile: relay('new'),
        newKey: 'new-local-fixture',
      );
    };
    await expectLater(first.route(), conflict);
    final retry = await first.route();
    expect(retry!.credential.secret, 'new-local-fixture');
    expect(
      retry.credential.configuration.profile.baseUrl,
      relay('new').baseUrl,
    );
  });

  test('自动选择候选期间对端已手选另一账户，不改回原账户', () async {
    final before = (await first.save(
      profile: relay('one'),
      newKey: 'local-one',
    )).active!;
    final second = (await peer.save(
      profile: relay('two'),
      newKey: 'local-two',
    )).accounts.last;
    vault.afterRead = () async {
      await peer.activate(second.id);
    };
    await expectLater(first.route(), conflict);
    expect((await first.load()).activeId, second.id);
    expect((await first.load()).activeId, isNot(before.id));
  });

  test('另一端在读取期间手选当前账户，即便模型版本不变也停止自动换用', () async {
    final prefs = SqliteAppPreferencesStore(db);
    final initial = await prefs.loadOrCreate();
    final automatic = await prefs.update({
      'auto_route': true,
    }, expectedVersion: initial.version);
    await first.save(profile: relay('one'), newKey: 'local-one');
    final fixed = (await peer.save(
      profile: relay('two'),
      newKey: 'local-two',
      activate: true,
    )).active!;
    final version = (await first.load()).configuration.version;
    vault.afterRead = () async {
      await peer.selectManual(fixed.id, preferenceVersion: automatic.version);
    };
    await expectLater(first.route(requireAutomatic: true), conflict);
    final current = await first.load();
    expect(current.activeId, fixed.id);
    expect(current.configuration.version, version);
    expect((await prefs.loadOrCreate()).autoRoute, isFalse);
  });

  test('等待凭据时只改供应商显示名不打断自动路由，返回最新名称', () async {
    final original = (await first.save(
      profile: relay('one'),
      newKey: 'local-one',
    )).active!;
    vault.afterRead = () async {
      await peer.save(
        id: original.id,
        profile: original.profile,
        display: ModelDisplay(name: '新显示名'),
      );
    };
    final routed = await first.route();
    expect(routed?.account.display.name, '新显示名');
    expect(routed?.credential.secret, 'local-one');
  });

  test('轮换非当前账户凭据期间，另一端的图标和命名不会被覆盖', () async {
    await first.save(profile: relay('one'), newKey: 'local-one');
    final account = (await first.save(
      profile: relay('two'),
      newKey: 'local-two',
    )).accounts.last;
    vault.afterWrite = () async {
      await peer.save(
        id: account.id,
        profile: account.profile,
        display: ModelDisplay(name: '第二个网关', icons: {'same-model': 'qwen'}),
      );
    };
    await expectLater(
      first.save(
        id: account.id,
        profile: account.profile,
        newKey: 'local-draft',
        display: ModelDisplay(name: '旧名称'),
      ),
      conflict,
    );
    final current = (await first.load()).byId(account.id)!;
    expect(current.display.name, '第二个网关');
    expect(current.display.icons, {'same-model': 'qwen'});
    expect(current.credentialRef, account.credentialRef);
    expect(vault.values.values, unorderedEquals(['local-one', 'local-two']));
  });
}
