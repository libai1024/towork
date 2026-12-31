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

/// 记忆条目（08-memory.md §8.1 + V2 Todo 结构化元数据）。
class MemoryEntry {
  MemoryEntry({
    required this.id,
    required this.content,
    required this.type,
    this.customTypeId,
    this.source = MemorySource.ai,
    this.sourceSessionId,
    this.sourceSessionTitle,
    List<String> categoryIds = const [],
    this.confidence = 1.0,
    this.expiresAt,
    this.topicKey,
    this.scope = 'global',
    List<String> aliases = const [],
    this.pinned = false,
    this.supersededBy,
    this.useCount = 0,
    this.lastUsedAt,
    required this.createdAt,
    required this.updatedAt,
  }) : categoryIds = List<String>.unmodifiable(categoryIds),
       aliases = List<String>.unmodifiable(aliases) {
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

  /// 可选的用户整理类型或 Todo 细分类型（如 rhythm/routing/alias），不破坏主分组。
  final String? customTypeId;
  String get typeScopeId => MemoryKind.subKindLabel(customTypeId) != null
      ? type.name
      : (customTypeId ?? type.name);
  final MemorySource source;

  /// AI 提取时的来源会话（可跳溯源）；手动新增为空。
  final String? sourceSessionId;
  final String? sourceSessionTitle;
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
  final String? supersededBy;
  final int useCount;
  final DateTime? lastUsedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  String? get subKindLabel => MemoryKind.subKindLabel(customTypeId);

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
      expiresAt == null ? 0 : expiresAt!.difference(now).inDays;

  MemoryEntry copyWith({
    String? content,
    MemoryType? type,
    Object? customTypeId = _keep,
    Object? expiresAt = _keep,
    Object? sourceSessionId = _keep,
    Object? sourceSessionTitle = _keep,
    List<String>? categoryIds,
    double? confidence,
    Object? topicKey = _keep,
    String? scope,
    List<String>? aliases,
    bool? pinned,
    Object? supersededBy = _keep,
    int? useCount,
    Object? lastUsedAt = _keep,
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
      sourceSessionId: identical(sourceSessionId, _keep)
          ? this.sourceSessionId
          : sourceSessionId as String?,
      sourceSessionTitle: identical(sourceSessionTitle, _keep)
          ? this.sourceSessionTitle
          : sourceSessionTitle as String?,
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
      supersededBy: identical(supersededBy, _keep)
          ? this.supersededBy
          : supersededBy as String?,
      useCount: useCount ?? this.useCount,
      lastUsedAt: identical(lastUsedAt, _keep)
          ? this.lastUsedAt
          : lastUsedAt as DateTime?,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
