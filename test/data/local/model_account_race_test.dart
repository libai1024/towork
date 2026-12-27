import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/local/app_database.dart';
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
