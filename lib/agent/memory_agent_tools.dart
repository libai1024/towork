import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../domain/ai/model_gateway.dart';
import '../domain/models/memory.dart';
import 'memory_fields.dart';
import '../domain/workspace/workspace_commands.dart';
import '../domain/workspace/workspace_validation.dart';

/// Memory tools (FC4/D4). Durable user-stated facts extracted by the model land
/// in the review inbox (`pending`) until confirmed by the user; searches only
/// read confirmed, unexpired memories. Image-scoped runs never see these tools.
/// Forgetting requires a separate user decision even in automatic mode.
class MemoryAgentTools {
  static const names = {
    'memory_create',
    'memory_search',
    'memory_update',
    'memory_forget',
  };
  static const kinds = {
    'fact',
    'preference',
    'event',
    'profile',
    'rhythm',
    'routing',
    'alias',
    'procedure',
    'boundary',
  };

  /// 单条内容回给模型时的上限；完整内容仍在记忆页。
  static const previewRunes = 500;

  static List<Map<String, Object?>> get schemas => [
    schema,
    searchSchema,
    updateSchema,
    forgetSchema,
  ];

  static Map<String, Object?> get _entityItemSchema => {
    'type': 'object',
    'properties': {
      'type': {
        'type': 'string',
        'enum': MemoryEntityRef.supportedTypes.toList(),
      },
      'label': {'type': 'string', 'minLength': 1, 'maxLength': 160},
      'id': {'type': 'string', 'minLength': 1, 'maxLength': 160},
    },
    'required': ['type', 'label'],
    'additionalProperties': false,
  };

  static Map<String, Object?> get schema => {
    'type': 'function',
    'function': {
      'name': 'memory_create',
      'description':
          'Propose a durable fact for user review. It stays pending until confirmed. Include '
          'standing preferences, workflows, responsibilities, project conventions '
          'and aliases. An explicit request is optional. Search first. Skip '
          'duplicates and use memory_update for corrections. Respect opt-outs '
          'and pause. Omit guesses, credentials, quoted material and one-off tasks.',
      'parameters': {
        'type': 'object',
        'properties': {
          'content': {
            'type': 'string',
            'minLength': 1,
            'maxLength': 2000,
            'description': 'The remembered statement, in the user\'s language.',
          },
          'kind': {
            'type': 'string',
            'enum': kinds.toList(),
            'description': 'Defaults to fact.',
          },
          ...MemoryFields.schema(),
          'occurred_at': {
            'type': 'string',
            'description': 'Optional YYYY-MM-DD or ISO-8601 timestamp when explicitly stated; omit if unknown.',
          },
          'entities': {
            'type': 'array',
            'maxItems': 12,
            'items': _entityItemSchema,
          },
        },
        'required': ['content'],
        'additionalProperties': false,
      },
    },
  };

  static Map<String, Object?> get searchSchema => {
    'type': 'function',
    'function': {
      'name': 'memory_search',
      'description':
          'Look up saved facts and preferences. Keyword match ranked '
          'by keyword relevance, usage and recency: try the key nouns, '
          'and treat an empty result as "nothing matched", not "never said". '
          'Omit query to list the most recent memories. Results may be stale; '
          'the user\'s current words win.',
      'parameters': {
        'type': 'object',
        'properties': {
          'query': {'type': 'string', 'maxLength': 200},
          'limit': {'type': 'integer', 'minimum': 1, 'maximum': 20},
        },
        'required': <String>[],
        'additionalProperties': false,
      },
    },
  };

  static Map<String, Object?> get updateSchema => {
    'type': 'function',
    'function': {
      'name': 'memory_update',
      'description':
          'Propose a correction for user review. The existing fact remains valid until confirmation. '
          'Use the id and version from memory_search. Preserve unrelated facts, '
          'respect opt-outs and pause, and skip unchanged content.',
      'parameters': {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
          'expected_version': {'type': 'integer', 'minimum': 1},
          'content': {'type': 'string', 'minLength': 1, 'maxLength': 2000},
          'kind': {'type': 'string', 'enum': kinds.toList()},
          ...MemoryFields.schema(updating: true),
          'occurred_at': {'type': 'string'},
          'entities': {
            'type': 'array',
            'maxItems': 12,
            'items': _entityItemSchema,
          },
        },
        'required': ['id', 'expected_version'],
        'additionalProperties': false,
      },
    },
  };

  static Map<String, Object?> get forgetSchema => {
    'type': 'function',
    'function': {
      'name': 'memory_forget',
      'description':
          'Request approval to forget an existing memory ONLY when the user explicitly asks to '
          'forget/remove it. Wait for approval and a successful result. '
          'Use id and expected_version from memory_search.',
      'parameters': {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
          'expected_version': {'type': 'integer', 'minimum': 1},
        },
        'required': ['id', 'expected_version'],
        'additionalProperties': false,
      },
    },
  };

  static Never _invalid() =>
      throw const WorkspaceFailure(WorkspaceFailureCode.validation);

  static DateTime? _parseOccurredAt(Object? raw) {
    if (raw == null) return null;
    if (raw is! String) _invalid();
    final trimmed = raw.trim();
    if (trimmed.isEmpty) _invalid();
    final dateOnly = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(trimmed);
    if (dateOnly != null) {
      final year = int.parse(dateOnly.group(1)!);
      final month = int.parse(dateOnly.group(2)!);
      final day = int.parse(dateOnly.group(3)!);
      if (year < 1900 || year > 2200) _invalid();
      final parsed = DateTime.utc(year, month, day);
      if (parsed.year != year || parsed.month != month || parsed.day != day) {
        _invalid();
      }
      return parsed;
    }
    return MemoryFields.timestamp(trimmed);
  }

  static List<MemoryEntityRef>? _parseEntities(Object? raw) {
    if (raw == null) return null;
    if (raw is! List || raw.length > 12) _invalid();
    final out = <MemoryEntityRef>[];
    for (final entry in raw) {
      if (entry is! Map ||
          entry.keys.any((k) => !{'type', 'label', 'id'}.contains(k))) {
        _invalid();
      }
      final type = entry['type'];
      final label = entry['label'];
      final id = entry['id'];
      if (type is! String ||
          !MemoryEntityRef.supportedTypes.contains(type) ||
          label is! String ||
          label.trim().isEmpty ||
          label.trim().length > 160 ||
          (id != null &&
              (id is! String || id.trim().isEmpty || id.trim().length > 160))) {
        _invalid();
      }
      out.add(
        MemoryEntityRef.named(type: type, label: label, id: id as String?),
      );
    }
    return List<MemoryEntityRef>.unmodifiable(out);
  }

  /// Shape-level validation only; persistence re-validates content bounds.
  static ({
    String content,
    String kindId,
    DateTime? occurredAt,
    MemoryFields fields,
    List<MemoryEntityRef> entities,
  })
  validate(Map<String, Object?> args) {
    if (args.keys.any(
          (k) => !{
            'content',
            'kind',
            'occurred_at',
            'entities',
            ...MemoryFields.keys,
          }.contains(k),
        ) ||
        args['content'] is! String) {
      _invalid();
    }
    final kind = args['kind'] ?? 'fact';
    if (kind is! String || !kinds.contains(kind)) _invalid();
    return (
      content: args['content']! as String,
      kindId: kind,
      fields: MemoryFields.parse(args, updating: args.containsKey('id')),
      occurredAt: _parseOccurredAt(args['occurred_at']),
      entities: _parseEntities(args['entities']) ?? const [],
    );
  }

  static ({String query, int limit}) validateSearch(Map<String, Object?> args) {
    final query = args['query'] ?? '';
    final limit = args['limit'] ?? 8;
    if (args.keys.any((k) => !{'query', 'limit'}.contains(k)) ||
        query is! String ||
        query.length > 200 ||
        limit is! int ||
        limit < 1 ||
        limit > 20) {
      _invalid();
    }
    return (query: query.trim(), limit: limit);
  }

  static ({
    String id,
    int expectedVersion,
    String? content,
    String? kindId,
    bool hasOccurredAt,
    DateTime? occurredAt,
    MemoryFields fields,
    List<MemoryEntityRef>? entities,
  })
  validateUpdate(Map<String, Object?> args) {
    final id = args['id'];
    final version = args['expected_version'];
    final content = args['content'];
    final kind = args['kind'];
    final hasOccurredAt = args.containsKey('occurred_at');
    final hasEntities = args.containsKey('entities');
    if (args.keys.any(
          (k) => !{
            'id',
            'expected_version',
            'content',
            'kind',
            'occurred_at',
            'entities',
            ...MemoryFields.keys,
          }.contains(k),
        ) ||
        id is! String ||
        version is! int ||
        version < 1 ||
        (content == null &&
            kind == null &&
            !hasOccurredAt &&
            !hasEntities &&
            !args.keys.any(MemoryFields.keys.contains)) ||
        (content != null && content is! String) ||
        (kind != null && (kind is! String || !kinds.contains(kind)))) {
      _invalid();
    }
    validateWorkspaceId(id);
    return (
      id: id,
      expectedVersion: version,
      content: content as String?,
      kindId: kind as String?,
      hasOccurredAt: hasOccurredAt,
      fields: MemoryFields.parse(args, updating: args.containsKey('id')),
      occurredAt: _parseOccurredAt(args['occurred_at']),
      entities: _parseEntities(args['entities']),
    );
  }

  /// 按工具名做形状校验；未知名称同样算无效调用。
  static ({String id, int expectedVersion}) validateForget(
    Map<String, Object?> args,
  ) {
    final id = args['id'];
    final version = args['expected_version'];
    if (args.keys.any((k) => !{'id', 'expected_version'}.contains(k)) ||
        id is! String ||
        version is! int ||
        version < 1) {
      _invalid();
    }
    validateWorkspaceId(id);
    return (id: id, expectedVersion: version);
  }

  static void validateCall(Object? name, Map<String, Object?> args) {
    switch (name) {
      case 'memory_create':
        validate(args);
      case 'memory_search':
        validateSearch(args);
      case 'memory_update':
        validateUpdate(args);
      case 'memory_forget':
        validateForget(args);
      default:
        _invalid();
    }
  }

  static Map<String, Object?> pausedResult() => const {
    'error': 'memory_paused',
  };

  static Map<String, Object?> invalidContentResult() => const {
    'error': 'invalid_content',
  };

  static Map<String, Object?> epochResult() => const {
    'error': 'memory_epoch_changed',
  };

  static Map<String, Object?> notFoundResult() => const {
    'error': 'memory_not_found',
  };

  static Map<String, Object?> versionResult() => const {
    'error': 'memory_version_changed',
    'hint': 'Search again and use the current version.',
  };

  static Map<String, Object?> writeResult({
    required String memoryId,
    required int version,
    required int epoch,
    String? supersededId,
    bool deduplicated = false,
  }) => {
    'memory_id': memoryId,
    'version': version,
    'epoch': epoch,
    'superseded_id': ?supersededId,
    if (deduplicated) 'deduplicated': true,
  };

  static Map<String, Object?> forgetResult({
    required String memoryId,
    required int epoch,
  }) => {'forgotten_id': memoryId, 'epoch': epoch};

  static Map<String, Object?> item({
    required String id,
    required int version,
    required String kindId,
    required String content,
    required DateTime updatedAt,
    String? topicKey,
    DateTime? expiresAt,
    bool pinned = false,
    String scope = 'global',
    List<String> aliases = const [],
  }) {
    final runes = content.runes;
    final truncated = runes.length > previewRunes;
    return {
      'id': id,
      'version': version,
      'kind': kindId,
      'content': truncated
          ? String.fromCharCodes(runes.take(previewRunes))
          : content,
      if (truncated) 'content_truncated': true,
      'topic_key': ?topicKey,
      if (pinned) 'pinned': true,
      if (scope != 'global') 'scope': scope,
      if (expiresAt != null) 'expires_at': expiresAt.toUtc().toIso8601String(),
      if (aliases.isNotEmpty) 'aliases': aliases,
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  static String digest(JsonObject data) =>
      sha256.convert(utf8.encode(canonicalWorkspaceJson(data))).toString();
}
