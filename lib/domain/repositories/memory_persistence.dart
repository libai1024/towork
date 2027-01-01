/// FC4 memory persistence boundary. SQLite stays authoritative; the store
/// enforces pause and epoch semantics so late extraction tasks can never
/// revive deleted content. (The in-memory demo MemoryStore is a separate type.)
library;

import '../models/memory.dart';

export '../models/memory.dart'
    show
        MemoryEntityRef,
        MemoryReviewStatus,
        MemorySourceKind,
        MemorySourceTarget;

/// [MemoryPersistence.update] 的 expiresAt 保留哨兵：参数缺省时保持库内
/// 现值，显式 DateTime 替换，显式 null 清除。
const Object keepMemoryField = Object();
const Object keepMemoryExpiry = Object();

/// [MemoryPersistence.update] 的 occurredAt 保留哨兵：参数缺省时保持库内
/// 现值，显式 DateTime 替换，显式 null 清除为未知。
const Object keepMemoryOccurredAt = Object();

enum MemoryPersistenceFailureCode {
  paused,
  epochChanged,
  validation,
  notFound,
  versionConflict,
  sourceUnavailable,
  storage,
}

enum MemoryReviewDecision { confirm, discard }

typedef MemoryVersionTarget = ({String id, int expectedVersion});

enum MemoryConflictReason { modified, deletedOrReviewed, sourceUnavailable }

class MemoryItemConflict {
  const MemoryItemConflict({
    required this.id,
    required this.reason,
    required this.expectedVersion,
    this.currentVersion,
    this.currentContent,
    this.currentStatus,
  });

  final String id;
  final MemoryConflictReason reason;
  final int expectedVersion;
  final int? currentVersion;
  final String? currentContent;
  final MemoryReviewStatus? currentStatus;
}

/// Safe for UI/logs; [toString] never carries user text or raw SQLite errors.
class MemoryPersistenceFailure implements Exception {
  const MemoryPersistenceFailure(this.code, {this.conflicts = const []});
  final MemoryPersistenceFailureCode code;
  final List<MemoryItemConflict> conflicts;
  @override
  String toString() => 'MemoryPersistenceFailure(${code.name})';
}

enum MemoryPersistSource { manual, ai }

class PersistedMemory {
  PersistedMemory({
    required this.id,
    required this.epoch,
    required this.kindId,
    required this.content,
    required this.source,
    this.reviewStatus = MemoryReviewStatus.confirmed,
    this.occurredAt,
    List<MemoryEntityRef> entities = const [],
    this.sourceMessageId,
    this.sourceSessionId,
    this.sourceRecordId,
    this.sourceTodoId,
    this.sourceCaptureId,
    this.sourceTarget = MemorySourceTarget.none,
    required this.confidence,
    this.expiresAt,
    this.topicKey,
    this.scope = 'global',
    List<String> aliases = const [],
    this.pinned = false,
    this.supersededBy,
    this.useCount = 0,
    this.lastUsedAt,
    this.replaces,
    this.reviewedAt,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  }) : aliases = List.unmodifiable(aliases),
       entities = List<MemoryEntityRef>.unmodifiable(entities);

  final String id, kindId, content;
  final int epoch, version;
  final MemoryPersistSource source;
  final MemoryReviewStatus reviewStatus;
  final DateTime? occurredAt;
  final List<MemoryEntityRef> entities;
  final String? sourceMessageId, sourceSessionId, sourceRecordId;
  final String? sourceTodoId, sourceCaptureId;
  final MemorySourceTarget sourceTarget;
  final double confidence;
  final DateTime? expiresAt;
  final String? topicKey;
  final String scope;
  final List<String> aliases;
  final bool pinned;
  final String? supersededBy;
  final int useCount;
  final DateTime? lastUsedAt;
  final MemoryVersionTarget? replaces;
  bool get isSuperseded => supersededBy != null;
  final DateTime? reviewedAt;
  final DateTime createdAt, updatedAt;
  final DateTime? deletedAt;

  bool get isDeleted =>
      deletedAt != null || reviewStatus == MemoryReviewStatus.discarded;

  bool get hasValidSource => !sourceTarget.hasSource || sourceTarget.available;

  bool isRecallableAt(DateTime now) =>
      !isDeleted &&
      !isSuperseded &&
      reviewStatus == MemoryReviewStatus.confirmed &&
      (expiresAt == null || expiresAt!.isAfter(now)) &&
      hasValidSource;
}

class MemoryPersistenceWrite {
  const MemoryPersistenceWrite({
    required this.memoryId,
    required this.version,
    required this.epoch,
    this.deduplicated = false,
    this.supersededId,
    this.reviewStatus = MemoryReviewStatus.confirmed,
  });
  final String memoryId;
  final int version, epoch;
  final bool deduplicated;
  final String? supersededId;
  final MemoryReviewStatus reviewStatus;
}

abstract interface class MemoryPersistence {
  Future<int> epoch();
  Future<bool> paused();

  /// Creates one memory. Manual user saves default to [MemoryReviewStatus.confirmed],
  /// while AI extractions default to [MemoryReviewStatus.pending]. Paused memory
  /// rejects all writes with [MemoryPersistenceFailureCode.paused]; stale
  /// [expectedEpoch] fails with [MemoryPersistenceFailureCode.epochChanged].
  /// Referenced sources must still exist when the write lands.
  Future<MemoryPersistenceWrite> remember({
    required String content,
    required String kindId,
    MemoryPersistSource source,
    MemoryReviewStatus? reviewStatus,
    DateTime? occurredAt,
    List<MemoryEntityRef> entities,
    String? sourceMessageId,
    String? sourceSessionId,
    String? sourceRecordId,
    String? sourceTodoId,
    String? sourceCaptureId,
    double confidence,
    DateTime? expiresAt,
    String? topicKey,
    String scope,
    List<String> aliases,
    bool pinned,
    MemoryVersionTarget? replaces,
    int? expectedEpoch,
  });

  Future<List<PersistedMemory>> list({
    bool includeDeleted,
    bool includeSuperseded,
    MemoryReviewStatus? reviewStatus,
  });

  /// Honest keyword (lexical) retrieval over live, confirmed, unexpired memories
  /// whose referenced sources still exist.
  Future<List<PersistedMemory>> search(String query, {int limit});

  /// Entity-joined recall over live, confirmed, unexpired memories with live sources.
  Future<List<PersistedMemory>> memoriesForEntity({
    String? entityType,
    String? entityId,
    String? labelQuery,
    int limit,
  });

  /// Re-verifies whether [id]'s source conversation/message, todo, table row,
  /// or capture transcript is currently available.
  Future<MemorySourceTarget> resolveSource(String id);

  /// Optimistic-versioned edit. [expiresAt] and [occurredAt] follow keep-sentinel
  /// semantics: omitted keeps the stored value, an explicit DateTime replaces it,
  /// and an explicit null clears it.
  Future<PersistedMemory> update(
    String id, {
    String? content,
    String? kindId,
    Object? expiresAt = keepMemoryExpiry,
    Object? topicKey = keepMemoryField,
    String? scope,
    List<String>? aliases,
    bool? pinned,
    Object? occurredAt = keepMemoryOccurredAt,
    List<MemoryEntityRef>? entities,
    MemoryReviewStatus? reviewStatus,
    String? sourceMessageId,
    String? sourceSessionId,
    int? expectedVersion,
    int? expectedEpoch,
  });

  /// Transactional batch confirm or discard over pending inbox candidates.
  /// Any version, status, epoch, pause (for confirm), or source (for confirm)
  /// mismatch aborts the entire batch without writing.
  Future<List<PersistedMemory>> reviewBatch(
    List<MemoryVersionTarget> targets, {
    required MemoryReviewDecision decision,
    int? expectedEpoch,
  });

  /// Soft delete clears entity links and search tokens and advances the epoch.
  Future<void> delete(String id, {int? expectedVersion});

  /// Clears every memory, entity link, and search entry, and advances the epoch.
  Future<void> clearAll({int? expectedEpoch});

  /// Pausing advances the epoch; unpausing does not.
  Future<void> setPaused(bool value);
}
