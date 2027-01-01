import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/diagnostics/local_error_log_store.dart';
import '../domain/diagnostics/error_log_sanitizer.dart';
import '../domain/diagnostics/local_error_log.dart';
import 'exports.dart';
import 'local_error_log_capture.dart';
import 'providers.dart';

typedef LocalErrorLogStartupRecorder = Future<bool> Function(
  Object error,
  StackTrace? stackTrace,
);

typedef LocalErrorLogExporter = Future<ExportReceipt?> Function({
  required bool Function() active,
});

/// Active error capture instance installed by `main()` or `assistMain()`.
final localErrorLogCaptureProvider = Provider<LocalErrorLogCapture?>(
  (ref) => LocalErrorLogCapture.active,
);

/// On-device rotating error log store, independent of SQLite and backups.
final localErrorLogStoreProvider = Provider<LocalErrorLogRepository>(
  (ref) =>
      ref.watch(localErrorLogCaptureProvider)?.store ??
      LocalErrorLogStore.defaultStore(),
);

/// Records caught startup failures when an entrypoint capture is active.
final localErrorLogStartupRecorderProvider =
    Provider<LocalErrorLogStartupRecorder>((ref) {
      final capture = ref.watch(localErrorLogCaptureProvider);
      if (capture == null) {
        return (_, _) async => false;
      }
      return capture.recordStartupError;
    });

/// Manually exports allowlist-sanitized local error logs via the system picker.
final localErrorLogExportProvider = Provider<LocalErrorLogExporter>((ref) {
  final store = ref.watch(localErrorLogStoreProvider);
  final files = ref.watch(fileExportProvider);
  final capture = ref.watch(localErrorLogCaptureProvider);
  return ({required bool Function() active}) async {
    final records = await store.readAll();
    if (records.isEmpty || !active()) return null;
    final version =
        capture != null &&
            capture.appVersion != ErrorLogSanitizer.unknownVersion
        ? capture.appVersion
        : ref.read(appVersionProvider);
    return files.save(
      (directory) => writeLocalErrorLogExport(
        directory,
        records,
        appVersion: version,
        policy: store.policy,
      ),
      active: active,
    );
  };
});
