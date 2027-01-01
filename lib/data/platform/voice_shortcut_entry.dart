import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../domain/voice_shortcuts/voice_shortcut.dart';

/// Pulls validated one-shot voice capture requests from the iOS or Android host.
///
/// The host push (`voiceCaptureAvailable`) is only a wakeup signal; cold starts
/// drain the inbox when the Flutter workspace mounts, and older hosts without
/// the channel degrade silently without crashing or changing routes.
class VoiceShortcutEntry implements VoiceShortcutEntryBridge {
  VoiceShortcutEntry({bool? supported, MethodChannel? channel})
    : channel = channel ?? (Platform.isIOS ? iosChannel : androidChannel),
      _supported = supported ?? (Platform.isIOS || Platform.isAndroid) {
    if (_supported) {
      this.channel.setMethodCallHandler(_handleIncoming);
    }
  }

  static const iosChannel = MethodChannel('towork/ios-voice-shortcut-entry');
  static const androidChannel = MethodChannel(
    'towork/android-voice-shortcut-entry',
  );

  final MethodChannel channel;
  final bool _supported;
  final _signals = StreamController<void>.broadcast();
  StreamSubscription<void>? _drainSubscription;
  bool _disposed = false;

  @override
  bool get supported => _supported;

  @override
  Stream<void> get signals => _signals.stream;

  Future<Object?> _handleIncoming(MethodCall call) async {
    if (!_disposed &&
        call.method == 'voiceCaptureAvailable' &&
        !_signals.isClosed) {
      _signals.add(null);
    }
    return null;
  }

  /// Starts draining cold-start and warm-wakeup requests into [onRequest].
  Future<void> start(void Function(VoiceShortcutRequest) onRequest) async {
    if (!_supported || _disposed || _drainSubscription != null) return;
    _drainSubscription = signals.listen((_) {
      unawaited(_drain(onRequest));
    });
    await _drain(onRequest);
  }

  Future<void> _drain(void Function(VoiceShortcutRequest) onRequest) async {
    if (!_supported || _disposed) return;
    final request = await takePending();
    if (!_disposed && request != null) {
      onRequest(request);
    }
  }

  @override
  Future<VoiceShortcutRequest?> takePending() async {
    if (!_supported || _disposed) return null;
    try {
      final raw = await channel.invokeMethod<Object?>('takeVoiceCapture');
      return VoiceShortcutRequest.tryParseMap(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> acknowledge(String requestId) async {
    if (!_supported || _disposed) return;
    final trimmed = requestId.trim();
    if (!VoiceShortcutRequest.isValidRequestId(trimmed)) return;
    try {
      await channel.invokeMethod<Object?>('acknowledgeVoiceCapture', {
        'requestId': trimmed,
      });
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(_drainSubscription?.cancel());
    _drainSubscription = null;
    if (_supported) {
      channel.setMethodCallHandler(null);
    }
    unawaited(_signals.close());
  }
}
