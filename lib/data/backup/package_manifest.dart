import 'package_schema.dart';

/// Deterministic, sanitized failure raised when writing, inspecting or staging
/// a portable workspace backup package.
class BackupFormatException implements Exception {
  const BackupFormatException(this.code);

  static const String unsupportedVersion = 'unsupported_version';
  static const String sizeLimit = 'size_limit';
  static const String invalidPath = 'invalid_path';
  static const String checksum = 'checksum';
  static const String missingAttachment = 'missing_attachment';
  static const String invalidReference = 'invalid_reference';
  static const String invalidFormat = 'invalid_format';
  static const String writeFailed = 'backup_write_failed';

  final String code;

  @override
  String toString() => 'BackupFormatException($code)';
}

/// Verified byte size and lowercase SHA-256 digest of one archive payload file.
class BackupFileDigest {
  const BackupFileDigest({required this.size, required this.sha256});

  final int size;
  final String sha256;

  Map<String, Object?> toJson() => <String, Object?>{
    'size': size,
    'sha256': sha256,
  };

  factory BackupFileDigest.fromJson(Object? raw, {required int maxBytes}) {
    if (raw is! Map<Object?, Object?> ||
        raw.length != 2 ||
        !raw.containsKey('size') ||
        !raw.containsKey('sha256')) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    final size = raw['size'];
    final digest = raw['sha256'];
    if (size is! int ||
        size < 0 ||
        digest is! String ||
        !BackupSchema.isSha256Hex(digest)) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    if (size > maxBytes) {
      throw const BackupFormatException(BackupFormatException.sizeLimit);
    }
    return BackupFileDigest(size: size, sha256: digest);
  }
}

/// Verified metadata of a portable workspace backup package (`manifest.json`).
class BackupManifest {
  BackupManifest({
    required this.id,
    required this.userId,
    required DateTime createdAt,
    required Map<String, int> counts,
    required this.conversations,
    required this.memories,
    this.captures = false,
    required this.schemaVersion,
    this.formatVersion = BackupSchema.currentFormatVersion,
    this.appVersion = 'unknown',
    this.encrypted = false,
    Map<String, BackupFileDigest> files = const <String, BackupFileDigest>{},
  }) : createdAt = createdAt.toUtc(),
       counts = Map<String, int>.unmodifiable(counts),
       files = Map<String, BackupFileDigest>.unmodifiable(files);

  final String id;
  final String userId;
  final DateTime createdAt;
  final Map<String, int> counts;
  final bool conversations;
  final bool memories;
  final bool captures;
  final int schemaVersion;
  final int formatVersion;
  final String appVersion;
  final bool encrypted;
  final Map<String, BackupFileDigest> files;

  Map<String, Object?> toJson() => <String, Object?>{
    'app': BackupSchema.appName,
    'format': BackupSchema.formatId,
    'format_version': formatVersion,
    'backup_id': id,
    'schema_version': schemaVersion,
    'app_version': appVersion,
    'created_at': createdAt.toUtc().toIso8601String(),
    'local_user_id': userId,
    'encrypted': encrypted,
    'credentials_included': false,
    'scope': <String, Object?>{
      'conversations': conversations,
      'memories': memories,
      if (schemaVersion >= 17) 'captures': captures,
    },
    'counts': counts,
    'files': <String, Object?>{
      for (final entry in files.entries) entry.key: entry.value.toJson(),
    },
  };

  factory BackupManifest.fromJson(Object? raw) {
    if (raw is! Map<Object?, Object?>) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    const allowedKeys = <String>{
      'app',
      'format',
      'format_version',
      'backup_id',
      'schema_version',
      'app_version',
      'created_at',
      'local_user_id',
      'encrypted',
      'credentials_included',
      'scope',
      'counts',
      'files',
    };
    if (raw.keys.any((key) => key is! String || !allowedKeys.contains(key))) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    if (raw['app'] != BackupSchema.appName ||
        raw['format'] != BackupSchema.formatId) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    final formatVersion = raw['format_version'];
    if (formatVersion is! int) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    if (formatVersion != BackupSchema.currentFormatVersion) {
      throw const BackupFormatException(
        BackupFormatException.unsupportedVersion,
      );
    }
    final encrypted = raw['encrypted'];
    if (encrypted is! bool) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    if (encrypted) {
      throw const BackupFormatException(
        BackupFormatException.unsupportedVersion,
      );
    }
    final credentialsIncluded = raw['credentials_included'];
    if (credentialsIncluded is! bool || credentialsIncluded) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    final schemaVersion = raw['schema_version'];
    if (schemaVersion is! int) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    if (!BackupSchema.supportedSchemaVersions.contains(schemaVersion)) {
      throw const BackupFormatException(
        BackupFormatException.unsupportedVersion,
      );
    }
    final id = BackupSchema.requireIdentifier(raw['backup_id']);
    final userId = BackupSchema.requireIdentifier(raw['local_user_id']);
    final appVersion = BackupSchema.requireAppVersion(raw['app_version']);
    final createdAt = BackupSchema.parseStrictUtcInstant(raw['created_at']);

    final scopeRaw = raw['scope'];
    if (scopeRaw is! Map<Object?, Object?> ||
        scopeRaw.length != (schemaVersion >= 17 ? 3 : 2) ||
        (schemaVersion >= 17 && scopeRaw['captures'] is! bool) ||
        scopeRaw['conversations'] is! bool ||
        scopeRaw['memories'] is! bool) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    final captures = scopeRaw['captures'] == true;
    final conversations = scopeRaw['conversations']! as bool;
    final memories = scopeRaw['memories']! as bool;

    final countsRaw = raw['counts'];
    if (countsRaw is! Map<Object?, Object?>) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    final whitelisted = BackupSchema.whitelistedTables(schemaVersion);
    final whitelistedSet = whitelisted.toSet();
    for (final entry in countsRaw.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is! String ||
          !whitelistedSet.contains(key) ||
          value is! int ||
          value < 0) {
        throw const BackupFormatException(BackupFormatException.invalidFormat);
      }
      if (value > BackupSchema.maxTableRows) {
        throw const BackupFormatException(BackupFormatException.sizeLimit);
      }
    }
    final counts = <String, int>{
      for (final table in whitelisted) table: (countsRaw[table] as int?) ?? 0,
    };
    if (!captures &&
        BackupSchema.captureTables.any((t) => (counts[t] ?? 0) != 0)) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    if (!conversations &&
        BackupSchema.conversationTables.any((t) => counts[t]! != 0)) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    if (!memories &&
        [
          ...BackupSchema.memoryTables,
          ...BackupSchema.reviewTables,
        ].any((t) => (counts[t] ?? 0) != 0)) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }

    final filesRaw = raw['files'];
    if (filesRaw is! Map<Object?, Object?>) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    if (filesRaw.length > BackupSchema.maxArchiveEntries) {
      throw const BackupFormatException(BackupFormatException.sizeLimit);
    }
    final files = <String, BackupFileDigest>{};
    var totalDeclared = 0;
    for (final entry in filesRaw.entries) {
      final path = entry.key;
      if (path is! String) {
        throw const BackupFormatException(BackupFormatException.invalidFormat);
      }
      BackupSchema.validateArchiveEntryPath(path, allowManifest: false);
      final maxBytes = BackupSchema.maxBytesForEntry(path);
      final digest = BackupFileDigest.fromJson(entry.value, maxBytes: maxBytes);
      totalDeclared += digest.size;
      if (totalDeclared > BackupSchema.maxTotalUncompressedBytes) {
        throw const BackupFormatException(BackupFormatException.sizeLimit);
      }
      files[path] = digest;
    }

    return BackupManifest(
      id: id,
      userId: userId,
      createdAt: createdAt,
      counts: counts,
      captures: captures,
      conversations: conversations,
      memories: memories,
      schemaVersion: schemaVersion,
      formatVersion: formatVersion,
      appVersion: appVersion,
      encrypted: encrypted,
      files: files,
    );
  }
}
