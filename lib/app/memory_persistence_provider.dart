import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local/memory_persistence.dart';
import '../domain/models/memory.dart';
import '../domain/repositories/memory_persistence.dart';
import 'app_preferences_provider.dart';
import 'local_database_provider.dart';
import 'local_workspace_session.dart';
import 'providers.dart';

/// Null in demo mode; production memory lives in SQLite via v11 persistence.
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
    final kind = MemoryKind.builtIn
        .where((k) => k.id == record.kindId)
        .firstOrNull;
    return MemoryEntry(
      id: record.id,
      content: record.content,
      type: MemoryKind.resolve(record.kindId)?.semanticType ?? MemoryType.fact,
      customTypeId: kind == null ? record.kindId : null,
      source: record.source == MemoryPersistSource.ai
          ? MemorySource.ai
          : MemorySource.manual,
      reviewStatus: record.reviewStatus,
      occurredAt: record.occurredAt,
      entities: record.entities,
      sourceMessageId: record.sourceMessageId,
      sourceSessionId: record.sourceTarget.sessionId ?? record.sourceSessionId,
      sourceSessionTitle: record.sourceTarget.sessionTitle,
      sourceTodoId: record.sourceTodoId,
      sourceRecordId: record.sourceRecordId,
      sourceCaptureId: record.sourceCaptureId,
      sourceTarget: record.sourceTarget,
      confidence: record.confidence,
      expiresAt: record.expiresAt,
      topicKey: record.topicKey,
      scope: record.scope,
      aliases: record.aliases,
      pinned: record.pinned,
      useCount: record.useCount,
      lastUsedAt: record.lastUsedAt,
      supersededBy: record.supersededBy,
      correction: record.replaces != null,
      version: record.version,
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
    DateTime? occurredAt,
    List<MemoryEntityRef> entities = const [],
    DateTime? expiresAt,
    String? topicKey,
    String scope = 'global',
    List<String> aliases = const [],
    bool pinned = false,
  }) async {
    final kindId = customTypeId ?? type.name;
    final write = await _persistence.remember(
      content: content,
      kindId: kindId,
      occurredAt: occurredAt,
      entities: entities,
      expiresAt: expiresAt,
      topicKey: topicKey,
      scope: scope,
      aliases: aliases,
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
      occurredAt: entry.occurredAt,
      expiresAt: entry.expiresAt,
      pinned: entry.pinned,
      expectedVersion: entry.version,
    );
    await load();
  }

  /// Submits a versioned batch confirm or discard. Reloads the latest list on
  /// both success and conflict so stale views refresh immediately.
  Future<void> reviewBatch(
    List<MemoryVersionTarget> targets,
    MemoryReviewDecision decision,
  ) async {
    try {
      await _persistence.reviewBatch(
        targets,
        decision: decision,
        expectedEpoch: _epoch,
      );
      await load();
    } catch (_) {
      try {
        await load();
      } catch (_) {}
      rethrow;
    }
  }

  Future<MemorySourceTarget> resolveSource(String id) async {
    final resolved = await _persistence.resolveSource(id);
    final current = state.where((e) => e.id == id).firstOrNull;
    if (current?.sourceTarget?.available != resolved.available) {
      await load();
    }
    return resolved;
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
        // Pausing advances the epoch. Refresh the open inbox before its next
        // versioned action, including discards that remain available while paused.
        if (alive && ref.exists(memoryVaultProvider)) {
          await ref.read(memoryVaultProvider).valueOrNull?.load();
        }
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
