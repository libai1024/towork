import 'dart:async';

import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/ai/model_router.dart';
import 'package:towork/domain/ai/quota.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings.dart';

class FakeKeyVault implements KeyVault {
  final values = <String, String>{};
  bool failWrite = false;
  bool failDelete = false;
  bool failRead = false;
  @override
  Future<String?> read(String reference) async {
    if (failRead) throw const SettingsFailure(SettingsFailureCode.credentials);
    return values[reference];
  }

  @override
  Future<void> write(String reference, String secret) async {
    if (failWrite) throw const SettingsFailure(SettingsFailureCode.credentials);
    values[reference] = secret;
  }

  @override
  Future<void> delete(String reference) async {
    if (failDelete) {
      throw const SettingsFailure(SettingsFailureCode.credentials);
    }
    values.remove(reference);
  }
}

class FakeKimiGateway implements ModelGateway, ModelDirectory {
  Uri? directoryUri;
  int directoryCalls = 0;
  @override
  Future<List<String>> listModels(
    Uri endpoint, {
    required String apiKey,
    required ModelCancellation cancellation,
  }) async {
    directoryUri = endpoint;
    directoryCalls++;
    if (failure != null) throw failure!;
    return ['first-model', 'second-model'];
  }

  ModelRequest? request;
  int calls = 0;
  ModelFailure? failure;
  Completer<void>? waitForResponse;
  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    this.request = request;
    calls++;
    // Deliberately ignores cancellation to test stale-result protection.
    await waitForResponse?.future;
    if (failure != null) throw failure!;
    yield ModelCompleted(
      assistantMessage: {'role': 'assistant', 'content': 'OK'},
      finishReason: 'stop',
      usage: {'total_tokens': 9},
    );
  }
}

/// Widget tests use an in-memory contract fake; file persistence is separately
/// verified against real SQLite outside Flutter's virtual animation clock.
/// It mirrors the SQLite store: the active configuration row is always the
/// projection of one account.
class FakeKimiConfigurationStore
    implements ModelConfigurationStore, ModelAccountStore {
  ModelConfiguration configuration = ModelConfiguration.empty();
  final cleanup = <String>{};
  final accounts = <String, ModelAccount>{};
  String? activeId;
  final _changes = StreamController<ModelAccountsSnapshot>.broadcast();

  ModelAccountsSnapshot get _snapshot => ModelAccountsSnapshot(
    configuration: configuration,
    accounts: accounts.values.toList()
      ..sort((a, b) => a.position.compareTo(b.position)),
    activeId: activeId,
  );
  void _notify() => _changes.add(_snapshot);
  bool _referenced(String? reference) =>
      reference != null &&
      (configuration.credentialRef == reference ||
          accounts.values.any((a) => a.credentialRef == reference));
  void _release(String? reference) {
    if (reference != null && !_referenced(reference)) cleanup.add(reference);
  }

  @override
  Future<ModelConfiguration> readConfiguration() async => configuration;
  @override
  Future<void> stageCredential(String reference, {Duration? protection}) async {
    cleanup.add(reference);
  }

  @override
  Future<void> abandonCredential(String reference) async => _release(reference);

  @override
  Future<List<String>> pendingCleanup() async => cleanup.toList();
  @override
  Future<void> finishCleanup(String reference) async {
    cleanup.remove(reference);
  }

  @override
  Future<void> commit(
    ModelConfiguration next, {
    required int expectedVersion,
  }) async {
    if (configuration.version != expectedVersion) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    final old = configuration.credentialRef;
    configuration = next;
    final id = activeId ?? 'acct_primary';
    activeId = id;
    accounts[id] = ModelAccount(
      id: id,
      profile: next.profile,
      credentialRef: next.credentialRef,
      position: accounts[id]?.position ?? accounts.length,
      autoRoute: accounts[id]?.autoRoute ?? true,
    );
    cleanup.remove(next.credentialRef);
    if (old != next.credentialRef) _release(old);
    _notify();
  }

  @override
  Future<ModelAccountsSnapshot> readAccounts() async => _snapshot;
  @override
  Stream<ModelAccountsSnapshot> watch() => _changes.stream;

  @override
  Future<T> commitSelection<T>(
    Future<T> Function() select, {
    int? manualAtVersion,
    bool requireAutomatic = false,
  }) {
    if (manualAtVersion != null || requireAutomatic) {
      throw UnsupportedError('Use the SQLite fixture for persisted routing');
    }
    return select();
  }

  @override
  Future<ModelAccountsSnapshot> saveAccount(
    ModelAccount account, {
    required ModelAccount? expectedAccount,
    required bool activate,
    required int expectedVersion,
    bool updateDisplay = false,
  }) async {
    if (configuration.version != expectedVersion) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    final saved = accounts[account.id];
    if (saved == null
        ? expectedAccount != null
        : !saved.matchesRow(expectedAccount)) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    final sameConnection =
        saved != null &&
        saved.matchesConnection(account.profile, account.credentialRef);
    final previous = saved?.credentialRef;
    final old = configuration.credentialRef;
    if (saved == null) _compact(_snapshot.accounts);
    accounts[account.id] = previous != null && previous == account.credentialRef
        ? saved!.copyWith(
            profile: account.profile,
            clearCooldown: ModelRouter.clearsModelCooldown(
              saved,
              account.profile,
            ),
            display: updateDisplay ? account.display : saved.display,
            autoRoute: account.autoRoute,
          )
        : account.copyWith(position: saved?.position ?? accounts.length);
    if (activeId == account.id ? !sameConnection : activate) {
      configuration = _snapshot.configurationFor(account);
      activeId = account.id;
    }
    cleanup.remove(account.credentialRef);
    _release(previous);
    _release(old);
    _notify();
    return _snapshot;
  }

  void _compact(List<ModelAccount> ordered) {
    for (var i = 0; i < ordered.length; i++) {
      final row = ordered[i];
      accounts[row.id] = row.copyWith(position: i);
    }
  }

  @override
  Future<ModelAccountsSnapshot> reorderAccounts(
    List<String> ids, {
    required ModelAccountsSnapshot expected,
  }) async {
    final before = _snapshot;
    before.requireUnchanged(expected);
    _compact(before.orderedBy(ids));
    _notify();
    return _snapshot;
  }

  @override
  Future<ModelAccountsSnapshot> removeAccount(
    String id, {
    required ModelAccountsSnapshot expected,
    required DateTime now,
  }) async {
    final before = _snapshot;
    before.requireUnchanged(expected);
    final removed = accounts.remove(id);
    if (removed == null) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    final rest = _snapshot.accounts;
    _compact(rest);
    if (activeId == id) {
      final fallback = ModelRouter.candidates(rest, now: now).firstOrNull;
      configuration = before.configurationFor(fallback);
      activeId = fallback?.id;
    }
    _release(removed.credentialRef);
    _notify();
    return _snapshot;
  }

  @override
  Future<void> recordCooldown(
    String id, {
    DateTime? until,
    String? reason,
    ModelAccount? expectedAccount,
  }) async {
    final account = accounts[id];
    if (account == null) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    account.requireObservationTarget(expectedAccount, checkCooldown: true);
    accounts[id] = until == null
        ? account.copyWith(clearCooldown: true)
        : account.copyWith(cooldownUntil: until, cooldownReason: reason);
    _notify();
  }

  @override
  Future<QuotaSnapshot> recordQuota(
    String id,
    QuotaSnapshot quota, {
    ModelAccount? queried,
    bool releaseQuotaCooldown = false,
  }) async {
    final account = accounts[id];
    if (account == null) {
      throw const SettingsFailure(SettingsFailureCode.conflict);
    }
    final next = account.withObservedQuota(
      quota,
      queried: queried,
      releaseQuotaCooldown: releaseQuotaCooldown,
    );
    accounts[id] = next;
    if (!identical(next, account)) _notify();
    return next.quota!;
  }
}
