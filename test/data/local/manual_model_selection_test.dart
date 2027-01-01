import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/chat/chat_model_selection.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/model_account_store.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_settings.dart';
import 'package:towork/domain/settings/model_settings_service.dart';

import '../../support/free/fake_model_gateway.dart';

void main() {
  late AppDatabase db;
  late SqliteAppPreferencesStore prefs;
  late AppPreferences current;
  late AppPreferencesController controller;
  late ModelAccountService accounts;
  late String first, second;
  final seen = <(bool, String?)>[];
  final conflict = throwsA(
    isA<SettingsFailure>().having(
      (e) => e.code,
      'code',
      SettingsFailureCode.conflict,
    ),
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    prefs = SqliteAppPreferencesStore(db);
    final initial = await prefs.loadOrCreate();
    current = await prefs.update({
      'auto_route': true,
    }, expectedVersion: initial.version);
    accounts = ModelAccountService(
      ModelSettingsService(db, FakeKeyVault(), FakeKimiGateway()),
      SqliteModelAccountStore(db),
    );
    Future<String> add(String model) async {
      final saved = await accounts.save(
        profile: ModelProfile(product: ProviderKind.deepseek, model: model),
        newKey: 'local-fixture',
      );
      return saved.accounts.last.id;
    }

    first = await add('deepseek-flash');
    second = await add('deepseek-v4-pro');
    seen.clear();
    controller = AppPreferencesController(
      current: () => current,
      store: () => prefs,
      publish: (value) => current = value,
    );
  });

  tearDown(() => db.close());

  test('过期的手选菜单整体回滚，其他窗口看不到临时关闭的自动设置', () async {
    final snapshot = await accounts.load();
    final version = current.version;
    await accounts.reorder([second, first]);
    await expectLater(
      selectChatModel(
        accounts: accounts,
        preferences: controller,
        accountId: second,
        expected: snapshot,
      ),
      conflict,
    );
    expect((await prefs.loadOrCreate()).version, version);
    expect(current.version, version);
    expect(current.autoRoute, isTrue);
    expect((await accounts.load()).activeId, first);
  });

  test('切换手动账户只有一次可见提交，自动状态与目标始终一致', () async {
    final version = current.version;
    final events = db.customSelect(
      "SELECT json_extract(p.payload, '\$.auto_route') AS auto, "
      "c.account_id AS active FROM app_preference_rows p, provider_configurations c",
      readsFrom: {db.appPreferenceRows, db.providerConfigurations},
    );
    final firstEvent = Completer<void>();
    final manualEvent = Completer<void>();
    final watch = events.watchSingle().listen((row) {
      final entry = (
        row.read<int>('auto') == 1,
        row.readNullable<String>('active'),
      );
      seen.add(entry);
      if (!firstEvent.isCompleted) firstEvent.complete();
      if (entry == (false, second) && !manualEvent.isCompleted) {
        manualEvent.complete();
      }
    });
    addTearDown(watch.cancel);
    await firstEvent.future;
    await selectChatModel(
      accounts: accounts,
      preferences: controller,
      accountId: second,
      expected: await accounts.load(),
    );
    await manualEvent.future.timeout(const Duration(seconds: 3));
    expect(seen, contains((true, first)));
    expect(seen, contains((false, second)));
    expect(seen, isNot(contains((false, first))));
    expect(current.version, version + 1);
    expect(current.autoRoute, isFalse);
    expect((await accounts.load()).activeId, second);
  });

  test('手选同一账户也会关闭自动换用，重复点选不改变模型版本', () async {
    final initial = await accounts.load();
    final version = current.version;
    for (var i = 0; i < 2; i++) {
      await selectChatModel(
        accounts: accounts,
        preferences: controller,
        accountId: first,
        expected: initial,
      );
      expect(current.autoRoute, isFalse);
      expect(current.version, version + 1);
      expect(
        (await accounts.load()).configuration.version,
        initial.configuration.version,
      );
    }
  });

  test('手选提交前另一端已改偏好时，保留新值并回读最新状态', () async {
    await expectLater(
      controller.selectManual((version) async {
        await prefs.update({'font_scale': 1.2}, expectedVersion: version);
        await accounts.selectManual(second, preferenceVersion: version);
      }),
      conflict,
    );
    expect(current.autoRoute, isTrue);
    expect(current.fontScale, 1.2);
    expect((await accounts.load()).activeId, first);
  });
}
