import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/ai/model_gateway.dart';
import '../../domain/ai/model_router.dart';
import '../../domain/ai/quota.dart';
import '../../domain/settings/app_preferences.dart';
import '../../domain/settings/model_accounts.dart';
import '../../domain/settings/model_settings.dart';
import 'app_database.dart';
import 'app_preferences_store.dart';
import 'model_display_store.dart';

/// 账户表的读写。凡是影响「当前配置」的写入都和版本递增放在同一个事务里。
class SqliteModelAccountStore implements ModelAccountStore {
  SqliteModelAccountStore(this.db);
  final AppDatabase db;

  ModelAccount _decode(ProviderAccountRow row, [ModelDisplay? display]) {
    QuotaSnapshot? quota;
    final payload = row.quotaPayload;
    if (payload != null) {
      // 额度缓存损坏不影响账户本身，丢弃后下次刷新重建。
      try {
        quota = QuotaSnapshot.fromJson(
          (jsonDecode(payload) as Map).cast<String, Object?>(),
        );
      } catch (_) {
        quota = null;
      }
    }
    return ModelAccount(
      id: row.id,
      display: row.product == ProviderKind.custom.wireId && display != null
          ? display
          : const ModelDisplay.empty(),
      profile: ModelProfile(
        model: row.model,
        product: ProviderKind.fromWire(row.product),
        region: ProviderRegion.values.byName(row.region),
        disableThinking: row.disableThinking,
        baseUrl: row.baseUrl,
      ),
      credentialRef: row.credentialRef,
      position: row.position,
      autoRoute: row.autoRoute,
      cooldownUntil: row.cooldownUntil == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              row.cooldownUntil!,
              isUtc: true,
            ),
      cooldownReason: row.cooldownReason,
      quota: quota,
    );
  }

  Future<ProviderAccountRow?> _row(String id) => (db.select(
    db.providerAccounts,
  )..where((r) => r.id.equals(id))).getSingleOrNull();

  /// Call inside the transaction that sends a request or commits its tools.
  Future<void> requireSelection(ModelProfile profile, {bool? automatic}) async {
    final config = await db.readConfiguration();
    if (config.version != profile.revision ||
        config.credentialRef == null ||
        config.profile.model != profile.model ||
        config.profile.product != profile.product ||
        config.profile.region != profile.region ||
        config.profile.baseUrl != profile.baseUrl ||
        config.profile.disableThinking != profile.disableThinking ||
        (automatic != null && !await allowsRouting(automatic))) {
      throw const ModelFailure(ModelFailureCode.configuration);
    }
  }

  /// Read inside the transaction that checks the active configuration.
  /// Excluding one account leaves the global mode and its revision unchanged.
  Future<bool> allowsRouting(bool automatic) async {
    final mode = await SqliteAppPreferencesStore(db).loadOrCreate();
    if (mode.autoRoute != automatic) return false;
    if (!automatic) return true;
    final id = await db.activeAccountId();
    return id != null && (await _row(id))?.autoRoute == true;
  }

  @override
  Future<ModelAccountsSnapshot> readAccounts() => db.transaction(_readAccounts);

  Future<ModelAccountsSnapshot> _readAccounts() async {
    final rows =
        await (db.select(db.providerAccounts)..orderBy([
              (r) => OrderingTerm.asc(r.position),
              (r) => OrderingTerm.asc(r.id),
            ]))
            .get();
    final displays = rows.any((r) => r.product == ProviderKind.custom.wireId)
        ? await ModelDisplayStore(db).read()
        : const <String, ModelDisplay>{};
    return ModelAccountsSnapshot(
      configuration: await db.readConfiguration(),
      accounts: [for (final row in rows) _decode(row, displays[row.id])],
      activeId: await db.activeAccountId(),
    );
  }

  @override
  Future<T> commitSelection<T>(
    Future<T> Function() select, {
    int? manualAtVersion,
    bool requireAutomatic = false,
  }) => db.transaction(() async {
    if (manualAtVersion != null || requireAutomatic) {
      final preferences = SqliteAppPreferencesStore(db);
      try {
        final current = await preferences.loadOrCreate();
        if ((requireAutomatic && !current.autoRoute) ||
            (manualAtVersion != null && current.version != manualAtVersion)) {
          throw const SettingsFailure(SettingsFailureCode.conflict);
        }
        if (manualAtVersion != null && current.autoRoute) {
          await preferences.update({
            'auto_route': false,
          }, expectedVersion: current.version);
        }
      } on PreferenceFailure catch (error) {
        throw SettingsFailure(
          error.code == PreferenceFailureCode.conflict
              ? SettingsFailureCode.conflict
              : SettingsFailureCode.storage,
        );
      }
    }
    return select();
  });

  @override
  Future<ModelAccountsSnapshot> saveAccount(
    ModelAccount account, {
    required ModelAccount? expectedAccount,
    required bool activate,
    required int expectedVersion,
    bool updateDisplay = false,
  }) => db.transaction(() async {
    final config = await db.readConfiguration();
    if (config.version != expectedVersion) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    final previous = await _row(account.id);
    // Inactive connections and display-only changes do not increment the
    // active model version. Compare the edited row within this transaction.
    final display = previous?.product == ProviderKind.custom.wireId
        ? (await ModelDisplayStore(db).read())[account.id]
        : null;
    final saved = previous == null ? null : _decode(previous, display);
    if (saved == null
        ? expectedAccount != null
        : !saved.matchesRow(expectedAccount)) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    if (account.credentialRef != null &&
        account.credentialRef != previous?.credentialRef) {
      await db.requireStagedCredential(account.credentialRef!);
    }
    final activeId = await db.activeAccountId();
    final profile = account.profile;
    final sameConnection =
        saved != null &&
        saved.matchesConnection(profile, account.credentialRef);
    if (profile.product == ProviderKind.custom && updateDisplay) {
      await ModelDisplayStore(db).put(account.id, account.display);
      if (!activate && sameConnection && saved.autoRoute == account.autoRoute) {
        return _readAccounts();
      }
    } else if (previous?.product == ProviderKind.custom.wireId &&
        profile.product != ProviderKind.custom) {
      await ModelDisplayStore(db).put(account.id, const ModelDisplay.empty());
    }
    // 新增可能等待系统存储。以事务里的列表为准，顺便整理旧版本留下的空位和同位。
    final position =
        previous?.position ?? await _compact((await _readAccounts()).accounts);
    final keepStatus =
        previous != null && previous.credentialRef == account.credentialRef;
    final keepCooldown =
        keepStatus && !ModelRouter.clearsModelCooldown(saved!, profile);
    await db
        .into(db.providerAccounts)
        .insertOnConflictUpdate(
          ProviderAccountsCompanion.insert(
            id: account.id,
            product: profile.product.wireId,
            region: profile.region.name,
            model: profile.model,
            baseUrl: Value(
              profile.descriptor.needsBaseUrl ? profile.baseUrl : null,
            ),
            disableThinking: profile.disableThinking,
            credentialRef: Value(account.credentialRef),
            position: position,
            autoRoute: account.autoRoute,
            // 观察数据由后台独立更新，不允许切换账户时用旧快照覆盖。
            cooldownUntil: Value(keepCooldown ? previous.cooldownUntil : null),
            cooldownReason: Value(
              keepCooldown ? previous.cooldownReason : null,
            ),
            quotaPayload: Value(keepStatus ? previous.quotaPayload : null),
          ),
        );
    // 名称、图标和路由资格不改变对话正在使用的配置。
    if (activeId == account.id ? !sameConnection : activate) {
      final next = expectedVersion + 1;
      await db.writeActiveConfiguration(
        ModelConfiguration(
          profile: profile.copyWith(revision: next),
          credentialRef: account.credentialRef,
          version: next,
        ),
        accountId: account.id,
      );
    }
    if (account.credentialRef != null) {
      await db.finishCleanup(account.credentialRef!);
    }
    if (previous?.credentialRef != account.credentialRef) {
      await db.releaseCredential(previous?.credentialRef);
    }
    if (config.credentialRef != account.credentialRef) {
      await db.releaseCredential(config.credentialRef);
    }
    return _readAccounts();
  });

  Future<int> _compact(List<ModelAccount> ordered) async {
    for (var i = 0; i < ordered.length; i++) {
      final row = ordered[i];
      if (row.position == i) continue;
      await (db.update(db.providerAccounts)..where((r) => r.id.equals(row.id)))
          .write(ProviderAccountsCompanion(position: Value(i)));
    }
    return ordered.length;
  }

  @override
  Future<ModelAccountsSnapshot> reorderAccounts(
    List<String> ids, {
    required ModelAccountsSnapshot expected,
  }) => db.transaction(() async {
    final before = await _readAccounts();
    before.requireUnchanged(expected);
    await _compact(before.orderedBy(ids));
    return _readAccounts();
  });

  @override
  Future<ModelAccountsSnapshot> removeAccount(
    String id, {
    required ModelAccountsSnapshot expected,
    required DateTime now,
  }) => db.transaction(() async {
    final before = await _readAccounts();
    before.requireUnchanged(expected);
    final row = before.byId(id);
    if (row == null) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    final rest = before.accounts.where((r) => r.id != id).toList();
    await (db.delete(db.providerAccounts)..where((r) => r.id.equals(id))).go();
    await ModelDisplayStore(db).put(id, const ModelDisplay.empty());
    await _compact(rest);
    if (before.activeId == id) {
      final fallback = ModelRouter.candidates(rest, now: now).firstOrNull;
      await db.writeActiveConfiguration(
        before.configurationFor(fallback),
        accountId: fallback?.id,
      );
    }
    await db.releaseCredential(row.credentialRef);
    return _readAccounts();
  });

  Future<ModelAccount> _observationTarget(String id) async {
    final row = await _row(id);
    if (row == null) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    return _decode(row);
  }

  @override
  Future<void> recordCooldown(
    String id, {
    DateTime? until,
    String? reason,
    ModelAccount? expectedAccount,
  }) => db.transaction(() async {
    final row = await _observationTarget(id);
    row.requireObservationTarget(expectedAccount, checkCooldown: true);
    await (db.update(db.providerAccounts)..where((r) => r.id.equals(id))).write(
      ProviderAccountsCompanion(
        cooldownUntil: Value(until?.toUtc().millisecondsSinceEpoch),
        cooldownReason: Value(until == null ? null : reason),
      ),
    );
  });

  @override
  Future<QuotaSnapshot> recordQuota(
    String id,
    QuotaSnapshot quota, {
    ModelAccount? queried,
    bool releaseQuotaCooldown = false,
  }) => db.transaction(() async {
    final row = await _observationTarget(id);
    final next = row.withObservedQuota(
      quota,
      queried: queried,
      releaseQuotaCooldown: releaseQuotaCooldown,
    );
    if (identical(row, next)) return row.quota!;
    await (db.update(db.providerAccounts)..where((r) => r.id.equals(id))).write(
      ProviderAccountsCompanion(
        quotaPayload: Value(jsonEncode(quota.toJson())),
        cooldownUntil: Value(
          next.cooldownUntil?.toUtc().millisecondsSinceEpoch,
        ),
        cooldownReason: Value(next.cooldownReason),
      ),
    );
    return quota;
  });

  /// 账户表任何变化都推送一次新快照（额度刷新、冷却、增删改）。
  @override
  Stream<ModelAccountsSnapshot> watch() {
    final changes = db
        .customSelect(
          'SELECT 1',
          readsFrom: {
            db.providerAccounts,
            db.providerConfigurations,
            db.appPreferenceRows,
          },
        )
        .watch();
    return changes.asyncMap((_) => readAccounts());
  }
}
