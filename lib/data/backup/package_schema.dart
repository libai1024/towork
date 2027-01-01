import 'package:crypto/crypto.dart';

import 'package_manifest.dart';

/// Compile-time allowlists, byte limits and path checks for portable backups.
abstract final class BackupSchema {
  static const String appName = 'ToWork';
  static const String formatId = 'towork_portable_backup';
  static const String manifestPath = 'manifest.json';
  static const String stagedDatabaseName = 'towork-free.sqlite';
  static const String stagedAttachmentsDirName = 'attachments';

  static const int currentFormatVersion = 1;
  static const int currentSchemaVersion = 20;
  static const Set<int> supportedSchemaVersions = <int>{
    13,
    14,
    15,
    16,
    17,
    18,
    19,
    20,
  };

  static const int maxArchiveBytes = 512 * 1024 * 1024;
  static const int maxArchiveEntries = 4096;
  static const int maxTotalUncompressedBytes = 512 * 1024 * 1024;
  static const int maxManifestBytes = 4 * 1024 * 1024;
  static const int maxTableFileBytes = 128 * 1024 * 1024;
  static const int maxOriginalAttachmentBytes = 10 * 1024 * 1024;
  static const int maxModelAttachmentBytes = 4 * 1024 * 1024;
  static const int maxInflationRatio = 100;
  static const int entryInflationSlackBytes = 4096;
  static const int totalInflationSlackBytes = 8192;
  static const int maxTableRows = 250000;

  static final RegExp _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static final RegExp _tableFilePattern = RegExp(
    r'^tables/([a-z_]{1,64})\.json$',
  );
  static final RegExp _attachmentFilePattern = RegExp(
    r'^attachments/([A-Za-z0-9_-]{1,128})\.(original\.png|original\.jpg|model\.png)$',
  );
  static final RegExp _sha256Pattern = RegExp(r'^[a-f0-9]{64}$');
  static final RegExp _utcInstantPattern = RegExp(
    r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,6})?Z$',
  );

  static const List<String> coreTables13 = <String>[
    'local_profiles',
    'app_preference_rows',
    'work_categories',
    'work_todo_series',
    'work_todos',
    'work_table_types',
    'work_data_tables',
    'work_data_rows',
    'workspace_operations',
    'local_reports',
    'local_attachments',
  ];

  static const List<String> coreTables14 = <String>[
    'local_profiles',
    'app_preference_rows',
    'work_categories',
    'work_todo_series',
    'work_todos',
    'work_table_types',
    'work_data_tables',
    'work_data_rows',
    'workspace_operations',
    'local_reports',
    'report_periods',
    'report_revisions',
    'local_attachments',
  ];

  static const reviewTables = ['memory_reviews', 'memory_entities'];
  static const captureTables = ['capture_log', 'capture_todo_links'];

  static const List<String> conversationTables = <String>[
    'chat_conversations',
    'agent_run_rows',
    'agent_run_events',
    'chat_turns',
  ];

  static const List<String> memoryTables = <String>[
    'local_memory_state',
    'local_memories',
  ];

  static const List<String> excludedTables = <String>[
    'provider_configurations',
    'provider_accounts',
    'credential_cleanup',
    'local_job_rows',
    'notification_attempts',
    'capture_metric_events',
  ];

  static const List<String> _localReportsColumns13 = <String>[
    'id',
    'kind',
    'start_at',
    'end_at',
    'timezone',
    'snapshot',
    'status',
    'summary',
    'template_id',
    'created_at',
    'updated_at',
  ];

  static const List<String> _localReportsColumns14 = <String>[
    ..._localReportsColumns13,
    'period_state',
    'revision',
    'metrics_hash',
    'metrics_version',
    'summary_hash',
    'summary_revision',
  ];

  static const Map<String, List<String>> _commonColumns =
      <String, List<String>>{
        'local_profiles': <String>[
          'singleton_id',
          'local_user_id',
          'nickname',
          'version',
          'created_at',
        ],
        'app_preference_rows': <String>['singleton_id', 'version', 'payload'],
        'work_categories': <String>[
          'id',
          'version',
          'parent_id',
          'archived',
          'sort_order',
          'payload',
          'created_at',
          'updated_at',
          'deleted_at',
        ],
        'work_todo_series': <String>[
          'id',
          'version',
          'payload',
          'created_at',
          'updated_at',
          'deleted_at',
        ],
        'work_todos': <String>[
          'series_id',
          'occurrence_key',
          'occurrence_index',
          'id',
          'version',
          'category_id',
          'status',
          'due_at',
          'sort_order',
          'payload',
          'created_at',
          'updated_at',
          'deleted_at',
        ],
        'work_table_types': <String>[
          'id',
          'version',
          'payload',
          'created_at',
          'updated_at',
          'deleted_at',
        ],
        'work_data_tables': <String>[
          'type_id',
          'archived',
          'schema_revision',
          'id',
          'version',
          'payload',
          'created_at',
          'updated_at',
          'deleted_at',
        ],
        'work_data_rows': <String>[
          'table_id',
          'id',
          'version',
          'payload',
          'created_at',
          'updated_at',
          'deleted_at',
        ],
        'workspace_operations': <String>[
          'operation_id',
          'request_digest',
          'source',
          'undo_of',
          'receipt',
          'changes',
          'committed_at',
        ],
        'report_periods': <String>['period_key', 'report_id'],
        'report_revisions': <String>[
          'report_id',
          'revision',
          'document',
          'operation_id',
        ],
        'local_attachments': <String>[
          'id',
          'input_id',
          'table_id',
          'display_name',
          'mime',
          'original_hash',
          'original_size',
          'model_hash',
          'model_size',
          'width',
          'height',
          'state',
          'created_at',
        ],
        'chat_conversations': <String>[
          'id',
          'title',
          'revision',
          'created_at',
          'updated_at',
          'deleted_at',
        ],
        'chat_turns': <String>[
          'input_id',
          'session_id',
          'run_id',
          'content',
          'position',
          'history_start',
          'created_at',
          'agent_enabled',
          'undone_at',
        ],
        'agent_run_rows': <String>[
          'id',
          'session_id',
          'input_id',
          'revision',
          'status',
          'initial_request',
          'payload',
        ],
        'agent_run_events': <String>['run_id', 'sequence', 'payload'],
        'local_memories': <String>[
          'id',
          'epoch',
          'kind_id',
          'content',
          'source',
          'source_message_id',
          'source_session_id',
          'source_record_id',
          'confidence',
          'expires_at',
          'version',
          'created_at',
          'updated_at',
          'deleted_at',
        ],
        'capture_log': <String>[
          'capture_id',
          'operation_id',
          'entry_source',
          'raw_text',
          'parse_state',
          'commit_state',
          'item_count',
          'series_id',
          'attempt_count',
          'first_attempt_failed',
          'last_failure_code',
          'latency_ms',
          'created_at',
          'committed_at',
          'undone_at',
          'raw_cleared_at',
          'deleted_at',
        ],
        'capture_todo_links': <String>[
          'capture_id',
          'operation_id',
          'todo_id',
          'series_id',
          'item_index',
          'is_primary',
          'parse_state',
          'created_at',
          'deleted_at',
        ],
        'memory_reviews': <String>[
          'memory_id',
          'status',
          'occurred_at',
          'source_todo_id',
          'source_capture_id',
          'reviewed_at',
          'updated_at',
        ],
        'memory_entities': <String>[
          'memory_id',
          'entity_type',
          'entity_id',
          'entity_label',
          'created_at',
        ],
        'local_memory_state': <String>['id', 'epoch', 'paused', 'updated_at'],
      };

  static List<String> whitelistedTables(int schemaVersion) => <String>[
    ...(schemaVersion == 13 ? coreTables13 : coreTables14),
    ...conversationTables,
    ...memoryTables,
    if (schemaVersion >= 18) ...reviewTables,
    if (schemaVersion >= 17) ...captureTables,
  ];

  static List<String> inScopeTables({
    required int schemaVersion,
    required bool conversations,
    required bool memories,
    bool captures = false,
  }) => <String>[
    ...(schemaVersion == 13 ? coreTables13 : coreTables14),
    if (conversations) ...conversationTables,
    if (memories) ...memoryTables,
    if (schemaVersion >= 18 && memories) ...reviewTables,
    if (schemaVersion >= 17 && captures) ...captureTables,
  ];

  static List<String> columnsFor(String table, int schemaVersion) {
    if (table == 'local_reports') {
      return schemaVersion == 13
          ? _localReportsColumns13
          : _localReportsColumns14;
    }
    if ((table == 'report_periods' || table == 'report_revisions') &&
        schemaVersion < 14) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    final columns = _commonColumns[table];
    if (columns == null) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    if (table == 'local_memories' && schemaVersion >= 20) {
      return [
        ...columns,
        'topic_key',
        'scope',
        'aliases',
        'pinned',
        'superseded_by',
        'use_count',
        'last_used_at',
        'replaces_id',
        'replaces_version',
      ];
    }
    return columns;
  }

  static String tableEntryPath(String table) => 'tables/$table.json';

  static String originalAttachmentSuffix(String mime) => switch (mime) {
    'image/png' => 'original.png',
    'image/jpeg' => 'original.jpg',
    _ => throw const BackupFormatException(BackupFormatException.invalidFormat),
  };

  static String originalAttachmentEntryPath(String id, String mime) =>
      'attachments/$id.${originalAttachmentSuffix(mime)}';

  static String modelAttachmentEntryPath(String id) =>
      'attachments/$id.model.png';

  static bool isSha256Hex(String value) => _sha256Pattern.hasMatch(value);

  static String sha256Bytes(List<int> bytes) =>
      sha256.convert(bytes).toString();

  static bool isValidIdentifier(Object? value) =>
      value is String && _idPattern.hasMatch(value);

  static String requireIdentifier(Object? value) {
    if (value is! String || !_idPattern.hasMatch(value)) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    return value;
  }

  static String requireAppVersion(Object? value) {
    if (value is! String) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    final trimmed = value.trim();
    if (trimmed.isEmpty ||
        trimmed.length > 64 ||
        trimmed != value ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(trimmed)) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    return trimmed;
  }

  static DateTime parseStrictUtcInstant(Object? value) {
    if (value is! String || !_utcInstantPattern.hasMatch(value)) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    final parsed = DateTime.tryParse(value);
    if (parsed == null ||
        parsed.toIso8601String().substring(0, 19) != value.substring(0, 19)) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    return parsed.toUtc();
  }

  static void validateArchiveEntryPath(
    String path, {
    bool allowManifest = true,
  }) {
    if (path.isEmpty ||
        path.length > 240 ||
        path.startsWith('/') ||
        path.endsWith('/') ||
        path.contains('\\') ||
        path.contains(':') ||
        path.contains('//') ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(path)) {
      throw const BackupFormatException(BackupFormatException.invalidPath);
    }
    final segments = path.split('/');
    if (segments.any((s) => s.isEmpty || s == '.' || s == '..')) {
      throw const BackupFormatException(BackupFormatException.invalidPath);
    }
    if (path == manifestPath) {
      if (!allowManifest) {
        throw const BackupFormatException(BackupFormatException.invalidFormat);
      }
      return;
    }
    if (_tableFilePattern.hasMatch(path) ||
        _attachmentFilePattern.hasMatch(path)) {
      return;
    }
    throw const BackupFormatException(BackupFormatException.invalidPath);
  }

  static int maxBytesForEntry(String path) {
    if (path == manifestPath) return maxManifestBytes;
    if (path.startsWith('tables/')) return maxTableFileBytes;
    if (path.endsWith('.model.png')) return maxModelAttachmentBytes;
    if (path.endsWith('.original.png') || path.endsWith('.original.jpg')) {
      return maxOriginalAttachmentBytes;
    }
    throw const BackupFormatException(BackupFormatException.invalidPath);
  }
}
