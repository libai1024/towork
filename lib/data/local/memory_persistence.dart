import 'dart:math';

import 'package:drift/drift.dart';

import '../../domain/repositories/memory_persistence.dart';
import 'app_database.dart';
import 'local_text_search.dart';
import 'memory_review_batch.dart';
import 'memory_review_queries.dart';
import 'memory_review_schema.dart';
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

  String _validatedContent(String content) {
    final trimmed = content.trim();
    if (trimmed.isEmpty ||
        trimmed.length > 10000 ||
        content.contains('\u0000')) {
      _fail(MemoryPersistenceFailureCode.validation);
    }
    return trimmed;
  }

  String _validatedKind(String kindId) {
    final trimmed = kindId.trim();
    if (trimmed.isEmpty ||
        trimmed.length > 80 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(trimmed)) {
      _fail(MemoryPersistenceFailureCode.validation);
    }
    return trimmed;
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
    final text = _validatedContent(content);
    final kind = _validatedKind(kindId);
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
      memoryId: id,
      version: 1,
      epoch: state.epoch,
      reviewStatus: initialStatus,
    );
  });

  @override
  Future<List<PersistedMemory>> list({
    bool includeDeleted = false,
    MemoryReviewStatus? reviewStatus,
  }) async {
    await ensureMemoryReviewSchema(_db);
    final query = _db.select(_db.localMemories)
      ..orderBy([(r) => OrderingTerm.desc(r.createdAt)]);
    if (!includeDeleted) {
      query.where((r) => r.deletedAt.isNull());
    }
    final hydrated = await hydratePersistedMemories(_db, await query.get());
    return [
      for (final item in hydrated)
        if ((includeDeleted || !item.isDeleted) &&
            (reviewStatus == null || item.reviewStatus == reviewStatus))
          item,
    ];
  }

  @override
  Future<List<PersistedMemory>> search(String query, {int limit = 20}) async {
    await ensureMemoryReviewSchema(_db);
    final terms = extractMemorySearchTerms(query);
    if (terms.isEmpty || limit < 1) return const [];

    final searcher = LocalTextSearch(_db, now: _clock);
    final pageLimit = min(50, max(limit * 4, 20));
    final matched = <PersistedMemory>[];
    final seen = <String>{};

    for (var page = 0; page < 4 && matched.length < limit; page++) {
      final result = await searcher.search(
        query,
        terms: terms,
        kinds: const {'memory'},
        limit: pageLimit,
        offset: page * pageLimit,
      );
      if (result.hits.isEmpty) break;
      final revisions = {for (final h in result.hits) h.id: h.version};
      final nowUtc = _clock().toUtc();
      final records = await (_db.select(
        _db.localMemories,
      )..where((r) => r.id.isIn(revisions.keys) & r.deletedAt.isNull())).get();
      final hydrated = await hydratePersistedMemories(_db, records);
      final byId = {
        for (final record in hydrated)
          if (record.version == revisions[record.id] &&
              record.isRecallableAt(nowUtc))
            record.id: record,
      };
      for (final hit in result.hits) {
        if (byId[hit.id] case final record? when seen.add(record.id)) {
          matched.add(record);
          if (matched.length >= limit) break;
        }
      }
      if (result.hits.length < pageLimit) break;
    }
    return matched;
  }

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
    final row = await (_db.select(
      _db.localMemories,
    )..where((r) => r.id.equals(id) & r.deletedAt.isNull())).getSingleOrNull();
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
    final row = await (_db.select(
      _db.localMemories,
    )..where((r) => r.id.equals(id) & r.deletedAt.isNull())).getSingleOrNull();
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
        : _validatedContent(content);
    final nextKind = kindId == null ? row.kindId : _validatedKind(kindId);
    final nextExpiry = identical(expiresAt, keepMemoryExpiry)
        ? row.expiresAt
        : (expiresAt as DateTime?)?.toUtc().microsecondsSinceEpoch;
    final nextOccurred = identical(occurredAt, keepMemoryOccurredAt)
        ? current.occurredAt?.toUtc().microsecondsSinceEpoch
        : (occurredAt as DateTime?)?.toUtc().microsecondsSinceEpoch;
    final nextStatus = reviewStatus ?? current.reviewStatus;
    final now = _now();
    final updated =
        await (_db.update(
          _db.localMemories,
        )..where((r) => r.id.equals(id) & r.version.equals(row.version))).write(
          LocalMemoriesCompanion(
            content: Value(nextContent),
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
  Future<void> delete(
    String id, {
    int? expectedVersion,
  }) => _writeTransaction(() async {
    final row = await (_db.select(
      _db.localMemories,
    )..where((r) => r.id.equals(id) & r.deletedAt.isNull())).getSingleOrNull();
    if (row == null) _fail(MemoryPersistenceFailureCode.notFound);
    if (expectedVersion != null && expectedVersion != row.version) {
      _fail(MemoryPersistenceFailureCode.versionConflict);
    }
    final state = await _state();
    final now = _now();
    final updated =
        await (_db.update(
          _db.localMemories,
        )..where((r) => r.id.equals(id) & r.version.equals(row.version))).write(
          LocalMemoriesCompanion(
            deletedAt: Value(now),
            version: Value(row.version + 1),
            updatedAt: Value(now),
          ),
        );
    if (updated != 1) {
      _fail(MemoryPersistenceFailureCode.versionConflict);
    }
    await _db.customStatement(
      "INSERT INTO memory_reviews (memory_id, status, updated_at) "
      "VALUES (?, 'discarded', ?) "
      "ON CONFLICT(memory_id) DO UPDATE SET "
      "status = 'discarded', updated_at = excluded.updated_at",
      [id, now],
    );
    await _db.customStatement(
      'DELETE FROM memory_entities WHERE memory_id = ?',
      [id],
    );
    await purgeMemorySearchTokens(_db, memoryIds: [id]);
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
