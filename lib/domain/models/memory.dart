import '../local_calendar.dart';

enum MemoryType { fact, preference, event, profile }

const Object _keep = Object();

/// 用户可扩展的整理类型；内建语义保持 [MemoryType] 不变，供 Agent 使用。
class MemoryKind {
  const MemoryKind({required this.id, required this.label, this.semanticType});

  final String id;
  final String label;
  final MemoryType? semanticType;

  bool get isBuiltIn => semanticType != null;

  static const builtIn = [
    MemoryKind(id: 'fact', label: '事实', semanticType: MemoryType.fact),
    MemoryKind(
      id: 'preference',
      label: '偏好',
      semanticType: MemoryType.preference,
    ),
    MemoryKind(id: 'event', label: '事件', semanticType: MemoryType.event),
    MemoryKind(id: 'profile', label: '画像', semanticType: MemoryType.profile),
  ];

  /// Todo 领域细分类型（归入四大主语义下展示，同时支持结构化工作流召回）。
  static const todoSubKinds = [
    MemoryKind(
      id: 'rhythm',
      label: '作息节律',
      semanticType: MemoryType.preference,
    ),
    MemoryKind(
      id: 'routing',
      label: '归类路由',
      semanticType: MemoryType.preference,
    ),
    MemoryKind(id: 'alias', label: '术语别名', semanticType: MemoryType.fact),
    MemoryKind(
      id: 'procedure',
      label: '流程模板',
      semanticType: MemoryType.preference,
    ),
    MemoryKind(
      id: 'boundary',
      label: '明确禁忌',
      semanticType: MemoryType.preference,
    ),
  ];

  static MemoryKind? resolve(String kindId) {
    for (final k in builtIn) {
      if (k.id == kindId) return k;
    }
    for (final k in todoSubKinds) {
      if (k.id == kindId) return k;
    }
    return null;
  }

  static String? subKindLabel(String? kindId) {
    if (kindId == null) return null;
    for (final k in todoSubKinds) {
      if (k.id == kindId) return k.label;
    }
    return null;
  }
}

enum MemoryExpiryFilter {
  all('全部'),
  valid('有效'),
  expired('已过期');

  const MemoryExpiryFilter(this.label);
  final String label;
}

enum MemorySource { ai, manual }

/// 记忆审核状态（D4）：旧存量与手动新增为 [confirmed]，Agent 提取为 [pending]，
/// 丢弃或删除为 [discarded]。只有未过期的 [confirmed] 参与检索与模型上下文。
enum MemoryReviewStatus {
  pending,
  confirmed,
  discarded;

  String get wire => name;

  static MemoryReviewStatus fromWire(String? raw) => switch (raw) {
    'pending' => MemoryReviewStatus.pending,
    'discarded' => MemoryReviewStatus.discarded,
    _ => MemoryReviewStatus.confirmed,
  };
}

/// 记忆关联实体（D4 `memory_entities`）。
class MemoryEntityRef {
  const MemoryEntityRef({
    required this.type,
    required this.id,
    required this.label,
  });

  static const supportedTypes = {
    'person',
    'project',
    'topic',
    'organization',
    'todo',
    'category',
    'table',
    'record',
  };

  final String type;
  final String id;
  final String label;

  factory MemoryEntityRef.named({
    required String type,
    required String label,
    String? id,
  }) {
    final cleanType = type.trim().toLowerCase();
    final cleanLabel = label.trim();
    final cleanId = (id == null || id.trim().isEmpty)
        ? cleanLabel.toLowerCase()
        : id.trim();
    return MemoryEntityRef(type: cleanType, id: cleanId, label: cleanLabel);
  }

  @override
  bool operator ==(Object other) =>
      other is MemoryEntityRef &&
      other.type == type &&
      other.id == id &&
      other.label == label;

  @override
  int get hashCode => Object.hash(type, id, label);
}

enum MemorySourceKind { none, chatMessage, todo, dataRow, utterance }

/// 实时核验后的记忆出处状态；源已删除或原话已清除时 [available] 为 false 且不携带原文。
class MemorySourceTarget {
  const MemorySourceTarget({
    required this.kind,
    required this.available,
    this.sessionId,
    this.sessionTitle,
    this.messageId,
    this.todoId,
    this.todoTitle,
    this.tableId,
    this.recordId,
    this.captureId,
    this.utterance,
    this.recordedAt,
  });

  static const none = MemorySourceTarget(
    kind: MemorySourceKind.none,
    available: false,
  );

  final MemorySourceKind kind;
  final bool available;
  final String? sessionId;
  final String? sessionTitle;
  final String? messageId;
  final String? todoId;
  final String? todoTitle;
  final String? tableId;
  final String? recordId;
  final String? captureId;
  final String? utterance;
  final DateTime? recordedAt;

  bool get hasSource => kind != MemorySourceKind.none;
}

/// 记忆条目（08-memory.md §8.1、FC4 D4）。
class MemoryEntry {
  MemoryEntry({
    required this.id,
    required this.content,
    required this.type,
    this.customTypeId,
    this.source = MemorySource.ai,
    this.reviewStatus = MemoryReviewStatus.confirmed,
    this.occurredAt,
    List<MemoryEntityRef> entities = const [],
    this.sourceMessageId,
    this.sourceSessionId,
    this.sourceSessionTitle,
    this.sourceTodoId,
    this.sourceRecordId,
    this.sourceCaptureId,
    this.sourceTarget,
    List<String> categoryIds = const [],
    this.confidence = 1.0,
    this.expiresAt,
    this.topicKey,
    this.scope = 'global',
    List<String> aliases = const [],
    this.pinned = false,
    this.correction = false,
    this.supersededBy,
    this.useCount = 0,
    this.lastUsedAt,
    this.version = 1,
    required this.createdAt,
    required this.updatedAt,
  }) : categoryIds = List<String>.unmodifiable(categoryIds),
       aliases = List<String>.unmodifiable(aliases),
       entities = List<MemoryEntityRef>.unmodifiable(entities) {
    if (!confidence.isFinite || confidence < 0 || confidence > 1) {
      throw ArgumentError.value(
        confidence,
        'confidence',
        'Must be between 0 and 1.',
      );
    }
  }

  final String id;
  final String content;
  final MemoryType type;

  /// 可选的用户整理类型，不覆盖既有事实/偏好/事件/画像语义。
  final String? customTypeId;
  String get typeScopeId => MemoryKind.subKindLabel(customTypeId) != null
      ? type.name
      : (customTypeId ?? type.name);

  final MemorySource source;
  final MemoryReviewStatus reviewStatus;

  /// 事实/事件发生时间；缺失时保持 null（未知），绝不虚构为创建时间。
  final DateTime? occurredAt;
  final List<MemoryEntityRef> entities;

  /// AI 提取时的来源会话、消息、待办、表格记录或快记原话；手动新增为空。
  final String? sourceMessageId;
  final String? sourceSessionId;
  final String? sourceSessionTitle;
  final String? sourceTodoId;
  final String? sourceRecordId;
  final String? sourceCaptureId;
  final MemorySourceTarget? sourceTarget;
  final List<String> categoryIds;

  /// 0–1，分档：高 ≥0.85 / 中 0.6–0.85 / 低 <0.6。
  final double confidence;

  /// null = 长期有效。
  final DateTime? expiresAt;

  /// 结构化主题槽位（如 `rhythm.morning_floor`），同槽位更新自动接替旧记录。
  final String? topicKey;
  final String scope;
  final List<String> aliases;

  /// 常驻核心规则（Tier-0）：在规划与待办对话中零关键词重叠也可召回。
  final bool pinned;
  final bool correction;
  final String? supersededBy;
  final int useCount;
  final DateTime? lastUsedAt;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isPendingReview => reviewStatus == MemoryReviewStatus.pending;

  bool get hasSourceReference =>
      (sourceTarget?.hasSource ?? false) ||
      sourceMessageId != null ||
      sourceSessionId != null ||
      sourceSessionTitle != null ||
      sourceTodoId != null ||
      sourceRecordId != null ||
      sourceCaptureId != null;

  String get typeLabel => switch (type) {
    MemoryType.fact => '事实',
    MemoryType.preference => '偏好',
    MemoryType.event => '事件',
    MemoryType.profile => '画像',
  };

  String get confidenceLabel =>
      confidence >= 0.85 ? '高' : (confidence >= 0.6 ? '中' : '低');

  bool get isLowConfidence => confidence < 0.6;

  bool isExpired(DateTime now) => expiresAt != null && !expiresAt!.isAfter(now);

  /// 临期：未过期且距失效 ≤7 天。
  bool isExpiringSoon(DateTime now) =>
      expiresAt != null &&
      expiresAt!.isAfter(now) &&
      expiresAt!.difference(now) <= const Duration(days: 7);

  int daysUntilExpiry(DateTime now) =>
      expiresAt == null ? 0 : calendarDaysBetween(now, expiresAt!);

  MemoryEntry copyWith({
    String? content,
    MemoryType? type,
    Object? customTypeId = _keep,
    MemoryReviewStatus? reviewStatus,
    Object? occurredAt = _keep,
    List<MemoryEntityRef>? entities,
    Object? expiresAt = _keep,
    Object? sourceMessageId = _keep,
    Object? sourceSessionId = _keep,
    Object? sourceSessionTitle = _keep,
    Object? sourceTodoId = _keep,
    Object? sourceRecordId = _keep,
    Object? sourceCaptureId = _keep,
    Object? sourceTarget = _keep,
    List<String>? categoryIds,
    double? confidence,
    Object? topicKey = _keep,
    String? scope,
    List<String>? aliases,
    bool? pinned,
    Object? supersededBy = _keep,
    int? useCount,
    Object? lastUsedAt = _keep,
    int? version,
    // Legacy flag remains compatible; prefer expiresAt: null when clearing.
    bool clearExpiry = false,
    DateTime? updatedAt,
  }) {
    return MemoryEntry(
      id: id,
      content: content ?? this.content,
      type: type ?? this.type,
      customTypeId: identical(customTypeId, _keep)
          ? this.customTypeId
          : customTypeId as String?,
      source: source,
      reviewStatus: reviewStatus ?? this.reviewStatus,
      occurredAt: identical(occurredAt, _keep)
          ? this.occurredAt
          : occurredAt as DateTime?,
      entities: entities ?? this.entities,
      sourceMessageId: identical(sourceMessageId, _keep)
          ? this.sourceMessageId
          : sourceMessageId as String?,
      sourceSessionId: identical(sourceSessionId, _keep)
          ? this.sourceSessionId
          : sourceSessionId as String?,
      sourceSessionTitle: identical(sourceSessionTitle, _keep)
          ? this.sourceSessionTitle
          : sourceSessionTitle as String?,
      sourceTodoId: identical(sourceTodoId, _keep)
          ? this.sourceTodoId
          : sourceTodoId as String?,
      sourceRecordId: identical(sourceRecordId, _keep)
          ? this.sourceRecordId
          : sourceRecordId as String?,
      sourceCaptureId: identical(sourceCaptureId, _keep)
          ? this.sourceCaptureId
          : sourceCaptureId as String?,
      sourceTarget: identical(sourceTarget, _keep)
          ? this.sourceTarget
          : sourceTarget as MemorySourceTarget?,
      categoryIds: categoryIds ?? this.categoryIds,
      confidence: confidence ?? this.confidence,
      expiresAt: clearExpiry
          ? null
          : identical(expiresAt, _keep)
          ? this.expiresAt
          : expiresAt as DateTime?,
      topicKey: identical(topicKey, _keep)
          ? this.topicKey
          : topicKey as String?,
      scope: scope ?? this.scope,
      aliases: aliases ?? this.aliases,
      pinned: pinned ?? this.pinned,
      correction: correction,
      supersededBy: identical(supersededBy, _keep)
          ? this.supersededBy
          : supersededBy as String?,
      useCount: useCount ?? this.useCount,
      lastUsedAt: identical(lastUsedAt, _keep)
          ? this.lastUsedAt
          : lastUsedAt as DateTime?,
      version: version ?? this.version,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
