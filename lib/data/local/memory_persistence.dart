import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';

import '../../domain/memory/memory_retriever.dart';
import '../../domain/repositories/memory_persistence.dart';
import 'app_database.dart';
import 'memory_review_batch.dart';
import 'memory_review_queries.dart';
import 'memory_review_schema.dart';
import 'memory_rules.dart';
import 'memory_search_terms.dart';

/// SQLite implementation of the FC4/D4 memory boundary. Every mutating call
/// runs in one transaction; epoch and pause state live in a singleton row and
/// only ever move forward within a committed transaction.
class SqliteMemoryPersistence implements MemoryPersistence {
  SqliteMemoryPersistence(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final Random _random = Random.secure();

  static Never _fail(
    MemoryPersistenceFailureCode code, {
    List<MemoryItemConflict> conflicts = const [],
  }) => throw MemoryPersistenceFailure(code, conflicts: conflicts);

  String _newId() =>
      'mem_${List.generate(24, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';

  int _now() => _clock().toUtc().microsecondsSinceEpoch;

  Future<T> _writeTransaction<T>(Future<T> Function() action) async {
    await ensureMemoryReviewSchema(_db);
    return _db.transaction(() async {
      await _db.customStatement(
        'UPDATE local_memory_state SET id = id WHERE 0',
      );
      return action();
    });
  }

  Future<({int epoch, bool paused, int updatedAt})> _state() async {
    final rows = await (_db.select(
      _db.localMemoryState,
    )..where((r) => r.id.equals(1))).get();
    if (rows.isEmpty) return (epoch: 0, paused: false, updatedAt: 0);
    final row = rows.single;
    return (epoch: row.epoch, paused: row.paused, updatedAt: row.updatedAt);
  }

  Future<void> _writeState(int epoch, bool paused, int updatedAt) => _db
      .into(_db.localMemoryState)
      .insertOnConflictUpdate(
        LocalMemoryStateCompanion.insert(
          id: const Value(1),
          epoch: epoch,
          paused: paused,
          updatedAt: updatedAt,
        ),
      );

  @override
  Future<int> epoch() async => (await _state()).epoch;

  @override
  Future<bool> paused() async => (await _state()).paused;

  /// Returns no write epoch when paused. Read both fields in a single snapshot
  /// so a turn originating during a pause never gains permission on resume.
  Future<int?> agentWriteEpoch() async {
    final state = await _state();
    return state.paused ? null : state.epoch;
  }

  @override
  Future<MemoryPersistenceWrite> remember({
    required String content,
    required String kindId,
    MemoryPersistSource? source,
    MemoryReviewStatus? reviewStatus,
    DateTime? occurredAt,
    List<MemoryEntityRef> entities = const [],
    String? sourceMessageId,
    String? sourceSessionId,
    String? sourceRecordId,
    String? sourceTodoId,
    String? sourceCaptureId,
    double? confidence,
    DateTime? expiresAt,
    String? topicKey,
    String scope = 'global',
    List<String> aliases = const [],
    bool pinned = false,
    MemoryVersionTarget? replaces,
    int? expectedEpoch,
  }) => _writeTransaction(() async {
    final origin = source ?? MemoryPersistSource.manual;
    final initialStatus =
        reviewStatus ??
        (origin == MemoryPersistSource.ai
            ? MemoryReviewStatus.pending
            : MemoryReviewStatus.confirmed);
    if (initialStatus == MemoryReviewStatus.discarded) {
      _fail(MemoryPersistenceFailureCode.validation);
    }
    final text = validatedMemoryContent(content);
    final kind = validatedMemoryKind(kindId);
    final validEntities = validateMemoryEntities(entities);
    final score = confidence ?? 1;
    if (score < 0 || score > 1 || !score.isFinite) {
      _fail(MemoryPersistenceFailureCode.validation);
    }
    final state = await _state();
    if (state.paused) _fail(MemoryPersistenceFailureCode.paused);
    if (expectedEpoch != null && expectedEpoch != state.epoch) {
      _fail(MemoryPersistenceFailureCode.epochChanged);
    }
    final resolvedSessionId = await validateMemorySources(
      _db,
      messageId: sourceMessageId,
      sessionId: sourceSessionId,
      recordId: sourceRecordId,
      todoId: sourceTodoId,
      captureId: sourceCaptureId,
    );
    final id = _newId();
    final now = _now();
    final topic = MemoryHygiene.normalizeTopicKey(topicKey);
    final normalizedScope = MemoryHygiene.normalizeScope(scope);
    final terms = MemoryHygiene.normalizeAliases(aliases);
    if (replaces != null) {
      if (initialStatus != MemoryReviewStatus.pending) {
        _fail(MemoryPersistenceFailureCode.validation);
      }
      await currentMemory(_db, replaces.id, replaces.expectedVersion);
    } else if (origin == MemoryPersistSource.ai) {
      final duplicate = await duplicateMemory(
        _db,
        text: text,
        scope: normalizedScope,
        topic: topic,
        now: now,
        epoch: state.epoch,
      );
      if (duplicate != null) return duplicate;
    }
    final prior = initialStatus == MemoryReviewStatus.pending
        ? replaces ?? await proposedReplacement(_db, normalizedScope, topic)
        : null;
    await _db
        .into(_db.localMemories)
        .insert(
          LocalMemoriesCompanion.insert(
            id: id,
            epoch: state.epoch,
            kindId: kind,
            content: text,
            source: origin.name,
            sourceMessageId: Value(sourceMessageId),
            sourceSessionId: Value(resolvedSessionId),
            sourceRecordId: Value(sourceRecordId),
            confidence: score,
            topicKey: Value(topic),
            scope: Value(normalizedScope),
            aliases: Value(jsonEncode(terms)),
            pinned: Value(pinned),
            replacesId: Value(prior?.id),
            replacesVersion: Value(prior?.expectedVersion),
            expiresAt: Value(expiresAt?.toUtc().microsecondsSinceEpoch),
            version: 1,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await _db.customStatement(
      'INSERT INTO memory_reviews ('
      'memory_id, status, occurred_at, source_todo_id, source_capture_id, '
      'reviewed_at, updated_at'
      ') VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        id,
        initialStatus.wire,
        occurredAt?.toUtc().microsecondsSinceEpoch,
        sourceTodoId,
        sourceCaptureId,
        initialStatus == MemoryReviewStatus.confirmed ? now : null,
        now,
      ],
    );
    if (validEntities.isNotEmpty) {
      await replaceMemoryEntities(_db, id, validEntities, now);
    }
    return MemoryPersistenceWrite(
      supersededId: initialStatus == MemoryReviewStatus.confirmed
          ? await activateMemory(
              _db,
              id: id,
              scope: normalizedScope,
              topic: topic,
              now: now,
            )
          : null,
      memoryId: id,
      version: 1,
      epoch: state.epoch,
      reviewStatus: initialStatus,
    );
  });

  @override
  Future<List<PersistedMemory>> list({
    bool includeDeleted = false,
    bool includeSuperseded = false,
    MemoryReviewStatus? reviewStatus,
  }) async {
    await ensureMemoryReviewSchema(_db);
    final query = _db.select(_db.localMemories)
      ..orderBy([(r) => OrderingTerm.desc(r.createdAt)]);
    if (!includeSuperseded) query.where((r) => r.supersededBy.isNull());
    if (!includeDeleted) {
      query.where((r) => r.deletedAt.isNull());
    }
    final hydrated = await hydratePersistedMemories(_db, await query.get());
    return [
      for (final item in hydrated)
        if ((includeDeleted ||
                !item.isDeleted ||
                (includeSuperseded &&
                    item.isSuperseded &&
                    item.deletedAt == null)) &&
            (reviewStatus == null || item.reviewStatus == reviewStatus))
          item,
    ];
  }

  @override
  Future<List<PersistedMemory>> search(
    String query, {
    int limit = 20,
    Set<String> activeScopes = const {},
  }) async {
    if (limit < 1 || query.trim().isEmpty) return const [];
    final candidates = await list(reviewStatus: MemoryReviewStatus.confirmed);
    return [
      for (final item in MemoryRetriever.rank(
        query: query,
        candidates: candidates,
        nowUtc: _clock().toUtc(),
        activeScopes: activeScopes,
        limit: min(limit, 50),
      ))
        item.memory,
    ];
  }

  Future<void> recordRecall(Iterable<String> ids) =>
      recordMemoryRecall(_db, ids, _clock());

  @override
  Future<List<PersistedMemory>> memoriesForEntity({
    String? entityType,
    String? entityId,
    String? labelQuery,
    int limit = 20,
  }) async {
    await ensureMemoryReviewSchema(_db);
    return queryMemoriesForEntity(
      _db,
      nowUs: _now(),
      entityType: entityType,
      entityId: entityId,
      labelQuery: labelQuery,
      limit: limit,
    );
  }

  @override
  Future<MemorySourceTarget> resolveSource(String id) async {
    await ensureMemoryReviewSchema(_db);
    final row =
        await (_db.select(_db.localMemories)..where(
              (r) =>
                  r.id.equals(id) &
                  r.deletedAt.isNull() &
                  r.supersededBy.isNull(),
            ))
            .getSingleOrNull();
    if (row == null) return MemorySourceTarget.none;
    final hydrated = await hydratePersistedMemories(_db, [row]);
    return hydrated.isEmpty
        ? MemorySourceTarget.none
        : hydrated.single.sourceTarget;
  }

  @override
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
  }) => _writeTransaction(() async {
    if (reviewStatus == MemoryReviewStatus.discarded) {
      _fail(MemoryPersistenceFailureCode.validation);
    }
    final validEntities = entities == null
        ? null
        : validateMemoryEntities(entities);
    final state = await _state();
    if (state.paused) _fail(MemoryPersistenceFailureCode.paused);
    if (expectedEpoch != null && expectedEpoch != state.epoch) {
      _fail(MemoryPersistenceFailureCode.epochChanged);
    }
    final row =
        await (_db.select(_db.localMemories)..where(
              (r) =>
                  r.id.equals(id) &
                  r.deletedAt.isNull() &
                  r.supersededBy.isNull(),
            ))
            .getSingleOrNull();
    if (row == null) _fail(MemoryPersistenceFailureCode.notFound);
    final current = (await hydratePersistedMemories(_db, [row])).single;
    if (current.isDeleted) _fail(MemoryPersistenceFailureCode.notFound);
    if (expectedVersion != null && expectedVersion != row.version) {
      _fail(MemoryPersistenceFailureCode.versionConflict);
    }

    var nextMessageId = row.sourceMessageId;
    var nextSessionId = row.sourceSessionId;
    if (sourceMessageId != null || sourceSessionId != null) {
      nextMessageId = sourceMessageId ?? nextMessageId;
      nextSessionId = await validateMemorySources(
        _db,
        messageId: nextMessageId,
        sessionId: sourceSessionId ?? nextSessionId,
      );
    }

    final nextContent = content == null
        ? row.content
        : validatedMemoryContent(content);
    final nextKind = kindId == null ? row.kindId : validatedMemoryKind(kindId);
    final nextExpiry = identical(expiresAt, keepMemoryExpiry)
        ? row.expiresAt
        : (expiresAt as DateTime?)?.toUtc().microsecondsSinceEpoch;
    final nextOccurred = identical(occurredAt, keepMemoryOccurredAt)
        ? current.occurredAt?.toUtc().microsecondsSinceEpoch
        : (occurredAt as DateTime?)?.toUtc().microsecondsSinceEpoch;
    final nextStatus = reviewStatus ?? current.reviewStatus;
    final topic = identical(topicKey, keepMemoryField)
        ? row.topicKey
        : MemoryHygiene.normalizeTopicKey(topicKey as String?);
    final nextScope = scope == null
        ? row.scope
        : MemoryHygiene.normalizeScope(scope);
    final now = _now();
    final updated =
        await (_db.update(
          _db.localMemories,
        )..where((r) => r.id.equals(id) & r.version.equals(row.version))).write(
          LocalMemoriesCompanion(
            content: Value(nextContent),
            replacesId: nextStatus == MemoryReviewStatus.confirmed
                ? const Value(null)
                : const Value.absent(),
            replacesVersion: nextStatus == MemoryReviewStatus.confirmed
                ? const Value(null)
                : const Value.absent(),
            topicKey: Value(topic),
            scope: Value(nextScope),
            pinned: Value(pinned ?? row.pinned),
            aliases: aliases == null
                ? const Value.absent()
                : Value(jsonEncode(MemoryHygiene.normalizeAliases(aliases))),
            kindId: Value(nextKind),
            sourceMessageId: Value(nextMessageId),
            sourceSessionId: Value(nextSessionId),
            expiresAt: Value(nextExpiry),
            version: Value(row.version + 1),
            updatedAt: Value(now),
          ),
        );
    if (updated != 1) {
      _fail(MemoryPersistenceFailureCode.versionConflict);
    }
    await _db.customStatement(
      'INSERT INTO memory_reviews ('
      'memory_id, status, occurred_at, source_todo_id, source_capture_id, '
      'reviewed_at, updated_at'
      ') VALUES (?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(memory_id) DO UPDATE SET '
      'status = excluded.status, '
      'occurred_at = excluded.occurred_at, '
      'reviewed_at = excluded.reviewed_at, '
      'updated_at = excluded.updated_at',
      [
        id,
        nextStatus.wire,
        nextOccurred,
        current.sourceTodoId,
        current.sourceCaptureId,
        nextStatus == MemoryReviewStatus.confirmed
            ? (current.reviewedAt?.toUtc().microsecondsSinceEpoch ?? now)
            : null,
        now,
      ],
    );
    if (validEntities != null) {
      await replaceMemoryEntities(_db, id, validEntities, now);
    }
    if (nextStatus == MemoryReviewStatus.confirmed) {
      await activateMemory(
        _db,
        id: id,
        scope: nextScope,
        topic: topic,
        now: now,
        replaces: current.replaces,
        reviewing: current.reviewStatus == MemoryReviewStatus.pending,
      );
    }
    final refreshed = await (_db.select(
      _db.localMemories,
    )..where((r) => r.id.equals(id))).getSingle();
    return (await hydratePersistedMemories(_db, [refreshed])).single;
  });

  @override
  Future<List<PersistedMemory>> reviewBatch(
    List<MemoryVersionTarget> targets, {
    required MemoryReviewDecision decision,
    int? expectedEpoch,
  }) => _writeTransaction(() async {
    final state = await _state();
    return executeMemoryReviewBatch(
      _db,
      targets: targets,
      decision: decision,
      expectedEpoch: expectedEpoch,
      state: state,
      nowUs: _now(),
      writeState: _writeState,
    );
  });

  @override
  Future<void> delete(String id, {int? expectedVersion}) =>
      _writeTransaction(() async {
        final state = await _state();
        final now = _now();
        await deleteMemory(_db, id, expectedVersion, now);
        await _writeState(state.epoch + 1, state.paused, now);
      });

  @override
  Future<void> clearAll({int? expectedEpoch}) => _writeTransaction(() async {
    final state = await _state();
    if (expectedEpoch != null && expectedEpoch != state.epoch) {
      _fail(MemoryPersistenceFailureCode.epochChanged);
    }
    final now = _now();
    await _db.customUpdate(
      'UPDATE local_memories SET deleted_at = ?, updated_at = ?, '
      'version = version + 1 WHERE deleted_at IS NULL',
      variables: [Variable.withInt(now), Variable.withInt(now)],
    );
    await _db.customStatement(
      "UPDATE memory_reviews SET status = 'discarded', updated_at = ? "
      "WHERE status != 'discarded'",
      [now],
    );
    await _db.customStatement('DELETE FROM memory_entities');
    await purgeMemorySearchTokens(_db);
    await _writeState(state.epoch + 1, state.paused, now);
  });

  @override
  Future<void> setPaused(bool value) => _writeTransaction(() async {
    final state = await _state();
    if (state.paused == value) return;
    final now = _now();
    // Pausing invalidates in-flight extraction; unpausing keeps the epoch.
    final nextEpoch = value ? state.epoch + 1 : state.epoch;
    await _writeState(nextEpoch, value, now);
  });
}
