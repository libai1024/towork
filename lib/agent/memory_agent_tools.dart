import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../domain/ai/model_gateway.dart';
import '../domain/repositories/memory_persistence.dart';
import '../domain/workspace/workspace_commands.dart';
import '../domain/workspace/workspace_validation.dart';

/// Parsed payload for `memory_create`.
class ParsedMemoryCreate {
  const ParsedMemoryCreate({
    required this.content,
    required this.kindId,
    this.topicKey,
    this.expiresAt,
    this.pinned = false,
    this.scope = 'global',
    this.aliases = const [],
  });

  final String content, kindId, scope;
  final String? topicKey;
  final DateTime? expiresAt;
  final bool pinned;
  final List<String> aliases;
}

/// Parsed payload for `memory_update`.
class ParsedMemoryUpdate {
  const ParsedMemoryUpdate({
    required this.id,
    required this.expectedVersion,
    this.content,
    this.kindId,
    this.topicKey = keepMemoryField,
    this.expiresAt = keepMemoryExpiry,
    this.pinned,
    this.scope,
    this.aliases,
  });

  final String id;
  final int expectedVersion;
  final String? content, kindId, scope;
  final Object? topicKey, expiresAt;
  final bool? pinned;
  final List<String>? aliases;
}

/// Memory tools (FC4 + V2 Todo Memory). Durable user-stated rules, workflows,
/// aliases, temporary context windows, and explicit retirements execute inline
/// gated by pause, epoch, and optimistic record version.
class MemoryAgentTools {
  static const names = {
    'memory_create',
    'memory_search',
    'memory_update',
    'memory_forget',
  };

  static const _kindEnum = [
    'fact',
    'preference',
    'event',
    'profile',
    'rhythm',
    'routing',
    'alias',
    'procedure',
    'boundary',
  ];
  static final Set<String> kinds = Set.unmodifiable(_kindEnum);

  static final RegExp _topicKeyShape = RegExp(
    r'^[A-Za-z0-9]+(?:[._:-][A-Za-z0-9]+)*$',
  );
  static final RegExp _scopeShape = RegExp(
    r'^(?:global|(?:category|table):[A-Za-z0-9_-]{1,64})$',
  );

  /// 单条内容回给模型时的上限；完整内容仍在记忆页。
  static const previewRunes = 500;

  static List<Map<String, Object?>> get schemas => [
    schema,
    searchSchema,
    updateSchema,
    forgetSchema,
  ];

  static Map<String, Object?> get schema => {
    'type': 'function',
    'function': {
      'name': 'memory_create',
      'description':
          'Save one durable user-stated memory useful across conversations: '
          'standing schedule rhythms (rhythm), category/table routing rules '
          '(routing), homophone/jargon aliases (alias), checklist SOPs '
          '(procedure), explicit opt-out boundaries (boundary), preferences, '
          'facts, events or profile traits. Search first. Set topic_key to '
          'auto-supersede older rules on the same slot, pinned=true for '
          'standing planning rules, and expires_at for temporary contexts. '
          'Omit guesses, credentials and one-off tasks.',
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
            'enum': _kindEnum,
            'description': 'Defaults to fact.',
          },
          'topic_key': {
            'type': 'string',
            'maxLength': 80,
            'description': 'Canonical slot (e.g. rhythm.morning_floor, routing.weekly_report, alias.jlc) so updates supersede old rules.',
          },
          'expires_at': {
            'type': 'string',
            'description': 'Optional ISO-8601 timestamp with offset for temporary context windows (e.g. 2027-01-15T23:59:59+08:00).',
          },
          'pinned': {
            'type': 'boolean',
            'description': 'True only for standing Todo planning/routing/boundary rules needed even without keyword overlap.',
          },
          'scope': {
            'type': 'string',
            'description': 'global (default), category:<category_id>, or table:<table_id>.',
          },
          'aliases': {
            'type': 'array',
            'maxItems': 8,
            'items': {'type': 'string', 'maxLength': 48},
            'description':
                'Trigger keywords or speech-recognition proper-noun spellings.',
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
          'Look up saved memories and rules (trilingual zh/ja/en BM25 + ACT-R '
          'recency/usage ranking, not dense vector search). Try key nouns or '
          'aliases, omit query to list recent active memories, and treat '
          'results as potentially stale if the user\'s current words conflict.',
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
          'Update an existing memory in place when the user supplies a durable '
          'correction. Pass id and expected_version from memory_search. Pass '
          'expires_at: null to clear an expiration date.',
      'parameters': {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
          'expected_version': {'type': 'integer', 'minimum': 1},
          'content': {'type': 'string', 'minLength': 1, 'maxLength': 2000},
          'kind': {'type': 'string', 'enum': _kindEnum},
          'topic_key': {'type': 'string', 'maxLength': 80},
          'expires_at': {
            'type': ['string', 'null'],
            'description': 'ISO-8601 timestamp, or null to make permanent.',
          },
          'pinned': {'type': 'boolean'},
          'scope': {'type': 'string'},
          'aliases': {
            'type': 'array',
            'maxItems': 8,
            'items': {'type': 'string', 'maxLength': 48},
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
          'Retire an existing memory ONLY when the user explicitly asks to '
          'forget/remove it or states a saved temporary rule/project is over. '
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

  static DateTime _parseExpiry(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) _invalid();
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed == null) _invalid();
    return parsed.toUtc();
  }

  static String _parseTopicKey(Object? raw) {
    if (raw is! String) _invalid();
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed.length > 80 ||
        !_topicKeyShape.hasMatch(trimmed)) {
      _invalid();
    }
    return trimmed.toLowerCase();
  }

  static String _parseScope(Object? raw) {
    if (raw is! String || !_scopeShape.hasMatch(raw.trim())) _invalid();
    return raw.trim();
  }

  static List<String> _parseAliases(Object? raw) {
    if (raw is! List || raw.length > 8) _invalid();
    final result = <String>[];
    for (final item in raw) {
      if (item is! String) _invalid();
      final trimmed = item.trim();
      if (trimmed.isEmpty || trimmed.runes.length > 48) _invalid();
      result.add(trimmed);
    }
    return List.unmodifiable(result);
  }

  static const _createKeys = {
    'content',
    'kind',
    'topic_key',
    'expires_at',
    'pinned',
    'scope',
    'aliases',
  };

  static const _updateKeys = {'id', 'expected_version', ..._createKeys};

  static ParsedMemoryCreate validate(Map<String, Object?> args) {
    if (args.keys.any((k) => !_createKeys.contains(k)) ||
        args['content'] is! String) {
      _invalid();
    }
    final kind = args['kind'] ?? 'fact';
    final pinned = args['pinned'] ?? false;
    if (kind is! String || !kinds.contains(kind) || pinned is! bool) _invalid();
    return ParsedMemoryCreate(
      content: args['content']! as String,
      kindId: kind,
      topicKey: args['topic_key'] == null
          ? null
          : _parseTopicKey(args['topic_key']),
      expiresAt: args['expires_at'] == null
          ? null
          : _parseExpiry(args['expires_at']),
      pinned: pinned,
      scope: args['scope'] == null ? 'global' : _parseScope(args['scope']),
      aliases: args['aliases'] == null
          ? const []
          : _parseAliases(args['aliases']),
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

  static ParsedMemoryUpdate validateUpdate(Map<String, Object?> args) {
    final id = args['id'];
    final version = args['expected_version'];
    final content = args['content'];
    final kind = args['kind'];
    final hasExpiry = args.containsKey('expires_at');
    final hasTopic = args.containsKey('topic_key');
    final hasPinned = args.containsKey('pinned');
    final hasScope = args.containsKey('scope');
    final hasAliases = args.containsKey('aliases');
    final hasPatch =
        content != null ||
        kind != null ||
        hasExpiry ||
        hasTopic ||
        hasPinned ||
        hasScope ||
        hasAliases;
    if (args.keys.any((k) => !_updateKeys.contains(k)) ||
        id is! String ||
        version is! int ||
        version < 1 ||
        !hasPatch ||
        (content != null && content is! String) ||
        (kind != null && (kind is! String || !kinds.contains(kind))) ||
        (hasPinned && args['pinned'] is! bool)) {
      _invalid();
    }
    validateWorkspaceId(id);
    return ParsedMemoryUpdate(
      id: id,
      expectedVersion: version,
      content: content as String?,
      kindId: kind as String?,
      topicKey: !hasTopic
          ? keepMemoryField
          : (args['topic_key'] == null
                ? null
                : _parseTopicKey(args['topic_key'])),
      expiresAt: !hasExpiry
          ? keepMemoryExpiry
          : (args['expires_at'] == null
                ? null
                : _parseExpiry(args['expires_at'])),
      pinned: args['pinned'] as bool?,
      scope: hasScope ? _parseScope(args['scope']) : null,
      aliases: hasAliases ? _parseAliases(args['aliases']) : null,
    );
  }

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
