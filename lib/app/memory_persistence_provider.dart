import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local/memory_persistence.dart';
import '../domain/models/memory.dart';
import '../domain/repositories/memory_persistence.dart';
import 'app_preferences_provider.dart';
import 'local_database_provider.dart';
import 'local_workspace_session.dart';
import 'providers.dart';

/// Null in demo mode; production memory lives in SQLite via v14 persistence.
final memoryPersistenceProvider = FutureProvider<MemoryPersistence?>((
  ref,
) async {
  final session = ref.watch(localWorkspaceSessionProvider);
  if (session == null) return null;
  final db = await ref.watch(localDatabaseProvider.future);
  return SqliteMemoryPersistence(db);
});

/// Production memory state over [MemoryPersistence]. The demo page keeps its
/// in-memory store; this controller exposes awaits so failures surface to the
/// caller instead of silently reverting the list.
class MemoryVaultController extends StateNotifier<List<MemoryEntry>> {
  MemoryVaultController(this._persistence) : super(const []);
  final MemoryPersistence _persistence;

  final _versions = <String, int>{};
  int _epoch = 0;

  static String _kindId(MemoryEntry entry) =>
      entry.customTypeId ?? entry.type.name;

  MemoryEntry _entry(PersistedMemory record) {
    final builtIn = MemoryKind.builtIn
        .where((k) => k.id == record.kindId)
        .firstOrNull;
    final subKind = MemoryKind.todoSubKinds
        .where((k) => k.id == record.kindId)
        .firstOrNull;
    return MemoryEntry(
      id: record.id,
      content: record.content,
      type: builtIn?.semanticType ?? subKind?.semanticType ?? MemoryType.fact,
      customTypeId: builtIn == null ? record.kindId : null,
      source: record.source == MemoryPersistSource.ai
          ? MemorySource.ai
          : MemorySource.manual,
      sourceSessionId: record.sourceSessionId,
      confidence: record.confidence,
      expiresAt: record.expiresAt,
      topicKey: record.topicKey,
      scope: record.scope,
      aliases: record.aliases,
      pinned: record.pinned,
      supersededBy: record.supersededBy,
      useCount: record.useCount,
      lastUsedAt: record.lastUsedAt,
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
    );
  }

  Future<void> load() async {
    final records = await _persistence.list();
    _versions
      ..clear()
      ..addAll({for (final r in records) r.id: r.version});
    _epoch = await _persistence.epoch();
    state = [for (final r in records) _entry(r)];
  }

  int? versionOf(String id) => _versions[id];
  int get epoch => _epoch;

  Future<MemoryEntry> addManual({
    required String content,
    required MemoryType type,
    String? customTypeId,
    DateTime? expiresAt,
    bool pinned = false,
  }) async {
    final kindId = customTypeId ?? type.name;
    final write = await _persistence.remember(
      content: content,
      kindId: kindId,
      expiresAt: expiresAt,
      pinned: pinned,
    );
    await load();
    return state.firstWhere((e) => e.id == write.memoryId);
  }

  Future<void> updateEntry(MemoryEntry entry) async {
    await _persistence.update(
      entry.id,
      content: entry.content,
      kindId: _kindId(entry),
      expiresAt: entry.expiresAt,
      topicKey: entry.topicKey,
      scope: entry.scope,
      aliases: entry.aliases,
      pinned: entry.pinned,
      expectedVersion: _versions[entry.id],
    );
    await load();
  }

  /// Production undo re-remembers the content under a new id; epoch guards in
  /// the persistence layer keep this from reviving cleared content.
  Future<void> remove(String id) async {
    await _persistence.delete(id, expectedVersion: _versions[id]);
    await load();
  }

  Future<int> clearAll() async {
    final count = state.length;
    await _persistence.clearAll();
    await load();
    return count;
  }
}

/// Null in demo mode — the page then keeps the in-memory repository.
final memoryVaultProvider = FutureProvider<MemoryVaultController?>((ref) async {
  final persistence = ref.watch(memoryPersistenceProvider).valueOrNull;
  if (persistence == null) return null;
  final controller = MemoryVaultController(persistence);
  ref.onDispose(controller.dispose);
  final session = ref.watch(localWorkspaceSessionProvider);
  final subscription = session?.events.listen((_) => controller.load());
  ref.onDispose(() => subscription?.cancel());
  await controller.load();
  return controller;
});

/// Both screens share the same vault state in production. The legacy
/// preference is only used by the in-memory workspace without a vault.
final memoryPausedViewProvider = FutureProvider<bool>((ref) async {
  final legacy = ref.watch(memoryPausedProvider);
  final persistence = await ref.watch(memoryPersistenceProvider.future);
  return persistence == null ? legacy : persistence.paused();
});

final setMemoryPausedProvider = Provider<Future<void> Function(bool)>((ref) {
  var pending = Future<void>.value();
  var alive = true;
  ref.onDispose(() => alive = false);
  return (value) {
    final stored = ref.read(memoryPersistenceProvider.future);
    final preferences = ref.read(appPreferencesControllerProvider);
    final operation = pending.then((_) async {
      final persistence = await stored;
      if (persistence == null) {
        await preferences.save({'memory_paused': value});
      } else {
        await persistence.setPaused(value);
      }
      if (alive) ref.invalidate(memoryPausedViewProvider);
    });
    pending = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  };
});
