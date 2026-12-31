import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';

import '../../domain/memory/memory_retriever.dart';
import '../../domain/repositories/memory_persistence.dart';
import 'app_database.dart';

export 'memory_prompt_assembler.dart';

part 'memory_persistence_queries.dart';

/// SQLite implementation of the FC4 + V2 memory boundary. Every mutating call
/// runs in one transaction; epoch, pause, AI near-duplicate reinforcement, and
/// topic-key bi-temporal supersession commit atomically.
class SqliteMemoryPersistence implements MemoryPersistence {
  SqliteMemoryPersistence(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final Random _random = Random.secure();

  static Never _fail(MemoryPersistenceFailureCode code) =>
      throw MemoryPersistenceFailure(code);

  String _newId() =>
      'mem_${List.generate(24, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';

  int _now() => _clock().toUtc().microsecondsSinceEpoch;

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

  static List<String> _decodeAliases(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return List.unmodifiable([
          for (final e in decoded)
            if (e is String && e.trim().isNotEmpty) e.trim(),
        ]);
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _checkSources({
    String? messageId,
    String? sessionId,
    String? recordId,
  }) async {
    if (messageId != null) {
      final turn = await (_db.select(
        _db.chatTurns,
      )..where((r) => r.inputId.equals(messageId))).getSingleOrNull();
      if (turn == null) _fail(MemoryPersistenceFailureCode.validation);
      if (sessionId != null && turn.sessionId != sessionId) {
        _fail(MemoryPersistenceFailureCode.validation);
      }
    } else if (sessionId != null) {
      final conversation =
          await (_db.select(_db.chatConversations)
                ..where((c) => c.id.equals(sessionId) & c.deletedAt.isNull()))
              .getSingleOrNull();
      if (conversation == null) {
        _fail(MemoryPersistenceFailureCode.validation);
      }
    }
    if (recordId != null) {
      final row =
          await (_db.select(_db.workDataRows)
                ..where((r) => r.id.equals(recordId) & r.deletedAt.isNull()))
              .getSingleOrNull();
      if (row == null) _fail(MemoryPersistenceFailureCode.validation);
    }
  }

  @override
  Future<MemoryPersistenceWrite> remember({
    required String content,
    required String kindId,
    MemoryPersistSource? source,
    String? sourceMessageId,
    String? sourceSessionId,
    String? sourceRecordId,
    double? confidence,
    DateTime? expiresAt,
    String? topicKey,
    String scope = 'global',
    List<String> aliases = const [],
    bool pinned = false,
    int? expectedEpoch,
  }) => _db.transaction(() async {
    final origin = source ?? MemoryPersistSource.manual;
    final text = _validatedContent(content);
    final kind = _validatedKind(kindId);
    final score = confidence ?? 1.0;
    if (score < 0 || score > 1 || !score.isFinite) {
      _fail(MemoryPersistenceFailureCode.validation);
    }
    final cleanTopic = MemoryHygiene.normalizeTopicKey(topicKey);
    final cleanScope = MemoryHygiene.normalizeScope(scope);
    final cleanAliases = MemoryHygiene.normalizeAliases(aliases);
    final state = await _state();
    if (state.paused) _fail(MemoryPersistenceFailureCode.paused);
    if (expectedEpoch != null && expectedEpoch != state.epoch) {
      _fail(MemoryPersistenceFailureCode.epochChanged);
    }
    await _checkSources(
      messageId: sourceMessageId,
      sessionId: sourceSessionId,
      recordId: sourceRecordId,
    );
    final now = _now();

    if (origin == MemoryPersistSource.ai) {
      final activeSameScope =
          await (_db.select(_db.localMemories)..where(
                (r) =>
                    r.deletedAt.isNull() &
                    r.supersededBy.isNull() &
                    r.scope.equals(cleanScope) &
                    (r.expiresAt.isNull() | r.expiresAt.isBiggerThanValue(now)),
              ))
              .get();
      for (final existing in activeSameScope) {
        if (MemoryHygiene.isNearDuplicate(existing.content, text)) {
          final mergedAliases = MemoryHygiene.normalizeAliases([
            ..._decodeAliases(existing.aliases),
            ...cleanAliases,
          ]);
          final nextVersion = existing.version + 1;
          await (_db.update(
            _db.localMemories,
          )..where((r) => r.id.equals(existing.id))).write(
            LocalMemoriesCompanion(
              kindId: Value(kind),
              topicKey: Value(cleanTopic ?? existing.topicKey),
              aliases: Value(jsonEncode(mergedAliases)),
              pinned: Value(pinned || existing.pinned),
              confidence: Value(max(score, existing.confidence)),
              expiresAt: Value(
                expiresAt != null
                    ? expiresAt.toUtc().microsecondsSinceEpoch
                    : existing.expiresAt,
              ),
              useCount: Value(existing.useCount + 1),
              lastUsedAt: Value(now),
              version: Value(nextVersion),
              updatedAt: Value(now),
            ),
          );
          return MemoryPersistenceWrite(
            memoryId: existing.id,
            version: nextVersion,
            epoch: state.epoch,
            deduplicated: true,
          );
        }
      }
    }

    String? supersededId;
    final id = _newId();
    if (cleanTopic != null) {
      final prior =
          await (_db.select(_db.localMemories)..where(
                (r) =>
                    r.deletedAt.isNull() &
                    r.supersededBy.isNull() &
                    r.topicKey.equals(cleanTopic) &
                    r.scope.equals(cleanScope),
              ))
              .get();
      for (final old in prior) {
        supersededId ??= old.id;
        await (_db.update(
          _db.localMemories,
        )..where((r) => r.id.equals(old.id))).write(
          LocalMemoriesCompanion(
            supersededBy: Value(id),
            version: Value(old.version + 1),
            updatedAt: Value(now),
          ),
        );
      }
    }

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
            sourceSessionId: Value(sourceSessionId),
            sourceRecordId: Value(sourceRecordId),
            confidence: score,
            expiresAt: Value(expiresAt?.toUtc().microsecondsSinceEpoch),
            topicKey: Value(cleanTopic),
            scope: Value(cleanScope),
            aliases: Value(jsonEncode(cleanAliases)),
            pinned: Value(pinned),
            version: 1,
            createdAt: now,
            updatedAt: now,
          ),
        );
    return MemoryPersistenceWrite(
      memoryId: id,
      version: 1,
      epoch: state.epoch,
      supersededId: supersededId,
    );
  });

  PersistedMemory _record(LocalMemory row) => PersistedMemory(
    id: row.id,
    epoch: row.epoch,
    kindId: row.kindId,
    content: row.content,
    source: row.source == 'ai'
        ? MemoryPersistSource.ai
        : MemoryPersistSource.manual,
    sourceMessageId: row.sourceMessageId,
    sourceSessionId: row.sourceSessionId,
    sourceRecordId: row.sourceRecordId,
    confidence: row.confidence,
    expiresAt: row.expiresAt == null
        ? null
        : DateTime.fromMicrosecondsSinceEpoch(row.expiresAt!, isUtc: true),
    topicKey: row.topicKey,
    scope: row.scope,
    aliases: _decodeAliases(row.aliases),
    pinned: row.pinned,
    supersededBy: row.supersededBy,
    useCount: row.useCount,
    lastUsedAt: row.lastUsedAt == null
        ? null
        : DateTime.fromMicrosecondsSinceEpoch(row.lastUsedAt!, isUtc: true),
    version: row.version,
    createdAt: DateTime.fromMicrosecondsSinceEpoch(row.createdAt, isUtc: true),
    updatedAt: DateTime.fromMicrosecondsSinceEpoch(row.updatedAt, isUtc: true),
    deletedAt: row.deletedAt == null
        ? null
        : DateTime.fromMicrosecondsSinceEpoch(row.deletedAt!, isUtc: true),
  );

  @override
  Future<List<PersistedMemory>> list({
    bool includeDeleted = false,
    bool includeSuperseded = false,
  }) async {
    final query = _db.select(_db.localMemories)
      ..orderBy([
        (r) => OrderingTerm.desc(r.pinned),
        (r) => OrderingTerm.desc(r.createdAt),
      ]);
    if (!includeDeleted) query.where((r) => r.deletedAt.isNull());
    if (!includeSuperseded) query.where((r) => r.supersededBy.isNull());
    return (await query.get()).map(_record).toList();
  }

  @override
  Future<List<PersistedMemory>> search(
    String query, {
    int limit = 20,
    Set<String> activeScopes = const {},
  }) async {
    if (limit < 1) return const [];
    final now = _now();
    final nowUtc = DateTime.fromMicrosecondsSinceEpoch(now, isUtc: true);
    final rows =
        await (_db.select(_db.localMemories)..where(
              (r) =>
                  r.deletedAt.isNull() &
                  r.supersededBy.isNull() &
                  (r.expiresAt.isNull() | r.expiresAt.isBiggerThanValue(now)),
            ))
            .get();
    final ranked = MemoryRetriever.rank(
      query: query,
      candidates: rows.map(_record).toList(),
      nowUtc: nowUtc,
      activeScopes: activeScopes,
      limit: limit > 50 ? 50 : limit,
    );
    return [for (final item in ranked) item.memory];
  }

  @override
  Future<void> recordRecall(Iterable<String> ids) async {
    final targetIds = ids
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    if (targetIds.isEmpty) return;
    final now = _now();
    final placeholders = List.filled(targetIds.length, '?').join(', ');
    await _db.customUpdate(
      'UPDATE local_memories SET use_count = use_count + 1, last_used_at = ? '
      'WHERE deleted_at IS NULL AND superseded_by IS NULL AND id IN ($placeholders)',
      variables: [
        Variable.withInt(now),
        for (final id in targetIds) Variable.withString(id),
      ],
      updates: {_db.localMemories},
    );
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
    int? expectedVersion,
  }) => _db.transaction(() async {
    final row = await (_db.select(
      _db.localMemories,
    )..where((r) => r.id.equals(id) & r.deletedAt.isNull())).getSingleOrNull();
    if (row == null) _fail(MemoryPersistenceFailureCode.notFound);
    if (expectedVersion != null && expectedVersion != row.version) {
      _fail(MemoryPersistenceFailureCode.versionConflict);
    }
    final state = await _state();
    if (state.paused) _fail(MemoryPersistenceFailureCode.paused);
    final updated =
        await (_db.update(
          _db.localMemories,
        )..where((r) => r.id.equals(id) & r.version.equals(row.version))).write(
          LocalMemoriesCompanion(
            content: Value(
              content == null ? row.content : _validatedContent(content),
            ),
            kindId: Value(kindId == null ? row.kindId : _validatedKind(kindId)),
            expiresAt: Value(
              identical(expiresAt, keepMemoryExpiry)
                  ? row.expiresAt
                  : (expiresAt as DateTime?)?.toUtc().microsecondsSinceEpoch,
            ),
            topicKey: Value(
              identical(topicKey, keepMemoryField)
                  ? row.topicKey
                  : MemoryHygiene.normalizeTopicKey(topicKey as String?),
            ),
            scope: Value(
              scope == null ? row.scope : MemoryHygiene.normalizeScope(scope),
            ),
            aliases: Value(
              aliases == null
                  ? row.aliases
                  : jsonEncode(MemoryHygiene.normalizeAliases(aliases)),
            ),
            pinned: Value(pinned ?? row.pinned),
            version: Value(row.version + 1),
            updatedAt: Value(_now()),
          ),
        );
    if (updated != 1) _fail(MemoryPersistenceFailureCode.versionConflict);
    return _record(
      (await (_db.select(
        _db.localMemories,
      )..where((r) => r.id.equals(id))).getSingle()),
    );
  });

  @override
  Future<void> delete(
    String id, {
    int? expectedVersion,
  }) => _db.transaction(() async {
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
    if (updated != 1) _fail(MemoryPersistenceFailureCode.versionConflict);
    await _writeState(state.epoch + 1, state.paused, now);
  });

  @override
  Future<void> clearAll({int? expectedEpoch}) => _db.transaction(() async {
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
    await _writeState(state.epoch + 1, state.paused, now);
  });

  @override
  Future<void> setPaused(bool value) => _db.transaction(() async {
    final state = await _state();
    if (state.paused == value) return;
    final now = _now();
    await _writeState(value ? state.epoch + 1 : state.epoch, value, now);
  });
}
