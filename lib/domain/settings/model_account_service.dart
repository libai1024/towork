import 'dart:math';

import '../ai/model_gateway.dart';
import '../ai/model_router.dart';
import '../ai/quota.dart';
import 'model_accounts.dart';
import 'model_settings.dart';
import 'model_settings_service.dart';

/// 路由换用账户后的结果：换到了谁、原来那个为什么被跳过。
class RouteSwitch {
  const RouteSwitch(this.account, this.credential);
  final ModelAccount account;
  final ModelRuntimeCredential credential;
}

/// 多账户管理：保存、切换、删除、额度刷新、冷却与路由。
///
/// 所有写入都借用 [ModelSettingsService] 的串行队列，保持「同一时刻只有
/// 一个前台写者」。Key 只进系统安全存储，这里只传引用。
class ModelAccountService {
  ModelAccountService(
    this.settings,
    this.store, {
    this.quotas,
    DateTime Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().toUtc());

  final ModelSettingsService settings;
  final ModelAccountStore store;
  final QuotaGateway? quotas;
  final DateTime Function() _clock;

  static String _newId() {
    final random = Random.secure();
    return 'acct_${List.generate(12, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
  }

  Stream<ModelAccountsSnapshot> watch() => store.watch();

  Future<ModelAccountsSnapshot> load() => settings.exclusive(() async {
    await settings.sweepCredentials();
    return store.readAccounts();
  });

  /// 新建（[id] 为空）或修改账户。
  ///
  /// 换了服务商或区域必须重新填 Key：Key 不会悄悄跟到另一个端点。
  Future<ModelAccountsSnapshot> save({
    String? id,
    ModelAccount? expectedAccount,
    required ModelProfile profile,
    String? newKey,
    bool activate = false,
    bool? autoRoute,
    ModelDisplay? display,
  }) => settings.exclusive(() async {
    final before = await store.readAccounts();
    final existing = id == null ? null : before.byId(id);
    if ((id != null && existing == null) ||
        (expectedAccount != null && !expectedAccount.matchesEditor(existing))) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    final key = newKey?.trim();
    if (key != null && !ModelSettingsService.isPlausibleKey(key)) {
      throw const SettingsFailure(SettingsFailureCode.validation);
    }
    final endpointChanged =
        existing != null &&
        (existing.profile.product != profile.product ||
            existing.profile.region != profile.region ||
            existing.profile.baseUrl != profile.baseUrl);
    if (key == null && (existing == null || endpointChanged)) {
      throw const SettingsFailure(SettingsFailureCode.missingKey);
    }
    final saved = await settings.withCredential(
      previous: existing?.credentialRef,
      replacement: key,
      commit: (reference) {
        final account = ModelAccount(
          id: existing?.id ?? _newId(),
          profile: profile,
          display: profile.product == ProviderKind.custom
              ? display ?? existing?.display ?? const ModelDisplay.empty()
              : const ModelDisplay.empty(),
          credentialRef: reference,
          position: existing?.position ?? before.accounts.length,
          autoRoute: autoRoute ?? existing?.autoRoute ?? true,
        );
        return store.saveAccount(
          account,
          expectedAccount: existing,
          updateDisplay: display != null,
          // A migrated configuration without a key is not a usable account.
          activate:
              activate ||
              !before.hasCredentials ||
              (existing == null && before.active == null),
          expectedVersion: before.configuration.version,
        );
      },
    );
    await settings.sweepCredentials();
    return saved;
  });

  /// 切换当前账户，可同时换模型。已经是当前且模型未变时不做任何事。
  Future<ModelAccountsSnapshot> activate(
    String id, {
    String? model,
    bool? disableThinking,
    ModelAccountsSnapshot? expected,
  }) => settings.exclusive(
    () => _activate(
      id,
      model: model,
      disableThinking: disableThinking,
      expected: expected,
    ),
  );

  /// Acquire the settings queue before the database transaction, so an
  /// earlier edit can finish its own write without waiting for this selection.
  Future<void> selectManual(
    String id, {
    required int preferenceVersion,
    ModelAccountsSnapshot? expected,
    String? model,
  }) => settings.exclusive(
    () => store.commitSelection<void>(() async {
      await _activate(id, model: model, expected: expected);
    }, manualAtVersion: preferenceVersion),
  );

  Future<ModelAccountsSnapshot> _activate(
    String id, {
    String? model,
    bool? disableThinking,
    ModelAccountsSnapshot? expected,
    ModelAccountsSnapshot? checked,
  }) async {
    final before = checked ?? await store.readAccounts();
    if (expected != null) before.requireUnchanged(expected);
    final account = before.byId(id);
    if (account == null) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    if (!account.hasCredential) {
      throw const SettingsFailure(SettingsFailureCode.missingKey);
    }
    final nextModel = model?.trim();
    final changed =
        (nextModel != null && nextModel != account.profile.model) ||
        (disableThinking != null &&
            disableThinking != account.profile.disableThinking);
    if (before.activeId == id && !changed) return before;
    return store.saveAccount(
      changed
          ? account.copyWith(
              profile: account.profile.copyWith(
                model: nextModel,
                disableThinking: disableThinking,
              ),
            )
          : account,
      expectedAccount: account,
      activate: true,
      expectedVersion: before.configuration.version,
    );
  }

  Future<ModelAccountsSnapshot> setAutoRoute(
    String id,
    bool enabled, {
    ModelAccount? expectedAccount,
  }) => settings.exclusive(() async {
    final before = await store.readAccounts();
    final account = before.byId(id);
    if (account == null ||
        (expectedAccount != null && !account.matchesRow(expectedAccount))) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    if (account.autoRoute == enabled) return before;
    return store.saveAccount(
      account.copyWith(autoRoute: enabled),
      expectedAccount: account,
      activate: false,
      expectedVersion: before.configuration.version,
    );
  });

  /// 按给定顺序重排优先级。进入写入队列前就固定调用者选定的顺序。
  Future<ModelAccountsSnapshot> reorder(
    List<String> ids, {
    ModelAccountsSnapshot? expected,
  }) {
    final order = List<String>.unmodifiable(ids);
    return settings.exclusive(
      () async => store.reorderAccounts(
        order,
        expected: expected ?? await store.readAccounts(),
      ),
    );
  }

  Future<ModelAccountsSnapshot> remove(
    String id, {
    ModelAccountsSnapshot? expected,
  }) => settings.exclusive(() async {
    final after = await store.removeAccount(
      id,
      expected: expected ?? await store.readAccounts(),
      now: _clock(),
    );
    await settings.sweepCredentials();
    return after;
  });

  Future<String> _secret(ModelAccount account) async {
    final reference = account.credentialRef;
    final secret = reference == null
        ? null
        : await settings.vault.read(reference);
    if (secret == null || secret.isEmpty) {
      throw const SettingsFailure(SettingsFailureCode.missingKey);
    }
    return secret;
  }

  /// 用已保存的 Key 发一次最小请求，确认账户可用。
  Future<ModelCompleted> test(String id, ModelCancellation cancellation) async {
    final (account, secret) = await settings.exclusive(() async {
      final account = (await store.readAccounts()).byId(id);
      if (account == null) {
        throw const SettingsFailure(SettingsFailureCode.conflict);
      }
      return (account, await _secret(account));
    });
    return settings.testDraft(
      profile: account.profile,
      cancellation: cancellation,
      key: secret,
    );
  }

  /// 测试尚未保存的草稿。没填新 Key 时，只有端点没变才沿用账户已存的 Key。
  Future<ModelCompleted> testDraft({
    String? id,
    required ModelProfile profile,
    required ModelCancellation cancellation,
    String? key,
  }) async {
    final secret = await _draftKey(
      id,
      profile.product,
      profile.region,
      profile.baseUrl,
      key,
    );
    return settings.testDraft(
      profile: profile,
      cancellation: cancellation,
      key: secret,
    );
  }

  Future<String> _draftKey(
    String? id,
    ProviderKind product,
    ProviderRegion region,
    String? baseUrl,
    String? key,
  ) async {
    var secret = key?.trim();
    if (secret == null || secret.isEmpty) {
      secret = await settings.exclusive<String>(() async {
        final account = id == null
            ? null
            : (await store.readAccounts()).byId(id);
        if (account == null ||
            account.profile.product != product ||
            account.profile.region != region ||
            account.profile.baseUrl != baseUrl) {
          throw const SettingsFailure(SettingsFailureCode.missingKey);
        }
        return _secret(account);
      });
    }
    if (!ModelSettingsService.isPlausibleKey(secret)) {
      throw const SettingsFailure(SettingsFailureCode.validation);
    }
    return secret;
  }

  Future<List<String>> availableModels({
    String? id,
    required ProviderKind product,
    required ProviderRegion region,
    String? baseUrl,
    String? key,
    required ModelCancellation cancellation,
  }) async {
    final descriptor = ProviderCatalog.of(product);
    final resolvedBase = descriptor.baseFor(region, customBase: baseUrl);
    final directory = settings.gateway;
    if (!ModelProfile.isValidCustomBaseUrl(resolvedBase) ||
        directory is! ModelDirectory) {
      throw const ModelFailure(ModelFailureCode.configuration);
    }
    final secret = await _draftKey(id, product, region, baseUrl, key);
    if (cancellation.isCancelled) {
      throw const ModelFailure(ModelFailureCode.cancelled);
    }
    return (directory as ModelDirectory).listModels(
      descriptor.resolve(region, 'models', customBase: baseUrl),
      apiKey: secret,
      cancellation: cancellation,
    );
  }

  /// 向服务商查询额度并缓存。没有额度接口的服务商抛 configuration。
  Future<QuotaSnapshot> refreshQuota(
    String id, {
    ModelAccount? expectedAccount,
  }) async {
    final gateway = quotas;
    if (gateway == null) {
      throw const ModelFailure(ModelFailureCode.configuration);
    }
    final (account, secret) = await settings.exclusive(() async {
      final account = (await store.readAccounts()).byId(id);
      if (account == null) {
        throw const SettingsFailure(SettingsFailureCode.conflict);
      }
      account.requireObservationTarget(expectedAccount);
      return (account, await _secret(account));
    });
    final now = _clock();
    final quota = await gateway.fetch(
      account.profile,
      apiKey: secret,
      now: now,
    );
    // A request can cross a reset. Do not replace a usable cache or lift
    // a cooldown when no returned reading still applies.
    final current = quota.currentAt(_clock());
    if (!current.hasModelReading) {
      throw const ModelFailure(ModelFailureCode.protocol);
    }
    return store.recordQuota(
      id,
      current,
      queried: account,
      releaseQuotaCooldown:
          account.coolingAt(now) &&
          ModelRouter.isQuotaReason(account.cooldownReason),
    );
  }

  /// 只有额度不足遵循额度窗口的重置时间。其他故障各自冷却。
  Future<void> penalize(
    String id,
    FailoverAdvice advice, {
    ModelAccount? expectedAccount,
  }) async {
    final now = _clock();
    final account = (await store.readAccounts()).byId(id);
    if (account == null) return;
    account.requireObservationTarget(expectedAccount, checkCooldown: true);
    var until = now.add(advice.cooldown);
    final recovers = account.quota?.currentAt(now).recoversAt;
    if (ModelRouter.isQuotaReason(advice.reason) &&
        recovers != null &&
        recovers.isAfter(now)) {
      until = recovers;
    }
    await store.recordCooldown(
      id,
      until: until,
      reason: advice.reason,
      expectedAccount: account,
    );
  }

  Future<void> clearCooldown(String id, {ModelAccount? expectedAccount}) =>
      store.recordCooldown(id, expectedAccount: expectedAccount);

  /// 路由：挑一个能用的账户并切换过去，返回它的运行凭据。
  ///
  /// [exclude] 是本轮已经试过的账户。没有候选时返回 null，由调用方
  /// 如实报告失败，绝不假装成功。
  Future<RouteSwitch?> route({
    bool needsVision = false,
    Set<String> exclude = const {},
    int? expectedVersion,
    bool requireAutomatic = false,
    ModelCancellation? cancellation,
    Future<bool> Function()? canActivate,
  }) => settings.exclusive(() async {
    final skipped = {...exclude};
    final secrets = <String, String>{};
    ModelAccountsSnapshot? initial;
    // Each pass either returns or reads one previously untried account.
    // Do not hold a database transaction open during a vault read.
    while (cancellation?.isCancelled != true) {
      ModelAccount? needsKey;
      final result = await store.commitSelection<RouteSwitch?>(() async {
        final current = await store.readAccounts();
        if (expectedVersion != null &&
            current.configuration.version != expectedVersion) {
          throw const SettingsFailure(SettingsFailureCode.conflict);
        }
        // Cosmetic edits and quota observations may race with this read.
        // Connection, priority and manual routing changes require a new send.
        if (initial != null) {
          current.requireUnchanged(initial!, includeDisplay: false);
        }
        initial ??= current;
        final winner = ModelRouter.candidates(
          current.accounts,
          now: _clock(),
          needsVision: needsVision,
          exclude: skipped,
        ).firstOrNull;
        if (winner == null || cancellation?.isCancelled == true) return null;
        final secret = secrets[winner.id];
        if (secret == null) {
          needsKey = winner;
          return null;
        }
        // Run the caller's local guard in the same transaction as activation.
        if (canActivate != null && !await canActivate()) return null;
        if (cancellation?.isCancelled == true) return null;
        final after = await _activate(winner.id, checked: current);
        return RouteSwitch(
          after.byId(winner.id)!,
          ModelRuntimeCredential(after.configuration, secret),
        );
      }, requireAutomatic: requireAutomatic);
      final account = needsKey;
      if (account == null) return result;
      try {
        secrets[account.id] = await _secret(account);
      } on SettingsFailure {
        skipped.add(account.id);
      }
    }
    return null;
  });
}
