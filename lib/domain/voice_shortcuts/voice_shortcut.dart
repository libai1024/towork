import 'dart:collection';

import '../capture/capture_models.dart';

/// System-level entrypoints that launch one-shot offline voice quick capture.
///
/// Ordinary Today widget launches and conversational Quick Ask launches never
/// map to [VoiceShortcutSource].
enum VoiceShortcutSource {
  iosAppIntent('ios_app_intent'),
  iosControlCenter('ios_control_center'),
  androidWidget('android_widget'),
  androidQuickTile('android_quick_tile'),
  androidQuickAskVoice('android_quick_ask_voice');

  const VoiceShortcutSource(this.wire);
  final String wire;

  CaptureSource get captureSource => switch (this) {
    VoiceShortcutSource.iosAppIntent ||
    VoiceShortcutSource.iosControlCenter ||
    VoiceShortcutSource.androidWidget => CaptureSource.systemShortcut,
    VoiceShortcutSource.androidQuickTile => CaptureSource.quickTile,
    VoiceShortcutSource.androidQuickAskVoice => CaptureSource.quickAskVoice,
  };

  static VoiceShortcutSource? tryParse(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    for (final candidate in VoiceShortcutSource.values) {
      if (candidate.wire == trimmed) return candidate;
    }
    return null;
  }
}

enum VoiceShortcutPermission {
  notDetermined('not_determined'),
  authorized('authorized'),
  denied('denied'),
  unavailable('unavailable');

  const VoiceShortcutPermission(this.wire);
  final String wire;

  bool get canRecord => this == VoiceShortcutPermission.authorized;
}

enum VoiceShortcutConsumeStatus {
  /// Fresh request accepted while the host is foregrounded and interactive.
  accepted,

  /// Fresh request accepted while locked/inactive; held until interactive.
  queuedUntilInteractive,

  /// Request ID was already consumed, retired, or marked consumed by the host.
  duplicate,

  /// User explicitly cancelled pending or active capture.
  cancelled,

  /// Microphone or recognizer permission was denied; never auto-resumes.
  permissionDenied,

  /// Host lacks the voice shortcut capability or speech recognizer.
  unsupportedHost,

  /// Request ID or source failed contract validation.
  invalid,
}

/// Validated, immutable one-shot voice quick-capture launch request.
class VoiceShortcutRequest {
  const VoiceShortcutRequest({
    required this.requestId,
    required this.source,
    this.issuedAtEpochMs,
    this.alreadyConsumedByHost = false,
  });

  static const int maxRequestIdLength = 128;
  static final RegExp _safeRequestId = RegExp(r'^[A-Za-z0-9._:-]{1,128}$');

  final String requestId;
  final VoiceShortcutSource source;
  final int? issuedAtEpochMs;
  final bool alreadyConsumedByHost;

  CaptureSource get captureSource => source.captureSource;

  static bool isValidRequestId(String? value) {
    if (value == null) return false;
    final trimmed = value.trim();
    return trimmed.isNotEmpty &&
        trimmed.length <= maxRequestIdLength &&
        _safeRequestId.hasMatch(trimmed);
  }

  static VoiceShortcutRequest? tryCreate({
    required String? requestId,
    required VoiceShortcutSource? source,
    int? issuedAtEpochMs,
    bool alreadyConsumedByHost = false,
  }) {
    if (source == null || requestId == null) return null;
    final trimmed = requestId.trim();
    if (!isValidRequestId(trimmed)) return null;
    if (issuedAtEpochMs != null && issuedAtEpochMs < 0) return null;
    return VoiceShortcutRequest(
      requestId: trimmed,
      source: source,
      issuedAtEpochMs: issuedAtEpochMs,
      alreadyConsumedByHost: alreadyConsumedByHost,
    );
  }

  static VoiceShortcutRequest? tryParseMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['requestId'];
    final source = VoiceShortcutSource.tryParse(raw['source']);
    final issuedRaw = raw['issuedAtMs'];
    final int? issuedAt = switch (issuedRaw) {
      final int value when value >= 0 => value,
      _ => null,
    };
    if (issuedRaw != null && issuedAt == null) return null;
    return tryCreate(
      requestId: id is String ? id : null,
      source: source,
      issuedAtEpochMs: issuedAt,
      alreadyConsumedByHost: raw['consumed'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is VoiceShortcutRequest &&
      other.requestId == requestId &&
      other.source == source &&
      other.issuedAtEpochMs == issuedAtEpochMs &&
      other.alreadyConsumedByHost == alreadyConsumedByHost;

  @override
  int get hashCode =>
      Object.hash(requestId, source, issuedAtEpochMs, alreadyConsumedByHost);
}

/// Deterministic one-shot consumption ledger shared across iOS and Android.
///
/// Guarantees that cold start, warm signals, repeated platform callbacks,
/// Activity/Scene recreation, and returning from OS settings after permission
/// denial can start microphone capture at most once per [VoiceShortcutRequest.requestId].
class VoiceShortcutConsumeLedger {
  VoiceShortcutConsumeLedger({
    bool initiallyInteractive = true,
    this.maxHistory = 256,
  }) : assert(maxHistory > 0, 'maxHistory must be positive'),
       _interactive = initiallyInteractive;

  final int maxHistory;
  final LinkedHashSet<String> _seenIds = LinkedHashSet<String>();
  VoiceShortcutRequest? _pending;
  bool _interactive;
  String? _lastClaimedId;
  VoiceShortcutConsumeStatus? _lastTerminalStatus;

  VoiceShortcutRequest? get pending => _pending;
  bool get interactive => _interactive;
  String? get lastClaimedId => _lastClaimedId;
  VoiceShortcutConsumeStatus? get lastTerminalStatus => _lastTerminalStatus;
  bool get canClaimNow => _interactive && _pending != null;

  bool hasSeen(String requestId) => _seenIds.contains(requestId.trim());

  VoiceShortcutConsumeStatus offer(VoiceShortcutRequest? request) {
    if (request == null ||
        !VoiceShortcutRequest.isValidRequestId(request.requestId)) {
      return VoiceShortcutConsumeStatus.invalid;
    }
    if (request.alreadyConsumedByHost || _seenIds.contains(request.requestId)) {
      return VoiceShortcutConsumeStatus.duplicate;
    }
    _remember(request.requestId);
    _pending = request;
    _lastTerminalStatus = null;
    return _interactive
        ? VoiceShortcutConsumeStatus.accepted
        : VoiceShortcutConsumeStatus.queuedUntilInteractive;
  }

  void setInteractive(bool value) {
    _interactive = value;
  }

  VoiceShortcutRequest? claimIfInteractive() {
    final current = _pending;
    if (!_interactive || current == null) return null;
    _pending = null;
    _lastClaimedId = current.requestId;
    return current;
  }

  /// Clears any pending request immediately on cancel, permission denial, or
  /// unsupported fallback so later foreground transitions never auto-record.
  VoiceShortcutConsumeStatus retire(
    VoiceShortcutConsumeStatus reason, {
    String? requestId,
  }) {
    final trimmed = requestId?.trim();
    if (trimmed != null && VoiceShortcutRequest.isValidRequestId(trimmed)) {
      _remember(trimmed);
    }
    if (_pending != null &&
        (trimmed == null || _pending!.requestId == trimmed)) {
      _pending = null;
    }
    _lastTerminalStatus = reason;
    return reason;
  }

  void _remember(String id) {
    _seenIds.remove(id);
    _seenIds.add(id);
    while (_seenIds.length > maxHistory) {
      _seenIds.remove(_seenIds.first);
    }
  }
}

/// Platform channel contract for pulling one-shot system voice shortcut requests.
abstract interface class VoiceShortcutEntryBridge {
  bool get supported;
  Stream<void> get signals;
  Future<VoiceShortcutRequest?> takePending();
  Future<void> acknowledge(String requestId);
  void dispose();
}
