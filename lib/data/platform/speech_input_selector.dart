import 'dart:async';

import '../../domain/speech/speech_input.dart';
import 'native_speech_input.dart';

/// Android 和 iOS 使用本地模型，macOS 优先系统识别、离线回退。
/// 每个 capture 在 start 时路由；事件按 captureId 的归属放行。
class SpeechInputSelector implements SpeechInput {
  SpeechInputSelector(this.native, this.offline, {this.preferOffline = false}) {
    _subscription
      ..add(
        native.events.listen(
          (event) => _forward(event, native),
          onError: (Object _) {},
        ),
      )
      ..add(
        offline.events.listen(
          (event) => _forward(event, offline),
          onError: (Object _) {},
        ),
      );
  }

  final SpeechInput native;
  final SpeechInput offline;
  final bool preferOffline;
  final _mode = <String, _CaptureRoute>{};
  bool _disposed = false;
  final _events = StreamController<SpeechEvent>.broadcast(sync: true);
  final _subscription = <StreamSubscription<SpeechEvent>>[];

  void _forward(SpeechEvent event, SpeechInput source) {
    if (!identical(_mode[event.captureId]?.input, source)) return;
    _events.add(event);
    // `ended` may precede the final transcript. Retain ownership until cancel
    // so late finals and cleanup still reach the same backend.
  }

  @override
  Stream<SpeechEvent> get events => _events.stream;

  /// 原生桥缺失/抛错同样视为不可用（回退到离线模型）。
  Future<SpeechCapabilities?> _nativeCaps(
    String locale,
    bool request, {
    bool Function()? isCurrent,
  }) async {
    try {
      return request
          ? await native.prepare(locale, isCurrent: isCurrent)
          : await native.inspect(locale);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<SpeechCapabilities> inspect(String locale) async {
    if (preferOffline) return offline.inspect(locale);
    final caps = await _nativeCaps(locale, false);
    if (caps != null && caps.available) return caps;
    return offline.inspect(locale);
  }

  @override
  Future<SpeechCapabilities> prepare(
    String locale, {
    bool Function()? isCurrent,
  }) async {
    bool live() => !_disposed && (isCurrent?.call() ?? true);
    if (!live()) throw const SpeechFailure(SpeechFailureCode.interrupted);
    if (!preferOffline) {
      final caps = await _nativeCaps(locale, true, isCurrent: live);
      if (!live()) throw const SpeechFailure(SpeechFailureCode.interrupted);
      if (caps != null && caps.available) return caps;
    }
    return offline.prepare(locale, isCurrent: live);
  }

  @override
  Future<void> start(
    String captureId, {
    required String locale,
    required bool onDevice,
  }) async {
    if (_disposed) throw const SpeechFailure(SpeechFailureCode.unavailable);
    if (_mode.containsKey(captureId)) {
      throw const SpeechFailure(SpeechFailureCode.busy);
    }
    // Claim the ID *before* inspection so a release during this await can
    // remove it without ever starting either recognizer.
    final route = _mode[captureId] = _CaptureRoute();
    final caps = preferOffline ? null : await _nativeCaps(locale, false);
    if (!identical(_mode[captureId], route)) return;
    final input =
        caps != null && caps.available && (!onDevice || caps.onDeviceSupported)
        ? native
        : offline;
    // start() is allowed to emit synchronously, before its Future completes.
    route.input = input;
    try {
      await input.start(captureId, locale: locale, onDevice: onDevice);
    } catch (_) {
      if (identical(_mode[captureId], route)) {
        _mode.remove(captureId);
        Future<void>.sync(() => input.cancel(captureId)).ignore();
      }
      rethrow;
    }
  }

  @override
  Future<void> stop(String captureId) =>
      _mode[captureId]?.input?.stop(captureId) ?? Future.value();

  @override
  Future<void> cancel(String captureId) {
    final input = _mode.remove(captureId)?.input;
    return input?.cancel(captureId) ?? Future.value();
  }

  @override
  Future<void> openSettings() => native.openSettings();

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await Future.wait([
        for (final id in _mode.keys.toList())
          Future<void>.sync(() => cancel(id)),
        for (final subscription in _subscription) subscription.cancel(),
      ]);
    } finally {
      _subscription.clear();
      if (native is NativeSpeechInput) {
        await (native as NativeSpeechInput).dispose();
      }
      await _events.close();
    }
  }
}

class _CaptureRoute {
  SpeechInput? input;
}
