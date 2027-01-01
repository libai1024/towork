import 'package:towork/domain/repositories/memory_persistence.dart';

/// 内存版 [MemoryPersistence]，镜像 SQLite 实现的暂停、纪元、版本、审核、
/// 实体与来源核验语义，供记忆页生产模式的 widget 测试使用。
class FakeMemoryPersistence implements MemoryPersistence {
  FakeMemoryPersistence({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final _records = <String, PersistedMemory>{};
  final _sources = <String, MemorySourceTarget>{};
  int _epoch = 0;
  bool _paused = false;
  int _seq = 0;

  /// 一次性注入失败：下一次变更调用抛出该失败码（用于模拟持久层错误）。
  MemoryPersistenceFailureCode? _nextFailure;
  void failNextWith(MemoryPersistenceFailureCode code) => _nextFailure = code;

  /// 测试辅助：为指定记忆绑定或更新实时来源状态（例如模拟会话/待办/原话被删除）。
  void setSourceTarget(String memoryId, MemorySourceTarget target) {
    _sources[memoryId] = target;
    final current = _records[memoryId];
    if (current != null) {
      _records[memoryId] = _copyRecord(current, sourceTarget: target);
    }
  }

  Never _fail(
    MemoryPersistenceFailureCode code, {
    List<MemoryItemConflict> conflicts = const [],
  }) {
    _nextFailure = null;
    throw MemoryPersistenceFailure(code, conflicts: conflicts);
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

  PersistedMemory _copyRecord(
    PersistedMemory base, {
    String? kindId,
    String? content,
    MemoryReviewStatus? reviewStatus,
    Object? occurredAt = keepMemoryOccurredAt,
    List<MemoryEntityRef>? entities,
    String? sourceMessageId,
    String? sourceSessionId,
    MemorySourceTarget? sourceTarget,
    Object? expiresAt = keepMemoryExpiry,
    Object? topicKey = keepMemoryField,
    String? scope,
    List<String>? aliases,
    bool? pinned,
    DateTime? reviewedAt,
    int? version,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) => PersistedMemory(
    id: base.id,
    pinned: pinned ?? base.pinned,
    scope: scope ?? base.scope,
    aliases: aliases ?? base.aliases,
    topicKey: identical(topicKey, keepMemoryField)
        ? base.topicKey
        : topicKey as String?,
    useCount: base.useCount,
    lastUsedAt: base.lastUsedAt,
    replaces: base.replaces,
    epoch: base.epoch,
    kindId: kindId ?? base.kindId,
    content: content ?? base.content,
    source: base.source,
    reviewStatus: reviewStatus ?? base.reviewStatus,
    occurredAt: identical(occurredAt, keepMemoryOccurredAt)
        ? base.occurredAt
        : occurredAt as DateTime?,
    entities: entities ?? base.entities,
    sourceMessageId: sourceMessageId ?? base.sourceMessageId,
    sourceSessionId: sourceSessionId ?? base.sourceSessionId,
    sourceRecordId: base.sourceRecordId,
    sourceTodoId: base.sourceTodoId,
    sourceCaptureId: base.sourceCaptureId,
    sourceTarget: sourceTarget ?? _sources[base.id] ?? base.sourceTarget,
    confidence: base.confidence,
    expiresAt: identical(expiresAt, keepMemoryExpiry)
        ? base.expiresAt
        : expiresAt as DateTime?,
    reviewedAt: reviewedAt ?? base.reviewedAt,
    version: version ?? base.version,
    createdAt: base.createdAt,
    updatedAt: updatedAt ?? base.updatedAt,
    deletedAt: deletedAt ?? base.deletedAt,
  );

  MemorySourceTarget _defaultSource({
    String? sourceMessageId,
    String? sourceSessionId,
    String? sourceRecordId,
    String? sourceTodoId,
    String? sourceCaptureId,
  }) {
    if (sourceTodoId != null) {
      return MemorySourceTarget(
        kind: MemorySourceKind.todo,
        available: true,
        todoId: sourceTodoId,
      );
    }
    if (sourceCaptureId != null) {
      return MemorySourceTarget(
        kind: MemorySourceKind.utterance,
        available: true,
        captureId: sourceCaptureId,
      );
    }
    if (sourceRecordId != null &&
        sourceMessageId == null &&
        sourceSessionId == null) {
      return MemorySourceTarget(
        kind: MemorySourceKind.dataRow,
        available: true,
        recordId: sourceRecordId,
      );
    }
    if (sourceMessageId != null || sourceSessionId != null) {
      return MemorySourceTarget(
        kind: MemorySourceKind.chatMessage,
        available: true,
        sessionId: sourceSessionId,
        messageId: sourceMessageId,
      );
    }
    return MemorySourceTarget.none;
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
  }) async {
    _checkInjected();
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
    final score = confidence ?? 1;
    if (score < 0 || score > 1 || !score.isFinite) {
      _fail(MemoryPersistenceFailureCode.validation);
    }
    if (_paused) _fail(MemoryPersistenceFailureCode.paused);
    if (expectedEpoch != null && expectedEpoch != _epoch) {
      _fail(MemoryPersistenceFailureCode.epochChanged);
    }
    final now = _clock().toUtc();
    final id = 'fake_mem_${_seq++}';
    final target = _defaultSource(
      sourceMessageId: sourceMessageId,
      sourceSessionId: sourceSessionId,
      sourceRecordId: sourceRecordId,
      sourceTodoId: sourceTodoId,
      sourceCaptureId: sourceCaptureId,
    );
    if (target.hasSource) _sources[id] = target;
    _records[id] = PersistedMemory(
      id: id,
      epoch: _epoch,
      kindId: kind,
      content: text,
      source: origin,
      topicKey: topicKey,
      scope: scope,
      aliases: aliases,
      pinned: pinned,
      replaces: replaces,
      reviewStatus: initialStatus,
      occurredAt: occurredAt,
      entities: entities,
      sourceMessageId: sourceMessageId,
      sourceSessionId: sourceSessionId,
      sourceRecordId: sourceRecordId,
      sourceTodoId: sourceTodoId,
      sourceCaptureId: sourceCaptureId,
      sourceTarget: target,
      confidence: score,
      expiresAt: expiresAt,
      reviewedAt: initialStatus == MemoryReviewStatus.confirmed ? now : null,
      version: 1,
      createdAt: now,
      updatedAt: now,
    );
    return MemoryPersistenceWrite(
      memoryId: id,
      version: 1,
      epoch: _epoch,
      reviewStatus: initialStatus,
    );
  }

  @override
  Future<List<PersistedMemory>> search(String query, {int limit = 20}) async {
    final terms = query
        .split(RegExp(r'\s+'))
        .map((t) => t.trim().toLowerCase())
        .where((t) => t.isNotEmpty)
        .toList();
    if (terms.isEmpty) return const [];
    final now = _clock().toUtc();
    int hits(PersistedMemory memory) =>
        terms.where((t) => memory.content.toLowerCase().contains(t)).length;
    final live =
        _records.values
            .map((m) => _copyRecord(m))
            .where((m) => m.isRecallableAt(now))
            .where((m) => hits(m) > 0)
            .toList()
          ..sort((a, b) {
            final score = hits(b).compareTo(hits(a));
            return score != 0 ? score : b.updatedAt.compareTo(a.updatedAt);
          });
    return live.take(limit).toList();
  }

  @override
  Future<List<PersistedMemory>> memoriesForEntity({
    String? entityType,
    String? entityId,
    String? labelQuery,
    int limit = 20,
  }) async {
    final now = _clock().toUtc();
    final t = entityType?.trim().toLowerCase();
    final id = entityId?.trim();
    final q = labelQuery?.trim().toLowerCase();
    if (limit < 1 ||
        ((t == null || t.isEmpty) &&
            (id == null || id.isEmpty) &&
            (q == null || q.isEmpty))) {
      return const [];
    }
    final found =
        _records.values
            .map((m) => _copyRecord(m))
            .where((m) => m.isRecallableAt(now))
            .where(
              (m) => m.entities.any(
                (e) =>
                    (t == null || t.isEmpty || e.type == t) &&
                    (id == null || id.isEmpty || e.id == id) &&
                    (q == null ||
                        q.isEmpty ||
                        e.label.toLowerCase().contains(q)),
              ),
            )
            .toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return found.take(limit).toList();
  }

  @override
  Future<MemorySourceTarget> resolveSource(String id) async {
    final row = _records[id];
    if (row == null || row.isDeleted) return MemorySourceTarget.none;
    return _sources[id] ?? row.sourceTarget;
  }

  @override
  Future<List<PersistedMemory>> list({
    bool includeDeleted = false,
    bool includeSuperseded = false,
    MemoryReviewStatus? reviewStatus,
  }) async => [
    for (final record in _records.values)
      if ((includeDeleted || !record.isDeleted) &&
          (reviewStatus == null || record.reviewStatus == reviewStatus))
        _copyRecord(record),
  ];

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
  }) async {
    _checkInjected();
    if (_paused) _fail(MemoryPersistenceFailureCode.paused);
    if (expectedEpoch != null && expectedEpoch != _epoch) {
      _fail(MemoryPersistenceFailureCode.epochChanged);
    }
    final row = _records[id];
    if (row == null || row.isDeleted) {
      _fail(MemoryPersistenceFailureCode.notFound);
    }
    if (expectedVersion != null && expectedVersion != row.version) {
      _fail(MemoryPersistenceFailureCode.versionConflict);
    }
    final next = _copyRecord(
      row,
      topicKey: topicKey,
      scope: scope,
      aliases: aliases,
      pinned: pinned,
      kindId: kindId == null ? null : _validatedKind(kindId),
      content: content == null ? null : _validatedContent(content),
      reviewStatus: reviewStatus,
      occurredAt: occurredAt,
      entities: entities,
      sourceMessageId: sourceMessageId,
      sourceSessionId: sourceSessionId,
      expiresAt: expiresAt,
      version: row.version + 1,
      updatedAt: _clock().toUtc(),
    );
    _records[id] = next;
    return next;
  }

  @override
  Future<List<PersistedMemory>> reviewBatch(
    List<MemoryVersionTarget> targets, {
    required MemoryReviewDecision decision,
    int? expectedEpoch,
  }) async {
    _checkInjected();
    if (targets.isEmpty) _fail(MemoryPersistenceFailureCode.validation);
    final seen = <String>{};
    for (final t in targets) {
      if (t.id.trim().isEmpty || t.expectedVersion < 1 || !seen.add(t.id)) {
        _fail(MemoryPersistenceFailureCode.validation);
      }
    }
    if (decision == MemoryReviewDecision.confirm && _paused) {
      _fail(MemoryPersistenceFailureCode.paused);
    }

    final conflicts = <MemoryItemConflict>[];
    for (final target in targets) {
      final row = _records[target.id];
      final hydrated = row == null ? null : _copyRecord(row);
      if (hydrated == null || hydrated.isDeleted) {
        conflicts.add(
          MemoryItemConflict(
            id: target.id,
            reason: MemoryConflictReason.deletedOrReviewed,
            expectedVersion: target.expectedVersion,
            currentVersion: hydrated?.version,
            currentStatus: hydrated?.reviewStatus,
          ),
        );
        continue;
      }
      if (hydrated.reviewStatus != MemoryReviewStatus.pending) {
        conflicts.add(
          MemoryItemConflict(
            id: hydrated.id,
            reason: MemoryConflictReason.deletedOrReviewed,
            expectedVersion: target.expectedVersion,
            currentVersion: hydrated.version,
            currentContent: hydrated.content,
            currentStatus: hydrated.reviewStatus,
          ),
        );
        continue;
      }
      if (hydrated.version != target.expectedVersion) {
        conflicts.add(
          MemoryItemConflict(
            id: hydrated.id,
            reason: MemoryConflictReason.modified,
            expectedVersion: target.expectedVersion,
            currentVersion: hydrated.version,
            currentContent: hydrated.content,
            currentStatus: hydrated.reviewStatus,
          ),
        );
        continue;
      }
      if (decision == MemoryReviewDecision.confirm &&
          !hydrated.hasValidSource) {
        conflicts.add(
          MemoryItemConflict(
            id: hydrated.id,
            reason: MemoryConflictReason.sourceUnavailable,
            expectedVersion: target.expectedVersion,
            currentVersion: hydrated.version,
            currentContent: hydrated.content,
            currentStatus: hydrated.reviewStatus,
          ),
        );
      }
    }
    if (conflicts.isNotEmpty) {
      final allSource = conflicts.every(
        (c) => c.reason == MemoryConflictReason.sourceUnavailable,
      );
      _fail(
        allSource
            ? MemoryPersistenceFailureCode.sourceUnavailable
            : MemoryPersistenceFailureCode.versionConflict,
        conflicts: List.unmodifiable(conflicts),
      );
    }
    if (expectedEpoch != null && expectedEpoch != _epoch) {
      _fail(MemoryPersistenceFailureCode.epochChanged);
    }

    final now = _clock().toUtc();
    final results = <PersistedMemory>[];
    for (final target in targets) {
      final current = _records[target.id]!;
      final updated = decision == MemoryReviewDecision.confirm
          ? _copyRecord(
              current,
              reviewStatus: MemoryReviewStatus.confirmed,
              reviewedAt: now,
              version: current.version + 1,
              updatedAt: now,
            )
          : _copyRecord(
              current,
              reviewStatus: MemoryReviewStatus.discarded,
              entities: const [],
              reviewedAt: now,
              version: current.version + 1,
              updatedAt: now,
              deletedAt: now,
            );
      _records[target.id] = updated;
      results.add(updated);
    }
    if (decision == MemoryReviewDecision.discard) {
      _epoch += 1;
    }
    return results;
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
    _records[id] = _copyRecord(
      row,
      reviewStatus: MemoryReviewStatus.discarded,
      entities: const [],
      version: row.version + 1,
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
      _records[id] = _copyRecord(
        row,
        reviewStatus: MemoryReviewStatus.discarded,
        entities: const [],
        version: row.version + 1,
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
