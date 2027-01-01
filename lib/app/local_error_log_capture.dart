import 'dart:async';
import 'dart:ui' show ErrorCallback, PlatformDispatcher;

import 'package:flutter/foundation.dart';

import '../data/diagnostics/local_error_log_store.dart';
import '../domain/diagnostics/error_log_sanitizer.dart';
import '../domain/diagnostics/local_error_log.dart';

/// Indirection for global Flutter error hooks to keep unit tests isolated.
class ErrorLogHookBindings {
  const ErrorLogHookBindings({
    required this.getFlutterOnError,
    required this.setFlutterOnError,
    required this.getPlatformOnError,
    required this.setPlatformOnError,
  });

  static final ErrorLogHookBindings flutter = ErrorLogHookBindings(
    getFlutterOnError: () => FlutterError.onError,
    setFlutterOnError: (handler) => FlutterError.onError = handler,
    getPlatformOnError: () => PlatformDispatcher.instance.onError,
    setPlatformOnError: (handler) =>
        PlatformDispatcher.instance.onError = handler,
  );

  final FlutterExceptionHandler? Function() getFlutterOnError;
  final void Function(FlutterExceptionHandler? handler) setFlutterOnError;
  final ErrorCallback? Function() getPlatformOnError;
  final void Function(ErrorCallback? handler) setPlatformOnError;
}

/// Captures framework, unhandled async, and startup errors for one entrypoint.
///
/// Preserves existing framework presentation and upstream delegates, prevents
/// double installation and recursive logging, and degrades once if the logger
/// itself fails.
class LocalErrorLogCapture {
  LocalErrorLogCapture({
    required this.entrypoint,
    required this.store,
    String? appVersion,
    DateTime Function()? clock,
    ErrorLogHookBindings? bindings,
  }) : _appVersion = ErrorLogSanitizer.sanitizeAppVersion(appVersion),
       _clock = clock ?? DateTime.now,
       _bindings = bindings ?? ErrorLogHookBindings.flutter;

  static LocalErrorLogCapture? _active;

  static LocalErrorLogCapture? get active => _active;

  final ErrorLogEntrypoint entrypoint;
  final LocalErrorLogRepository store;
  final DateTime Function() _clock;
  final ErrorLogHookBindings _bindings;

  String _appVersion;
  FlutterExceptionHandler? _previousFlutterOnError;
  ErrorCallback? _previousPlatformOnError;
  bool _installed = false;
  bool _inCapture = false;
  bool _hookDegraded = false;
  int _hookDegradationCount = 0;

  bool get isInstalled => _installed;
  bool get isHookDegraded => _hookDegraded;
  int get hookDegradationCount => _hookDegradationCount;
  String get appVersion => _appVersion;

  /// Installs global hooks using the default private on-device log store.
  static LocalErrorLogCapture installDefault({
    required ErrorLogEntrypoint entrypoint,
    String? appVersion,
    LocalErrorLogPolicy policy = LocalErrorLogPolicy.defaults,
  }) {
    final capture = LocalErrorLogCapture(
      entrypoint: entrypoint,
      store: LocalErrorLogStore.defaultStore(policy: policy),
      appVersion: appVersion,
    );
    capture.install();
    return capture;
  }

  /// Installs hooks synchronously, replacing any earlier capture cleanly so
  /// errors are never recorded twice.
  void install() {
    if (_installed) return;
    final existing = _active;
    if (existing != null && !identical(existing, this)) {
      existing.uninstall();
    }
    _previousFlutterOnError = _bindings.getFlutterOnError();
    _previousPlatformOnError = _bindings.getPlatformOnError();
    _bindings.setFlutterOnError(_handleFlutterError);
    _bindings.setPlatformOnError(_handlePlatformError);
    _installed = true;
    _active = this;
  }

  /// Restores the original hooks that were active before [install].
  void uninstall() {
    if (!_installed) return;
    if (_bindings.getFlutterOnError() == _handleFlutterError) {
      _bindings.setFlutterOnError(_previousFlutterOnError);
    }
    if (_bindings.getPlatformOnError() == _handlePlatformError) {
      _bindings.setPlatformOnError(_previousPlatformOnError);
    }
    _previousFlutterOnError = null;
    _previousPlatformOnError = null;
    _installed = false;
    if (identical(_active, this)) {
      _active = null;
    }
  }

  void updateAppVersion(String? rawVersion) {
    final sanitized = ErrorLogSanitizer.sanitizeAppVersion(rawVersion);
    if (sanitized != ErrorLogSanitizer.unknownVersion) {
      _appVersion = sanitized;
    }
  }

  /// Non-blocking warm-up for app version and log directory resolution.
  Future<void> warmUp({Future<String?> Function()? loadVersion}) async {
    final currentStore = store;
    if (currentStore is LocalErrorLogStore) {
      try {
        await currentStore.warmUp();
      } on Object {
        // Warm-up must never fail startup.
      }
    }
    if (loadVersion != null) {
      try {
        updateAppVersion(await loadVersion());
      } on Object {
        // Unknown version fallback remains safe and valid.
      }
    }
  }

  /// Records a caught startup failure once without throwing or recursing.
  Future<bool> recordStartupError(Object error, [StackTrace? stackTrace]) {
    return _recordSafe(ErrorLogSource.startup, error, stackTrace);
  }

  Future<void> flush() async {
    try {
      await store.flush();
    } on Object {
      _degradeHookOnce();
    }
  }

  void _handleFlutterError(FlutterErrorDetails details) {
    unawaited(
      _recordSafe(
        ErrorLogSource.flutterFramework,
        details.exception,
        details.stack,
      ),
    );
    _previousFlutterOnError?.call(details);
  }

  bool _handlePlatformError(Object error, StackTrace stack) {
    unawaited(_recordSafe(ErrorLogSource.platformAsync, error, stack));
    final previous = _previousPlatformOnError;
    return previous != null ? previous(error, stack) : false;
  }

  Future<bool> _recordSafe(
    ErrorLogSource source,
    Object error,
    StackTrace? stackTrace,
  ) {
    if (_inCapture || _hookDegraded) {
      return Future<bool>.value(false);
    }
    _inCapture = true;
    try {
      final record = ErrorLogSanitizer.buildRecord(
        entrypoint: entrypoint,
        source: source,
        error: error,
        stackTrace: stackTrace,
        appVersion: _appVersion,
        recordedAt: _clock(),
        policy: store.policy,
      );
      final pending = store.append(record);
      return pending.then<bool>(
        (written) => written,
        onError: (Object _) {
          _degradeHookOnce();
          return false;
        },
      );
    } on Object {
      _degradeHookOnce();
      return Future<bool>.value(false);
    } finally {
      _inCapture = false;
    }
  }

  void _degradeHookOnce() {
    if (_hookDegraded) return;
    _hookDegraded = true;
    _hookDegradationCount++;
  }
}
