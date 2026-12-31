/// FC4 memory persistence boundary. SQLite stays authoritative; the store
/// enforces pause, epoch, topic-supersession, and ACT-R recall tracking so
/// late extraction tasks never revive deleted content and outdated rules do
/// not accumulate contradictory duplicates.
library;

/// [MemoryPersistence.update] 的保留哨兵：参数缺省时保持库内现值，显式值替换，
/// 显式 null 清除。
const Object keepMemoryExpiry = Object();
const Object keepMemoryField = Object();

enum MemoryPersistenceFailureCode {
  paused,
  epochChanged,
  validation,
  notFound,
  versionConflict,
  storage,
}

/// Safe for UI/logs; never carries user text or raw SQLite errors.
class MemoryPersistenceFailure implements Exception {
  const MemoryPersistenceFailure(this.code);
  final MemoryPersistenceFailureCode code;
  @override
  String toString() => 'MemoryPersistenceFailure(${code.name})';
}

enum MemoryPersistSource { manual, ai }

class PersistedMemory {
  const PersistedMemory({
    required this.id,
    required this.epoch,
    required this.kindId,
    required this.content,
    required this.source,
    this.sourceMessageId,
    this.sourceSessionId,
    this.sourceRecordId,
    required this.confidence,
    this.expiresAt,
    this.topicKey,
    this.scope = 'global',
    this.aliases = const [],
    this.pinned = false,
    this.supersededBy,
    this.useCount = 0,
    this.lastUsedAt,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id, kindId, content;
  final int epoch, version;
  final MemoryPersistSource source;
  final String? sourceMessageId, sourceSessionId, sourceRecordId;
  final double confidence;
  final DateTime? expiresAt;
  final String? topicKey;
  final String scope;
  final List<String> aliases;
  final bool pinned;
  final String? supersededBy;
  final int useCount;
  final DateTime? lastUsedAt;
  final DateTime createdAt, updatedAt;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;
  bool get isSuperseded => supersededBy != null;
}

class MemoryPersistenceWrite {
  const MemoryPersistenceWrite({
    required this.memoryId,
    required this.version,
    required this.epoch,
    this.supersededId,
    this.deduplicated = false,
  });
  final String memoryId;
  final int version, epoch;
  final String? supersededId;
  final bool deduplicated;
}

abstract interface class MemoryPersistence {
  Future<int> epoch();
  Future<bool> paused();

  /// Creates (or idempotently deduplicates / supersedes by [topicKey]) one
  /// memory. Paused vault rejects with [MemoryPersistenceFailureCode.paused];
  /// stale [expectedEpoch] rejects with [MemoryPersistenceFailureCode.epochChanged].
  Future<MemoryPersistenceWrite> remember({
    required String content,
    required String kindId,
    MemoryPersistSource source,
    String? sourceMessageId,
    String? sourceSessionId,
    String? sourceRecordId,
    double confidence,
    DateTime? expiresAt,
    String? topicKey,
    String scope,
    List<String> aliases,
    bool pinned,
    int? expectedEpoch,
  });

  Future<List<PersistedMemory>> list({
    bool includeDeleted,
    bool includeSuperseded,
  });

  /// Trilingual (`zh`/`ja`/`en`) Field-Weighted Okapi BM25 + ACT-R Base-Level
  /// Activation retrieval over live, non-expired, non-superseded memories.
  /// (Lexical + behavioral activation; dense vector search remains gated on FC4
  /// embedding model delivery.)
  Future<List<PersistedMemory>> search(
    String query, {
    int limit,
    Set<String> activeScopes,
  });

  /// Explicit edit with optimistic version check.
  Future<PersistedMemory> update(
    String id, {
    String? content,
    String? kindId,
    Object? expiresAt = keepMemoryExpiry,
    Object? topicKey = keepMemoryField,
    String? scope,
    List<String>? aliases,
    bool? pinned,
    int? expectedVersion,
  });

  /// Records purposeful context injection or recall so ACT-R base-level
  /// activation reinforces genuinely useful memories without inflating on list UI.
  Future<void> recordRecall(Iterable<String> ids);

  /// Soft delete advances the epoch, invalidating in-flight extraction tasks.
  Future<void> delete(String id, {int? expectedVersion});

  /// Clears every memory and advances the epoch.
  Future<void> clearAll({int? expectedEpoch});

  /// Pausing advances the epoch; unpausing does not.
  Future<void> setPaused(bool value);
}
