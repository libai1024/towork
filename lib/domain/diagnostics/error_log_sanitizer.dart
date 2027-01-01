import 'dart:convert';

import 'local_error_log.dart';

/// Strict allowlist sanitizer for local error diagnostics.
///
/// Exception messages, request payloads, credentials, absolute filesystem paths,
/// and user content are never read or copied. Only structural Dart metadata and
/// parsed stack frame coordinates matching the allowlist survive.
abstract final class ErrorLogSanitizer {
  static const String unknownVersion = 'unknown';
  static const String unknownErrorType = 'UnknownError';
  static const String truncatedFrame = '<truncated>';
  static const String asyncGapFrame = '<async>';

  static final RegExp _versionPattern = RegExp(
    r'^\d{1,4}\.\d{1,4}\.\d{1,4}(?:-[A-Za-z0-9.]{1,16})?(?:\+\d{1,8}|\s*\(\d{1,8}\))?$',
  );
  static final RegExp _errorTypePattern = RegExp(
    r'^[A-Za-z_][A-Za-z0-9_]{0,63}$',
  );
  static final RegExp _dartFramePattern = RegExp(
    r'^#(\d{1,3})\s+(.+?)\s+\(([^()]+)\)$',
  );
  static final RegExp _aotAbsFramePattern = RegExp(
    r'^(?:#(\d{1,3})\s+)?abs\s+[0-9a-fA-F]+\s+virt\s+([0-9a-fA-F]{1,16})\s+([A-Za-z0-9_]{1,64}\+0x[0-9a-fA-F]{1,12})$',
  );
  static final RegExp _sanitizedAotPattern = RegExp(
    r'^(?:#\d{1,3}\s+)?virt\s+[0-9a-fA-F]{1,16}\s+[A-Za-z0-9_]{1,64}\+0x[0-9a-fA-F]{1,12}$',
  );
  static final RegExp _buildIdPattern = RegExp(
    r"^build_id:\s*'?([0-9a-fA-F]{8,64})'?$",
  );
  static final RegExp _symbolSegmentPattern = RegExp(
    r'^[A-Za-z_$][A-Za-z0-9_$]{0,48}$',
  );
  static final RegExp _secretPrefixPattern = RegExp(
    r'^(?:sk_|pk_|rk_|ghp_|gho_|github_pat_|aiza|akia|xox[baprs])',
    caseSensitive: false,
  );
  static final RegExp _packageLocationPattern = RegExp(
    r'^package:([a-z][a-z0-9_]{0,40})/([A-Za-z0-9_/-]{1,140}\.dart)(?::(\d{1,6})(?::(\d{1,6}))?)?$',
  );
  static final RegExp _dartLocationPattern = RegExp(
    r'^dart:([a-z_][a-z0-9_-]{0,30})(?:/([A-Za-z0-9_/-]{1,120}\.dart))?(?::(\d{1,6})(?::(\d{1,6}))?)?$',
  );
  static final RegExp _appLocationPattern = RegExp(
    r'^app:((?:lib|test)/[A-Za-z0-9_/-]{1,140}\.dart)(?::(\d{1,6})(?::(\d{1,6}))?)?$',
  );
  static final RegExp _sanitizedLocalPattern = RegExp(
    r'^<local>(?::\d{1,6}(?::\d{1,6})?)?$',
  );
  static final RegExp _localLineSuffixPattern = RegExp(
    r'^(.*?)(?::(\d{1,6})(?::(\d{1,6}))?)?$',
  );
  static final RegExp _safeAppSubpathPattern = RegExp(
    r'/(lib|test)/([a-z0-9_/-]{1,140}\.dart)$',
  );

  /// Parses an untrusted JSON object and re-applies the strict allowlist.
  static ErrorLogRecord? tryFromJson(
    Object? raw, {
    LocalErrorLogPolicy policy = LocalErrorLogPolicy.defaults,
  }) {
    if (raw is! Map<Object?, Object?>) return null;
    final schemaRaw = raw['schema'];
    if (schemaRaw is! int || schemaRaw != ErrorLogRecord.currentSchema) {
      return null;
    }
    final recordedRaw = raw['recorded_at'];
    if (recordedRaw is! String) return null;
    final recordedAt = DateTime.tryParse(recordedRaw);
    if (recordedAt == null) return null;
    final entrypoint = ErrorLogEntrypoint.tryParse(raw['entrypoint']);
    if (entrypoint == null) return null;
    final source = ErrorLogSource.tryParse(raw['source']);
    if (source == null) return null;
    final errorTypeRaw = raw['error_type'];
    if (errorTypeRaw is! String) return null;
    final appVersionRaw = raw['app_version'];
    final framesRaw = raw['stack_frames'];
    final rawFrames = <String>[];
    if (framesRaw is List<Object?>) {
      for (final item in framesRaw) {
        if (item is String) rawFrames.add(item);
      }
    }
    return sanitizeRecord(
      ErrorLogRecord(
        schema: ErrorLogRecord.currentSchema,
        recordedAt: recordedAt.toUtc(),
        entrypoint: entrypoint,
        source: source,
        appVersion: appVersionRaw is String ? appVersionRaw : 'unknown',
        errorType: errorTypeRaw,
        stackFrames: rawFrames,
      ),
      policy: policy,
    );
  }

  static String sanitizeAppVersion(String? raw) {
    if (raw == null) return unknownVersion;
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed.contains('..') ||
        !_versionPattern.hasMatch(trimmed) ||
        _secretPrefixPattern.hasMatch(trimmed)) {
      return unknownVersion;
    }
    return trimmed;
  }

  /// Extracts only the runtime type name without ever calling `error.toString()`.
  static String sanitizeErrorType(Object? error) {
    if (error == null) return unknownErrorType;
    return sanitizeErrorTypeName(error.runtimeType.toString());
  }

  static String sanitizeErrorTypeName(String? raw) {
    if (raw == null) return unknownErrorType;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return unknownErrorType;
    final genericIndex = trimmed.indexOf('<');
    final base = genericIndex >= 0
        ? trimmed.substring(0, genericIndex)
        : trimmed;
    if (!_errorTypePattern.hasMatch(base) ||
        _secretPrefixPattern.hasMatch(base)) {
      return unknownErrorType;
    }
    return base;
  }

  static List<String> sanitizeStackTrace(
    StackTrace? stackTrace, {
    int maxFrames = 24,
    int maxFrameLength = 200,
  }) {
    if (stackTrace == null) return const <String>[];
    return sanitizeStackFrames(
      stackTrace.toString().split('\n'),
      maxFrames: maxFrames,
      maxFrameLength: maxFrameLength,
    );
  }

  static List<String> sanitizeStackFrames(
    Iterable<String> rawLines, {
    int maxFrames = 24,
    int maxFrameLength = 200,
  }) {
    final frames = <String>[];
    var truncated = false;
    for (final rawLine in rawLines) {
      final sanitized = sanitizeStackFrame(rawLine, maxLength: maxFrameLength);
      if (sanitized == null) continue;
      if (frames.length >= maxFrames) {
        truncated = true;
        break;
      }
      frames.add(sanitized);
    }
    if (truncated && frames.isNotEmpty) {
      if (frames.length >= maxFrames) {
        frames[frames.length - 1] = truncatedFrame;
      } else {
        frames.add(truncatedFrame);
      }
    }
    return List<String>.unmodifiable(frames);
  }

  static String? sanitizeStackFrame(String rawLine, {int maxLength = 200}) {
    final line = rawLine.trim();
    if (line.isEmpty) return null;
    if (line == '<asynchronous suspension>' || line == asyncGapFrame) {
      return asyncGapFrame;
    }
    if (line == truncatedFrame) return truncatedFrame;

    final buildId = _buildIdPattern.firstMatch(line);
    if (buildId != null) {
      return 'build_id:${buildId.group(1)}';
    }

    final aot = _aotAbsFramePattern.firstMatch(line);
    if (aot != null) {
      final index = aot.group(1);
      final virt = aot.group(2)!;
      final sym = aot.group(3)!;
      final formatted = index == null
          ? 'virt $virt $sym'
          : '#$index virt $virt $sym';
      return formatted.length <= maxLength ? formatted : null;
    }
    if (_sanitizedAotPattern.hasMatch(line)) {
      return line.length <= maxLength ? line : null;
    }

    final dart = _dartFramePattern.firstMatch(line);
    if (dart == null) return null;

    final index = dart.group(1)!;
    final symbol = _sanitizeSymbol(dart.group(2)!);
    final location = _sanitizeLocation(dart.group(3)!);
    final candidate = '#$index $symbol ($location)';
    if (candidate.length <= maxLength) return candidate;

    final compact = '#$index <symbol> ($location)';
    if (compact.length <= maxLength) return compact;
    return '#$index <symbol> (<redacted>)';
  }

  static String _sanitizeSymbol(String raw) {
    var trimmed = raw.trim();
    if (trimmed.startsWith('new ')) {
      trimmed = trimmed.substring(4).trimLeft();
    }
    if (trimmed.isEmpty || trimmed.length > 80) return '<symbol>';

    final parts = trimmed.split('.');
    final safe = <String>[];
    for (final part in parts) {
      if (part == '<anonymous closure>' || part == '<closure>') {
        safe.add('<closure>');
      } else if (_symbolSegmentPattern.hasMatch(part) &&
          !_secretPrefixPattern.hasMatch(part)) {
        safe.add(part);
      } else {
        return '<symbol>';
      }
    }
    return safe.isEmpty ? '<symbol>' : safe.join('.');
  }

  static String _sanitizeLocation(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed.contains('?') ||
        trimmed.contains('#') ||
        trimmed.contains('@') ||
        trimmed.contains(' ')) {
      return '<redacted>';
    }
    if (trimmed == '<redacted>' || _sanitizedLocalPattern.hasMatch(trimmed)) {
      return trimmed;
    }

    final pkg = _packageLocationPattern.firstMatch(trimmed);
    if (pkg != null) {
      final path = pkg.group(2)!;
      if (path.contains('..') || path.contains('//')) return '<redacted>';
      return _formatWithCoords(
        'package:${pkg.group(1)}/$path',
        pkg.group(3),
        pkg.group(4),
      );
    }

    final dart = _dartLocationPattern.firstMatch(trimmed);
    if (dart != null) {
      final path = dart.group(2);
      if (path != null && (path.contains('..') || path.contains('//'))) {
        return '<redacted>';
      }
      final base = path == null
          ? 'dart:${dart.group(1)}'
          : 'dart:${dart.group(1)}/$path';
      return _formatWithCoords(base, dart.group(3), dart.group(4));
    }

    final app = _appLocationPattern.firstMatch(trimmed);
    if (app != null) {
      final path = app.group(1)!;
      if (path.contains('..') || path.contains('//')) return '<redacted>';
      return _formatWithCoords('app:$path', app.group(2), app.group(3));
    }

    final isLocalPath =
        trimmed.startsWith('file://') ||
        trimmed.startsWith('/') ||
        RegExp(r'^[A-Za-z]:[\\/]').hasMatch(trimmed);
    if (isLocalPath) {
      final normalized = trimmed.replaceAll('\\', '/');
      final split = _localLineSuffixPattern.firstMatch(normalized);
      final pathOnly = split?.group(1) ?? normalized;
      final line = split?.group(2);
      final col = split?.group(3);
      final sub = _safeAppSubpathPattern.firstMatch(pathOnly);
      if (sub != null) {
        final rel = '${sub.group(1)}/${sub.group(2)}';
        if (!rel.contains('..') && !rel.contains('//')) {
          return _formatWithCoords('app:$rel', line, col);
        }
      }
      return _formatWithCoords('<local>', line, col);
    }

    return '<redacted>';
  }

  static String _formatWithCoords(String base, String? line, String? col) {
    if (line == null) return base;
    if (col == null) return '$base:$line';
    return '$base:$line:$col';
  }

  /// Builds a sanitized record from a live exception without reading its text.
  static ErrorLogRecord buildRecord({
    required ErrorLogEntrypoint entrypoint,
    required ErrorLogSource source,
    required Object error,
    StackTrace? stackTrace,
    String? appVersion,
    DateTime? recordedAt,
    LocalErrorLogPolicy policy = LocalErrorLogPolicy.defaults,
  }) {
    return sanitizeRecord(
      ErrorLogRecord(
        recordedAt: (recordedAt ?? DateTime.now()).toUtc(),
        entrypoint: entrypoint,
        source: source,
        appVersion: sanitizeAppVersion(appVersion),
        errorType: sanitizeErrorType(error),
        stackFrames: sanitizeStackTrace(
          stackTrace,
          maxFrames: policy.maxFrames,
          maxFrameLength: policy.maxFrameLength,
        ),
      ),
      policy: policy,
    );
  }

  /// Re-applies the allowlist and enforces the serialized UTF-8 byte ceiling.
  static ErrorLogRecord sanitizeRecord(
    ErrorLogRecord record, {
    LocalErrorLogPolicy policy = LocalErrorLogPolicy.defaults,
  }) {
    var version = sanitizeAppVersion(record.appVersion);
    var errorType = sanitizeErrorTypeName(record.errorType);
    var frames = sanitizeStackFrames(
      record.stackFrames,
      maxFrames: policy.maxFrames,
      maxFrameLength: policy.maxFrameLength,
    ).toList();

    final maxBytes = policy.effectiveMaxRecordBytes;
    ErrorLogRecord current() => ErrorLogRecord(
      schema: ErrorLogRecord.currentSchema,
      recordedAt: record.recordedAt.toUtc(),
      entrypoint: record.entrypoint,
      source: record.source,
      appVersion: version,
      errorType: errorType,
      stackFrames: frames,
    );

    int encodedLength(ErrorLogRecord candidate) =>
        utf8.encode('${jsonEncode(candidate.toJson())}\n').length;

    var candidate = current();
    if (encodedLength(candidate) <= maxBytes) return candidate;

    while (frames.isNotEmpty) {
      frames.removeLast();
      final withMarker = frames.isEmpty
          ? <String>[truncatedFrame]
          : <String>[...frames, truncatedFrame];
      final marked = ErrorLogRecord(
        schema: ErrorLogRecord.currentSchema,
        recordedAt: record.recordedAt.toUtc(),
        entrypoint: record.entrypoint,
        source: record.source,
        appVersion: version,
        errorType: errorType,
        stackFrames: withMarker,
      );
      if (encodedLength(marked) <= maxBytes) return marked;
      candidate = current();
      if (encodedLength(candidate) <= maxBytes) return candidate;
    }

    if (encodedLength(candidate) > maxBytes && version.length > 8) {
      version = version.substring(0, 8);
      candidate = current();
    }
    if (encodedLength(candidate) > maxBytes && errorType.length > 16) {
      errorType = errorType.substring(0, 16);
      candidate = current();
    }
    return candidate;
  }

  /// Merges records chronologically and re-applies the allowlist before export.
  static Map<String, Object?> buildExportPayload(
    Iterable<ErrorLogRecord> records, {
    required DateTime exportedAt,
    required String appVersion,
    LocalErrorLogPolicy policy = LocalErrorLogPolicy.defaults,
  }) {
    final sanitized =
        <ErrorLogRecord>[
          for (final record in records) sanitizeRecord(record, policy: policy),
        ]..sort((a, b) {
          final cmp = a.recordedAt.compareTo(b.recordedAt);
          if (cmp != 0) return cmp;
          return a.entrypoint.wireName.compareTo(b.entrypoint.wireName);
        });

    return <String, Object?>{
      'app': 'ToWork',
      'format': 'towork_local_error_log',
      'schema': ErrorLogRecord.currentSchema,
      'exported_at': exportedAt.toUtc().toIso8601String(),
      'app_version': sanitizeAppVersion(appVersion),
      'count': sanitized.length,
      'records': <Map<String, Object?>>[
        for (final record in sanitized) record.toJson(),
      ],
    };
  }
}
