import '../domain/memory/memory_retriever.dart';
import '../domain/repositories/memory_persistence.dart';
import '../domain/workspace/workspace_commands.dart';

/// The caller distinguishes explicit null (clear) from an omitted update key.
class MemoryFields {
  const MemoryFields(
    this.topicKey,
    this.scope,
    this.aliases,
    this.pinned,
    this.expiresAt,
  );

  final String? topicKey;
  final String? scope;
  final List<String>? aliases;
  final bool? pinned;
  final DateTime? expiresAt;

  static const keys = {'topic_key', 'scope', 'aliases', 'pinned', 'expires_at'};

  static Map<String, Object?> schema({bool updating = false}) => {
    'topic_key': {
      'type': updating ? ['string', 'null'] : 'string',
      'maxLength': 80,
      'description': 'Stable rule slot within scope, e.g. rhythm.morning_floor. Only one confirmed rule per slot.',
    },
    'scope': {
      'type': 'string',
      'description': 'global, category:<id> or table:<id>',
    },
    'pinned': {
      'type': 'boolean',
      'description': 'Only for standing rules needed without a keyword match.',
    },
    'aliases': {
      'type': 'array',
      'maxItems': 12,
      'items': {'type': 'string', 'minLength': 1, 'maxLength': 48},
    },
    'expires_at': {
      'type': updating ? ['string', 'null'] : 'string',
      'description':
          'ISO 8601 with Z or an explicit offset for a temporary rule.',
    },
  };
  static Never _invalid() =>
      throw const WorkspaceFailure(WorkspaceFailureCode.validation);

  static DateTime timestamp(String text) {
    final match = RegExp(
      r'^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)(?:\.\d{1,6})?(?:Z|[+-](?:0\d|1[0-3]):[0-5]\d|[+-]14:00)$',
    ).firstMatch(text);
    if (match == null) _invalid();
    final wall = DateTime.tryParse('${match[1]}Z');
    if (wall == null || wall.toIso8601String().substring(0, 19) != match[1]) {
      _invalid();
    }
    return DateTime.parse(text).toUtc();
  }

  factory MemoryFields.parse(
    Map<String, Object?> args, {
    bool updating = false,
  }) {
    for (final key in keys) {
      if (args.containsKey(key) &&
          args[key] == null &&
          !(updating && (key == 'expires_at' || key == 'topic_key'))) {
        _invalid();
      }
    }
    final topic = args['topic_key'],
        scope = args['scope'],
        aliases = args['aliases'],
        pinned = args['pinned'],
        expiry = args['expires_at'];
    if (topic != null && (topic is! String || topic.trim().isEmpty) ||
        scope != null && (scope is! String || scope.trim().isEmpty) ||
        pinned != null && pinned is! bool ||
        aliases != null &&
            (aliases is! List ||
                aliases.length > 12 ||
                aliases.any(
                  (e) =>
                      e is! String || e.trim().isEmpty || e.contains('\u0000'),
                )) ||
        expiry != null && expiry is! String) {
      _invalid();
    }
    try {
      return MemoryFields(
        MemoryHygiene.normalizeTopicKey(topic as String?),
        scope == null ? null : MemoryHygiene.normalizeScope(scope as String),
        aliases == null
            ? null
            : MemoryHygiene.normalizeAliases((aliases as List).cast<String>()),
        pinned as bool?,
        expiry == null ? null : timestamp(expiry as String),
      );
    } on MemoryPersistenceFailure {
      _invalid();
    }
  }
}
