/// Process / engine entrypoint where an error was captured.
enum ErrorLogEntrypoint {
  main('main'),
  quickAssist('quick_assist');

  const ErrorLogEntrypoint(this.wireName);

  final String wireName;

  static ErrorLogEntrypoint? tryParse(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.wireName == raw) return value;
    }
    return null;
  }
}

/// Capture mechanism that recorded a local diagnostic entry.
enum ErrorLogSource {
  flutterFramework('flutter_framework'),
  platformAsync('platform_async'),
  startup('startup');

  const ErrorLogSource(this.wireName);

  final String wireName;

  static ErrorLogSource? tryParse(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.wireName == raw) return value;
    }
    return null;
  }
}

/// Bounded capacity limits for on-device rotating error logs.
///
/// Each entrypoint owns two rotating files (`.0` active and `.1` archive).
/// With two entrypoints, four files at [maxFileBytes] never exceed
/// [maxTotalBytes].
class LocalErrorLogPolicy {
  const LocalErrorLogPolicy({
    this.maxTotalBytes = 256 * 1024,
    this.maxRecordBytes = 4096,
    this.maxFrames = 24,
    this.maxFrameLength = 200,
  }) : assert(maxTotalBytes >= 1024, 'maxTotalBytes must be at least 1024'),
       assert(maxRecordBytes >= 256, 'maxRecordBytes must be at least 256'),
       assert(maxFrames >= 1, 'maxFrames must be at least 1'),
       assert(maxFrameLength >= 64, 'maxFrameLength must be at least 64');

  static const defaults = LocalErrorLogPolicy();

  final int maxTotalBytes;
  final int maxRecordBytes;
  final int maxFrames;
  final int maxFrameLength;

  int get perEntrypointBytes =>
      maxTotalBytes ~/ ErrorLogEntrypoint.values.length;

  int get maxFileBytes => perEntrypointBytes ~/ 2;

  int get effectiveMaxRecordBytes =>
      maxRecordBytes < maxFileBytes ? maxRecordBytes : maxFileBytes;
}

/// Immutable, allowlist-sanitized diagnostic error record.
class ErrorLogRecord {
  ErrorLogRecord({
    this.schema = currentSchema,
    required DateTime recordedAt,
    required this.entrypoint,
    required this.source,
    required this.appVersion,
    required this.errorType,
    required List<String> stackFrames,
  }) : recordedAt = recordedAt.toUtc(),
       stackFrames = List<String>.unmodifiable(stackFrames);

  static const int currentSchema = 1;

  final int schema;
  final DateTime recordedAt;
  final ErrorLogEntrypoint entrypoint;
  final ErrorLogSource source;
  final String appVersion;
  final String errorType;
  final List<String> stackFrames;

  Map<String, Object?> toJson() => <String, Object?>{
    'schema': schema,
    'recorded_at': recordedAt.toIso8601String(),
    'entrypoint': entrypoint.wireName,
    'source': source.wireName,
    'app_version': appVersion,
    'error_type': errorType,
    'stack_frames': stackFrames,
  };
}

/// Snapshot presented in settings diagnostics without depending on SQLite.
class LocalErrorLogSummary {
  LocalErrorLogSummary({
    required List<ErrorLogRecord> records,
    required this.totalBytes,
    required this.maxTotalBytes,
    required this.degraded,
  }) : records = List<ErrorLogRecord>.unmodifiable(records);

  final List<ErrorLogRecord> records;
  final int totalBytes;
  final int maxTotalBytes;
  final bool degraded;
}

/// Domain contract for local-only, bounded diagnostic error log storage.
abstract interface class LocalErrorLogRepository {
  LocalErrorLogPolicy get policy;
  bool get isDegraded;
  int get degradationCount;

  Future<bool> append(ErrorLogRecord record);
  Future<List<ErrorLogRecord>> readAll();
  Future<LocalErrorLogSummary> loadSummary();
  Future<void> clear();
  Future<void> flush();
}
