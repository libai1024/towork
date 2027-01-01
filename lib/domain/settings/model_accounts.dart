import '../ai/model_gateway.dart';
import '../ai/quota.dart';
import 'model_settings.dart';

/// Local presentation only. The original model IDs remain case-sensitive.
class ModelDisplay {
  const ModelDisplay.empty() : name = '', icons = const {};

  ModelDisplay({String name = '', Map<String, String> icons = const {}})
    : name = name.trim(),
      icons = Map.unmodifiable(icons);

  final String name;
  final Map<String, String> icons;
  bool get isEmpty => name.isEmpty && icons.isEmpty;

  bool matches(ModelDisplay other) =>
      name == other.name &&
      icons.length == other.icons.length &&
      icons.entries.every((entry) => other.icons[entry.key] == entry.value);
}

/// 一个已保存的模型账户：服务商 + 模型 + 自己的 Key（只存引用）。
/// 可以保存多个，其中一个是当前使用的。
class ModelAccount {
  ModelAccount({
    required this.id,
    required this.profile,
    this.credentialRef,
    this.position = 0,
    this.autoRoute = true,
    this.cooldownUntil,
    this.cooldownReason,
    this.quota,
    this.display = const ModelDisplay.empty(),
  }) {
    if (id.isEmpty || id.length > 80 || position < 0) {
      throw const SettingsFailure(SettingsFailureCode.validation);
    }
  }

  final String id;

  /// 这里的 revision 没有意义；激活时由当前配置版本重新赋值。
  final ModelProfile profile;
  final ModelDisplay display;
  final String? credentialRef;

  /// 路由优先级，越小越优先。
  final int position;

  /// 是否参与自动路由。关闭后只能手动选用。
  final bool autoRoute;

  /// 冷却到这个时间之前，路由不会选它（额度用尽、Key 失效等）。
  final DateTime? cooldownUntil;
  final String? cooldownReason;

  /// 最近一次查询到的额度，启动时先显示它再刷新。
  final QuotaSnapshot? quota;

  bool get hasCredential => credentialRef != null;
  ProviderDescriptor get descriptor => profile.descriptor;

  bool matchesConnection(ModelProfile other, String? reference) =>
      credentialRef == reference &&
      profile.product == other.product &&
      profile.region == other.region &&
      profile.baseUrl == other.baseUrl &&
      profile.model == other.model &&
      profile.disableThinking == other.disableThinking;

  /// An editor owns the connection and its labels. A background quota check
  /// or a priority change must not invalidate a user's unsaved draft.
  bool matchesEditor(ModelAccount? original) =>
      original != null &&
      id == original.id &&
      matchesConnection(original.profile, original.credentialRef) &&
      display.matches(original.display);

  /// A full row write also carries manual-routing and priority fields.
  bool matchesRow(ModelAccount? original, {bool includeDisplay = true}) =>
      original != null &&
      id == original.id &&
      position == original.position &&
      autoRoute == original.autoRoute &&
      matchesConnection(original.profile, original.credentialRef) &&
      (!includeDisplay || display.matches(original.display));

  bool matchesCooldown(ModelAccount other) =>
      cooldownUntil?.millisecondsSinceEpoch ==
          other.cooldownUntil?.millisecondsSinceEpoch &&
      cooldownReason == other.cooldownReason;

  /// 状态观测可能跨越网络等待。改名和排序无关，换过连接或密钥就必须丢弃结果。
  void requireObservationTarget(
    ModelAccount? expected, {
    bool checkCooldown = false,
  }) {
    if (expected != null &&
        (id != expected.id ||
            !matchesConnection(expected.profile, expected.credentialRef) ||
            (checkCooldown && !matchesCooldown(expected)))) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
  }

  ModelAccount withObservedQuota(
    QuotaSnapshot incoming, {
    ModelAccount? queried,
    bool releaseQuotaCooldown = false,
  }) {
    requireObservationTarget(queried);
    final cached = quota;
    if (cached != null && cached.fetchedAt.isAfter(incoming.fetchedAt)) {
      return this;
    }
    return copyWith(
      quota: incoming,
      clearCooldown:
          releaseQuotaCooldown &&
          !incoming.exhausted &&
          incoming.currentAt(incoming.fetchedAt).hasModelReading &&
          queried != null &&
          matchesCooldown(queried),
    );
  }

  bool coolingAt(DateTime now) =>
      cooldownUntil != null && cooldownUntil!.isAfter(now);

  ModelAccount copyWith({
    ModelProfile? profile,
    ModelDisplay? display,
    String? credentialRef,
    bool clearCredential = false,
    int? position,
    bool? autoRoute,
    DateTime? cooldownUntil,
    String? cooldownReason,
    bool clearCooldown = false,
    QuotaSnapshot? quota,
  }) => ModelAccount(
    id: id,
    profile: profile ?? this.profile,
    display: display ?? this.display,
    credentialRef: clearCredential ? null : credentialRef ?? this.credentialRef,
    position: position ?? this.position,
    autoRoute: autoRoute ?? this.autoRoute,
    cooldownUntil: clearCooldown ? null : cooldownUntil ?? this.cooldownUntil,
    cooldownReason: clearCooldown
        ? null
        : cooldownReason ?? this.cooldownReason,
    quota: quota ?? this.quota,
  );
}

/// 账户列表 + 当前配置的一致快照。
class ModelAccountsSnapshot {
  ModelAccountsSnapshot({
    required this.configuration,
    required List<ModelAccount> accounts,
    this.activeId,
  }) : accounts = List.unmodifiable(accounts);

  final ModelConfiguration configuration;
  final List<ModelAccount> accounts;
  final String? activeId;

  ModelAccount? get active {
    for (final account in accounts) {
      if (account.id == activeId) return account;
    }
    return null;
  }

  /// A legacy row can outlive its key. Preserve it for editing, but do not
  /// present it as a connected model.
  ModelAccount? get connectedActive {
    final row = active;
    return row?.hasCredential == true ? row : null;
  }

  bool get hasCredentials => accounts.any((row) => row.hasCredential);

  /// 比较用户在菜单里看到的列表。后台刷新的冷却和额度不影响确认。
  void requireUnchanged(
    ModelAccountsSnapshot expected, {
    bool includeDisplay = true,
  }) {
    if (configuration.version != expected.configuration.version ||
        activeId != expected.activeId ||
        accounts.length != expected.accounts.length) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    for (var i = 0; i < accounts.length; i++) {
      if (!accounts[i].matchesRow(
        expected.accounts[i],
        includeDisplay: includeDisplay,
      )) {
        throw const SettingsFailure(SettingsFailureCode.conflict);
      }
    }
  }

  /// 允许只列出一部分，剩余账户保持相对顺序。重复和失效的 ID
  /// 都不能悄悄影响其他账户的优先级。
  List<ModelAccount> orderedBy(List<String> ids) {
    if (ids.toSet().length != ids.length) {
      throw const SettingsFailure(SettingsFailureCode.validation);
    }
    final rest = {for (final account in accounts) account.id: account};
    final result = <ModelAccount>[];
    for (final id in ids) {
      final row = rest.remove(id);
      if (row == null) {
        throw const SettingsFailure(SettingsFailureCode.conflict);
      }
      result.add(row);
    }
    return [...result, ...rest.values];
  }

  /// 删除最后一个账户时也清空自定义端点，避免旧网址留在当前配置。
  ModelConfiguration configurationFor(ModelAccount? account) {
    final version = configuration.version + 1;
    final profile = account?.profile ?? ModelConfiguration.empty().profile;
    return ModelConfiguration(
      profile: profile.copyWith(revision: version),
      credentialRef: account?.credentialRef,
      version: version,
    );
  }

  ModelAccount? byId(String id) {
    for (final account in accounts) {
      if (account.id == id) return account;
    }
    return null;
  }
}

/// 账户的持久化。每个写操作在一个事务里同时维护「当前配置」的版本，
/// 所以正在执行的对话能察觉配置已变化。Key 本身不经过这里。
abstract interface class ModelAccountStore {
  Future<ModelAccountsSnapshot> readAccounts();

  /// 账户、当前配置、额度或冷却任何一项变化都推送一次新快照。
  Stream<ModelAccountsSnapshot> watch();

  /// Commit a routing choice and its preference check in one transaction.
  /// The callback may read and activate accounts, but must not access the vault.
  Future<T> commitSelection<T>(
    Future<T> Function() select, {
    int? manualAtVersion,
    bool requireAutomatic = false,
  });

  /// 新建或更新账户。[activate] 为真时把它设为当前配置。
  /// 事务内以已保存行的观测为准。换密钥清空额度和冷却，换模型仅解除
  /// 上一模型特有的冷却。写入者不必复制或预先清理观测数据。
  Future<ModelAccountsSnapshot> saveAccount(
    ModelAccount account, {
    required ModelAccount? expectedAccount,
    required bool activate,
    required int expectedVersion,
    bool updateDisplay = false,
  });

  /// 只更新优先级，整个列表同时生效。
  Future<ModelAccountsSnapshot> reorderAccounts(
    List<String> ids, {
    required ModelAccountsSnapshot expected,
  });

  /// 删除和重新编号时，按事务内最新状态挑选允许自动接替的账户。
  Future<ModelAccountsSnapshot> removeAccount(
    String id, {
    required ModelAccountsSnapshot expected,
    required DateTime now,
  });

  /// 冷却与额度是观测数据，不改变配置版本。
  Future<void> recordCooldown(
    String id, {
    DateTime? until,
    String? reason,
    ModelAccount? expectedAccount,
  });
  Future<QuotaSnapshot> recordQuota(
    String id,
    QuotaSnapshot quota, {
    ModelAccount? queried,
    bool releaseQuotaCooldown = false,
  });
}
