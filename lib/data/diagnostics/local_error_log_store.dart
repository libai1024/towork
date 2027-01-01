import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../../domain/diagnostics/error_log_sanitizer.dart';
import '../../domain/diagnostics/local_error_log.dart';
import '../local/export_file.dart';

/// Low-level filesystem adapter allowing deterministic fault injection in tests.
class LocalErrorLogFileOps {
  const LocalErrorLogFileOps();

  void ensureDirectory(Directory directory) {
    if (!directory.existsSync()) {
      directory.createSync(recursive: true);
    }
  }

  bool exists(File file) => file.existsSync();

  int length(File file) => file.lengthSync();

  Uint8List readBytes(File file) => file.readAsBytesSync();

  bool endsWithNewline(File file) {
    final len = file.lengthSync();
    if (len <= 0) return true;
    final raf = file.openSync(mode: FileMode.read);
    try {
      raf.setPositionSync(len - 1);
      return raf.readByteSync() == 0x0A;
    } finally {
      raf.closeSync();
    }
  }

  void appendBytes(File file, Uint8List bytes) {
    final raf = file.openSync(mode: FileMode.append);
    try {
      raf.writeFromSync(bytes);
      raf.flushSync();
    } finally {
      raf.closeSync();
    }
  }

  void rotate(File active, File archive) {
    if (Platform.isWindows && archive.existsSync()) {
      archive.deleteSync();
    }
    active.renameSync(archive.path);
  }

  void deleteIfExists(File file) {
    if (file.existsSync()) {
      file.deleteSync();
    }
  }
}

/// Local-only, per-entrypoint bounded rotating error log store.
///
/// Files live in a dedicated private directory outside SQLite and outside
/// workspace backup exports. Every write is allowlist-sanitized and bounded;
/// storage failures degrade once without throwing or blocking startup.
class LocalErrorLogStore implements LocalErrorLogRepository {
  LocalErrorLogStore({
    Directory? directory,
    Future<Directory> Function()? directoryProvider,
    this.policy = LocalErrorLogPolicy.defaults,
    this._fileOps = const LocalErrorLogFileOps(),
    this.onDegraded,
  }) : assert(
         directory != null || directoryProvider != null,
         'Either directory or directoryProvider must be supplied',
       ),
       _resolvedDirectory = directory,
       _directoryProvider = directoryProvider;

  factory LocalErrorLogStore.defaultStore({
    LocalErrorLogPolicy policy = LocalErrorLogPolicy.defaults,
    void Function()? onDegraded,
  }) {
    return LocalErrorLogStore(
      directoryProvider: () async {
        final support = await getApplicationSupportDirectory();
        return Directory('${support.path}/$directoryName');
      },
      policy: policy,
      onDegraded: onDegraded,
    );
  }

  static const String directoryName = 'local_error_logs';

  @override
  final LocalErrorLogPolicy policy;

  final Future<Directory> Function()? _directoryProvider;
  final LocalErrorLogFileOps _fileOps;
  final void Function()? onDegraded;

  Directory? _resolvedDirectory;
  Future<Directory>? _resolvingDirectory;
  Future<void> _serial = Future<void>.value();
  int _pendingCount = 0;
  bool _degraded = false;
  int _degradationCount = 0;
  int _clearGeneration = 0;

  @override
  bool get isDegraded => _degraded;

  @override
  int get degradationCount => _degradationCount;

  static File activeFile(Directory directory, ErrorLogEntrypoint entrypoint) =>
      File('${directory.path}/error_log_${entrypoint.wireName}.0.ndjson');

  static File archiveFile(Directory directory, ErrorLogEntrypoint entrypoint) =>
      File('${directory.path}/error_log_${entrypoint.wireName}.1.ndjson');

  /// Best-effort warm-up that caches the log directory without throwing.
  Future<void> warmUp() async {
    if (_resolvedDirectory != null || _degraded) return;
    try {
      final dir = await _resolveDirectory();
      _fileOps.ensureDirectory(dir);
    } on Object {
      // Defer degradation to an actual write attempt; never block startup.
    }
  }

  @override
  Future<bool> append(ErrorLogRecord record) {
    if (_degraded) return Future<bool>.value(false);
    final sanitized = ErrorLogSanitizer.sanitizeRecord(record, policy: policy);
    final generation = _clearGeneration;

    // Fast synchronous path when idle and directory is already known so errors
    // shortly before process exit still reach disk immediately.
    final readyDir = _resolvedDirectory;
    if (readyDir != null && _pendingCount == 0) {
      return Future<bool>.value(
        _appendSyncSafe(readyDir, sanitized, generation),
      );
    }

    return _enqueue<bool>(() async {
      if (_degraded || generation != _clearGeneration) return false;
      final dir = await _resolveDirectory();
      return _appendSyncSafe(dir, sanitized, generation);
    }, fallback: false);
  }

  @override
  Future<List<ErrorLogRecord>> readAll() async {
    await flush();
    final dir = await _tryResolveDirectory();
    if (dir == null || !dir.existsSync()) return const <ErrorLogRecord>[];
    return _readAllSync(dir);
  }

  @override
  Future<LocalErrorLogSummary> loadSummary() async {
    await flush();
    final dir = await _tryResolveDirectory();
    if (dir == null || !dir.existsSync()) {
      return LocalErrorLogSummary(
        records: const <ErrorLogRecord>[],
        totalBytes: 0,
        maxTotalBytes: policy.maxTotalBytes,
        degraded: _degraded,
      );
    }
    final records = _readAllSync(dir);
    final totalBytes = _totalBytesSync(dir);
    return LocalErrorLogSummary(
      records: records,
      totalBytes: totalBytes,
      maxTotalBytes: policy.maxTotalBytes,
      degraded: _degraded,
    );
  }

  @override
  Future<void> clear() {
    _clearGeneration++;
    return _enqueue<void>(() async {
      final dir = await _resolveDirectory();
      if (!dir.existsSync()) {
        _degraded = false;
        return;
      }
      for (final entry in ErrorLogEntrypoint.values) {
        _fileOps.deleteIfExists(activeFile(dir, entry));
        _fileOps.deleteIfExists(archiveFile(dir, entry));
      }
      _degraded = false;
    });
  }

  @override
  Future<void> flush() async {
    try {
      await _serial;
    } on Object {
      // Flush waits for completion only; callers handle action-specific errors.
    }
  }

  Future<T> _enqueue<T>(Future<T> Function() action, {T? fallback}) {
    _pendingCount++;
    final completer = Completer<T>();
    _serial = _serial.whenComplete(() async {
      try {
        final result = await action();
        if (!completer.isCompleted) completer.complete(result);
      } on Object catch (error, stack) {
        if (fallback != null) {
          _degradeOnce();
          if (!completer.isCompleted) completer.complete(fallback);
        } else if (!completer.isCompleted) {
          completer.completeError(error, stack);
        }
      } finally {
        _pendingCount--;
      }
    });
    return completer.future;
  }

  Future<Directory> _resolveDirectory() {
    final cached = _resolvedDirectory;
    if (cached != null) return Future<Directory>.value(cached);
    final inFlight = _resolvingDirectory;
    if (inFlight != null) return inFlight;
    final future = _directoryProvider!().then(
      (resolved) {
        _resolvedDirectory = resolved;
        _resolvingDirectory = null;
        return resolved;
      },
      onError: (Object error, StackTrace stack) {
        _resolvingDirectory = null;
        Error.throwWithStackTrace(error, stack);
      },
    );
    _resolvingDirectory = future;
    return future;
  }

  Future<Directory?> _tryResolveDirectory() async {
    try {
      return await _resolveDirectory();
    } on Object {
      return null;
    }
  }

  bool _appendSyncSafe(
    Directory dir,
    ErrorLogRecord sanitized,
    int generation,
  ) {
    if (_degraded || generation != _clearGeneration) return false;
    try {
      _fileOps.ensureDirectory(dir);
      final lineBytes = Uint8List.fromList(
        utf8.encode('${jsonEncode(sanitized.toJson())}\n'),
      );
      final maxFileBytes = policy.maxFileBytes;
      if (lineBytes.length > maxFileBytes) {
        return false;
      }

      final active = activeFile(dir, sanitized.entrypoint);
      final archive = archiveFile(dir, sanitized.entrypoint);

      // Keep archive within its ceiling if a previous policy was larger.
      if (_fileOps.exists(archive) && _fileOps.length(archive) > maxFileBytes) {
        _fileOps.deleteIfExists(archive);
      }

      var currentLength = 0;
      var needsLeadingNewline = false;
      if (_fileOps.exists(active)) {
        currentLength = _fileOps.length(active);
        if (currentLength > maxFileBytes) {
          // Drop unexpectedly oversized active file before writing fresh data.
          _fileOps.deleteIfExists(active);
          currentLength = 0;
        } else if (currentLength > 0) {
          needsLeadingNewline = !_fileOps.endsWithNewline(active);
        }
      }

      final extra = needsLeadingNewline ? 1 : 0;
      if (currentLength > 0 &&
          currentLength + extra + lineBytes.length > maxFileBytes) {
        _fileOps.rotate(active, archive);
        currentLength = 0;
        needsLeadingNewline = false;
      }

      final payload = needsLeadingNewline
          ? Uint8List.fromList(<int>[0x0A, ...lineBytes])
          : lineBytes;
      _fileOps.appendBytes(active, payload);
      return true;
    } on Object {
      _degradeOnce();
      return false;
    }
  }

  void _degradeOnce() {
    if (_degraded) return;
    _degraded = true;
    _degradationCount++;
    try {
      onDegraded?.call();
    } on Object {
      // Never allow a degradation callback to recurse or throw.
    }
  }

  List<ErrorLogRecord> _readAllSync(Directory dir) {
    final indexed = <(ErrorLogRecord, int)>[];
    var order = 0;
    for (final entry in ErrorLogEntrypoint.values) {
      for (final file in <File>[
        archiveFile(dir, entry),
        activeFile(dir, entry),
      ]) {
        if (!_safeExists(file)) continue;
        final bytes = _safeReadBytes(file);
        if (bytes == null || bytes.isEmpty) continue;
        final text = utf8.decode(bytes, allowMalformed: true);
        for (final line in text.split('\n')) {
          final trimmed = line.trim();
          if (trimmed.isEmpty) continue;
          try {
            final decoded = jsonDecode(trimmed);
            final record = ErrorLogSanitizer.tryFromJson(
              decoded,
              policy: policy,
            );
            if (record != null) {
              indexed.add((record, order++));
            }
          } on Object {
            // Ignore malformed or truncated lines without failing intact data.
          }
        }
      }
    }
    indexed.sort((a, b) {
      final cmp = a.$1.recordedAt.compareTo(b.$1.recordedAt);
      return cmp != 0 ? cmp : a.$2.compareTo(b.$2);
    });
    return List<ErrorLogRecord>.unmodifiable(<ErrorLogRecord>[
      for (final item in indexed) item.$1,
    ]);
  }

  int _totalBytesSync(Directory dir) {
    var total = 0;
    for (final entry in ErrorLogEntrypoint.values) {
      for (final file in <File>[
        archiveFile(dir, entry),
        activeFile(dir, entry),
      ]) {
        try {
          if (_fileOps.exists(file)) {
            total += _fileOps.length(file);
          }
        } on Object {
          // Ignore unreadable files while summarizing remaining records.
        }
      }
    }
    return total;
  }

  bool _safeExists(File file) {
    try {
      return _fileOps.exists(file);
    } on Object {
      return false;
    }
  }

  Uint8List? _safeReadBytes(File file) {
    try {
      return _fileOps.readBytes(file);
    } on Object {
      return null;
    }
  }
}

/// Atomically writes an allowlist-filtered JSON export of local error logs.
File writeLocalErrorLogExport(
  Directory directory,
  Iterable<ErrorLogRecord> records, {
  required String appVersion,
  DateTime? at,
  LocalErrorLogPolicy policy = LocalErrorLogPolicy.defaults,
}) {
  final timestamp = (at ?? DateTime.now()).toUtc();
  final payload = ErrorLogSanitizer.buildExportPayload(
    records,
    exportedAt: timestamp,
    appVersion: appVersion,
    policy: policy,
  );
  final file = File(
    '${directory.path}/towork_error_log_${timestamp.microsecondsSinceEpoch}.json',
  );
  return writeAtomicExport(
    file,
    (writer) {
      writer.writeStringSync(
        const JsonEncoder.withIndent('  ').convert(payload),
      );
    },
    validate: (draft) {
      final decoded = jsonDecode(draft.readAsStringSync());
      if (decoded is! Map<String, Object?> ||
          decoded['format'] != 'towork_local_error_log') {
        throw const FormatException('invalid local error log export');
      }
    },
  );
}
