import 'dart:math';

import 'package:towork/domain/memory/memory_retriever.dart';
import 'package:towork/domain/repositories/memory_persistence.dart';

/// 内存版 [MemoryPersistence]，镜像 SQLite 实现的暂停/纪元/版本/接替语义，
/// 供记忆页生产模式的 widget 测试使用（不引入数据库）。
class FakeMemoryPersistence implements MemoryPersistence {
  FakeMemoryPersistence({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final _records = <String, PersistedMemory>{};
  int _epoch = 0;
  bool _paused = false;
  int _seq = 0;

  /// 一次性注入失败：下一次变更调用抛出该失败码（用于模拟持久层错误）。
  MemoryPersistenceFailureCode? _nextFailure;
  void failNextWith(MemoryPersistenceFailureCode code) => _nextFailure = code;

  Never _fail(MemoryPersistenceFailureCode code) {
    _nextFailure = null;
    throw MemoryPersistenceFailure(code);
  }

  void _checkInjected() {
    final injected = _nextFailure;
    if (injected != null) _fail(injected);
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
  Future<int> epoch() async => _epoch;

  @override
  Future<bool> paused() async => _paused;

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
  }) async {
    _checkInjected();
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
    if (_paused) _fail(MemoryPersistenceFailureCode.paused);
    if (expectedEpoch != null && expectedEpoch != _epoch) {
      _fail(MemoryPersistenceFailureCode.epochChanged);
    }
    final now = _clock().toUtc();

    if (origin == MemoryPersistSource.ai) {
      for (final existing in _records.values) {
        if (!existing.isDeleted &&
            !existing.isSuperseded &&
            existing.scope == cleanScope &&
            (existing.expiresAt == null || existing.expiresAt!.isAfter(now)) &&
            MemoryHygiene.isNearDuplicate(existing.content, text)) {
          final nextVersion = existing.version + 1;
          _records[existing.id] = PersistedMemory(
            id: existing.id,
            epoch: existing.epoch,
            kindId: kind,
            content: existing.content,
            source: existing.source,
            sourceMessageId: existing.sourceMessageId,
            sourceSessionId: existing.sourceSessionId,
            sourceRecordId: existing.sourceRecordId,
            confidence: max(score, existing.confidence),
            expiresAt: expiresAt ?? existing.expiresAt,
            topicKey: cleanTopic ?? existing.topicKey,
            scope: existing.scope,
            aliases: MemoryHygiene.normalizeAliases([
              ...existing.aliases,
              ...cleanAliases,
            ]),
            pinned: pinned || existing.pinned,
            useCount: existing.useCount + 1,
            lastUsedAt: now,
            version: nextVersion,
            createdAt: existing.createdAt,
            updatedAt: now,
          );
          return MemoryPersistenceWrite(
            memoryId: existing.id,
            version: nextVersion,
            epoch: _epoch,
            deduplicated: true,
          );
        }
      }
    }

    final id = 'fake_mem_${_seq++}';
    String? supersededId;
    if (cleanTopic != null) {
      for (final old in _records.values.toList()) {
        if (!old.isDeleted &&
            !old.isSuperseded &&
            old.topicKey == cleanTopic &&
            old.scope == cleanScope) {
          supersededId ??= old.id;
          _records[old.id] = PersistedMemory(
            id: old.id,
            epoch: old.epoch,
            kindId: old.kindId,
            content: old.content,
            source: old.source,
            sourceMessageId: old.sourceMessageId,
            sourceSessionId: old.sourceSessionId,
            sourceRecordId: old.sourceRecordId,
            confidence: old.confidence,
            expiresAt: old.expiresAt,
            topicKey: old.topicKey,
            scope: old.scope,
            aliases: old.aliases,
            pinned: old.pinned,
            supersededBy: id,
            useCount: old.useCount,
            lastUsedAt: old.lastUsedAt,
            version: old.version + 1,
            createdAt: old.createdAt,
            updatedAt: now,
          );
        }
      }
    }

    _records[id] = PersistedMemory(
      id: id,
      epoch: _epoch,
      kindId: kind,
      content: text,
      source: origin,
      sourceMessageId: sourceMessageId,
      sourceSessionId: sourceSessionId,
      sourceRecordId: sourceRecordId,
      confidence: score,
      expiresAt: expiresAt,
      topicKey: cleanTopic,
      scope: cleanScope,
      aliases: cleanAliases,
      pinned: pinned,
      version: 1,
      createdAt: now,
      updatedAt: now,
    );
    return MemoryPersistenceWrite(
      memoryId: id,
      version: 1,
      epoch: _epoch,
      supersededId: supersededId,
    );
  }

  @override
  Future<List<PersistedMemory>> search(
    String query, {
    int limit = 20,
    Set<String> activeScopes = const {},
  }) async {
    final now = _clock().toUtc();
    final ranked = MemoryRetriever.rank(
      query: query,
      candidates: _records.values.toList(),
      nowUtc: now,
      activeScopes: activeScopes,
      limit: limit,
    );
    return [for (final item in ranked) item.memory];
  }

  @override
  Future<List<PersistedMemory>> list({
    bool includeDeleted = false,
    bool includeSuperseded = false,
  }) async {
    final rows = [
      for (final record in _records.values)
        if ((includeDeleted || !record.isDeleted) &&
            (includeSuperseded || !record.isSuperseded))
          record,
    ];
    rows.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.createdAt.compareTo(a.createdAt);
    });
    return rows;
  }

  @override
  Future<void> recordRecall(Iterable<String> ids) async {
    final now = _clock().toUtc();
    for (final id in ids) {
      final row = _records[id];
      if (row == null || row.isDeleted || row.isSuperseded) continue;
      _records[id] = PersistedMemory(
        id: row.id,
        epoch: row.epoch,
        kindId: row.kindId,
        content: row.content,
        source: row.source,
        sourceMessageId: row.sourceMessageId,
        sourceSessionId: row.sourceSessionId,
        sourceRecordId: row.sourceRecordId,
        confidence: row.confidence,
        expiresAt: row.expiresAt,
        topicKey: row.topicKey,
        scope: row.scope,
        aliases: row.aliases,
        pinned: row.pinned,
        supersededBy: row.supersededBy,
        useCount: row.useCount + 1,
        lastUsedAt: now,
        version: row.version,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      );
    }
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
  }) async {
    _checkInjected();
    final row = _records[id];
    if (row == null || row.isDeleted) {
      _fail(MemoryPersistenceFailureCode.notFound);
    }
    if (expectedVersion != null && expectedVersion != row.version) {
      _fail(MemoryPersistenceFailureCode.versionConflict);
    }
    if (_paused) _fail(MemoryPersistenceFailureCode.paused);
    final next = PersistedMemory(
      id: id,
      epoch: row.epoch,
      kindId: kindId == null ? row.kindId : _validatedKind(kindId),
      content: content == null ? row.content : _validatedContent(content),
      source: row.source,
      sourceMessageId: row.sourceMessageId,
      sourceSessionId: row.sourceSessionId,
      sourceRecordId: row.sourceRecordId,
      confidence: row.confidence,
      expiresAt: identical(expiresAt, keepMemoryExpiry)
          ? row.expiresAt
          : expiresAt as DateTime?,
      topicKey: identical(topicKey, keepMemoryField)
          ? row.topicKey
          : MemoryHygiene.normalizeTopicKey(topicKey as String?),
      scope: scope == null ? row.scope : MemoryHygiene.normalizeScope(scope),
      aliases: aliases == null
          ? row.aliases
          : MemoryHygiene.normalizeAliases(aliases),
      pinned: pinned ?? row.pinned,
      supersededBy: row.supersededBy,
      useCount: row.useCount,
      lastUsedAt: row.lastUsedAt,
      version: row.version + 1,
      createdAt: row.createdAt,
      updatedAt: _clock().toUtc(),
      deletedAt: row.deletedAt,
    );
    _records[id] = next;
    return next;
  }

  @override
  Future<void> delete(String id, {int? expectedVersion}) async {
    _checkInjected();
    final row = _records[id];
    if (row == null || row.isDeleted) {
      _fail(MemoryPersistenceFailureCode.notFound);
    }
    if (expectedVersion != null && expectedVersion != row.version) {
      _fail(MemoryPersistenceFailureCode.versionConflict);
    }
    final now = _clock().toUtc();
    _records[id] = PersistedMemory(
      id: id,
      epoch: row.epoch,
      kindId: row.kindId,
      content: row.content,
      source: row.source,
      sourceMessageId: row.sourceMessageId,
      sourceSessionId: row.sourceSessionId,
      sourceRecordId: row.sourceRecordId,
      confidence: row.confidence,
      expiresAt: row.expiresAt,
      topicKey: row.topicKey,
      scope: row.scope,
      aliases: row.aliases,
      pinned: row.pinned,
      supersededBy: row.supersededBy,
      useCount: row.useCount,
      lastUsedAt: row.lastUsedAt,
      version: row.version + 1,
      createdAt: row.createdAt,
      updatedAt: now,
      deletedAt: now,
    );
    _epoch += 1;
  }

  @override
  Future<void> clearAll({int? expectedEpoch}) async {
    _checkInjected();
    if (expectedEpoch != null && expectedEpoch != _epoch) {
      _fail(MemoryPersistenceFailureCode.epochChanged);
    }
    final now = _clock().toUtc();
    for (final id in _records.keys.toList()) {
      final row = _records[id]!;
      if (row.isDeleted) continue;
      _records[id] = PersistedMemory(
        id: id,
        epoch: row.epoch,
        kindId: row.kindId,
        content: row.content,
        source: row.source,
        sourceMessageId: row.sourceMessageId,
        sourceSessionId: row.sourceSessionId,
        sourceRecordId: row.sourceRecordId,
        confidence: row.confidence,
        expiresAt: row.expiresAt,
        topicKey: row.topicKey,
        scope: row.scope,
        aliases: row.aliases,
        pinned: row.pinned,
        supersededBy: row.supersededBy,
        useCount: row.useCount,
        lastUsedAt: row.lastUsedAt,
        version: row.version + 1,
        createdAt: row.createdAt,
        updatedAt: now,
        deletedAt: now,
      );
    }
    _epoch += 1;
  }

  @override
  Future<void> setPaused(bool value) async {
    _checkInjected();
    if (_paused == value) return;
    _paused = value;
    if (value) _epoch += 1;
  }
}
