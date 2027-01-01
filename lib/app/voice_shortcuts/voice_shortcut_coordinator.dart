import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/platform/voice_shortcut_entry.dart';
import '../../domain/assist/quick_assist.dart';
import '../../domain/capture/capture_models.dart';
import '../../domain/speech/speech_input.dart';
import '../../domain/voice_shortcuts/voice_shortcut.dart';
import '../assist_provider.dart';
import '../capture/quick_capture_entry.dart';
import '../speech_provider.dart';

class VoiceShortcutHostAvailability {
  const VoiceShortcutHostAvailability({
    required this.bridgeSupported,
    required this.recognizerAvailable,
    required this.permission,
  });

  final bool bridgeSupported;
  final bool recognizerAvailable;
  final VoiceShortcutPermission permission;

  bool get canAttemptVoice =>
      recognizerAvailable &&
      (permission == VoiceShortcutPermission.authorized ||
          permission == VoiceShortcutPermission.notDetermined);
}

class VoiceShortcutState {
  const VoiceShortcutState({
    this.pending,
    this.interactive = true,
    this.bridgeSupported = false,
    this.lastStatus,
    this.lastClaimedId,
  });

  final VoiceShortcutRequest? pending;
  final bool interactive;
  final bool bridgeSupported;
  final VoiceShortcutConsumeStatus? lastStatus;
  final String? lastClaimedId;

  bool get canClaimNow => interactive && pending != null;
}

bool isInteractiveVoiceLifecycle(AppLifecycleState? state) =>
    state == null || state == AppLifecycleState.resumed;

final voiceShortcutEntryBridgeProvider = Provider<VoiceShortcutEntryBridge>((
  ref,
) {
  final bridge = VoiceShortcutEntry();
  ref.onDispose(bridge.dispose);
  return bridge;
});

class VoiceShortcutCoordinator extends StateNotifier<VoiceShortcutState> {
  VoiceShortcutCoordinator({
    required this.bridge,
    required this.captureEntries,
    required this.speechInput,
    this.launchReceipt,
    bool initiallyInteractive = true,
  }) : _ledger = VoiceShortcutConsumeLedger(
         initiallyInteractive: initiallyInteractive,
       ),
       super(
         VoiceShortcutState(
           interactive: initiallyInteractive,
           bridgeSupported: bridge.supported,
         ),
       );

  final VoiceShortcutEntryBridge bridge;
  final QuickCaptureEntryController captureEntries;
  final SpeechInput speechInput;
  final AssistLaunchReceipt? launchReceipt;
  final VoiceShortcutConsumeLedger _ledger;

  StreamSubscription<void>? _signalSub;
  bool _attached = false;

  bool hasSeen(String requestId) => _ledger.hasSeen(requestId);

  Future<void> attach() async {
    if (_attached || !mounted) return;
    _attached = true;
    captureEntries.setInteractive(_ledger.interactive);
    if (!bridge.supported) return;
    _signalSub = bridge.signals.listen((_) {
      unawaited(drainHostInbox());
    });
    await drainHostInbox();
  }

  Future<VoiceShortcutConsumeStatus?> drainHostInbox() async {
    if (!mounted || !bridge.supported) return null;
    final next = await bridge.takePending();
    if (!mounted || next == null) return null;
    return offerRequest(next);
  }

  /// Accepts a validated [VoiceShortcutRequest] from iOS App Intents / Control
  /// Center or Android widget bridges and forwards fresh requests into V1's
  /// [QuickCaptureEntryController].
  VoiceShortcutConsumeStatus offerRequest(VoiceShortcutRequest? request) {
    final status = _ledger.offer(request);
    if (status == VoiceShortcutConsumeStatus.accepted ||
        status == VoiceShortcutConsumeStatus.queuedUntilInteractive) {
      final valid = request!;
      captureEntries.setInteractive(_ledger.interactive);
      captureEntries.submitIntent(
        QuickCaptureIntent(
          requestId: valid.requestId,
          source: valid.captureSource,
          autoStartVoice: true,
        ),
      );
    }
    _publish(status);
    return status;
  }

  /// Adapts an Android [AssistLaunch] from `VoiceCaptureWidgetProvider` into
  /// the shared one-shot consumption ledger.
  VoiceShortcutConsumeStatus handleAssistLaunch(AssistLaunch launch) {
    if (!launch.quickCapture || launch.text.trim().isNotEmpty) {
      return VoiceShortcutConsumeStatus.invalid;
    }
    final source = switch (launch.source) {
      AssistSource.tile => VoiceShortcutSource.androidQuickTile,
      AssistSource.captureWidget => VoiceShortcutSource.androidWidget,
      AssistSource.shortcut => VoiceShortcutSource.androidQuickAskVoice,
      _ => null,
    };
    final request = VoiceShortcutRequest.tryCreate(
      requestId: launch.requestId,
      source: source,
      alreadyConsumedByHost: launch.alreadyConsumed || !launch.voice,
    );
    return offerRequest(request);
  }

  void setInteractive(bool interactive) {
    if (!mounted) return;
    _ledger.setInteractive(interactive);
    captureEntries.setInteractive(interactive);
    _publish(state.lastStatus);
  }

  /// Atomically claims the pending request when interactive and notifies the
  /// native host so subsequent Activity/Scene rebuilds cannot re-consume it.
  VoiceShortcutRequest? claimIfInteractive() {
    if (!mounted) return null;
    final claimed = _ledger.claimIfInteractive();
    final entryClaimed = captureEntries.claimPending();
    final id = claimed?.requestId ?? entryClaimed?.requestId;
    if (id != null) {
      unawaited(_acknowledgeHost(id));
    }
    if (claimed == null && entryClaimed != null) {
      _publish(VoiceShortcutConsumeStatus.accepted);
      return VoiceShortcutRequest(
        requestId: entryClaimed.requestId,
        source: _sourceFromCapture(entryClaimed.source),
      );
    }
    _publish(state.lastStatus);
    return claimed;
  }

  /// Synchronizes ledger state when another V1 surface (such as
  /// `QuickAssistPanel` or `QuickCapturePage`) claims directly from
  /// [QuickCaptureEntryController].
  void observeExternalClaim(String? consumedId) {
    if (!mounted || consumedId == null || consumedId.isEmpty) return;
    if (_ledger.pending?.requestId == consumedId) {
      _ledger.claimIfInteractive();
      _publish(VoiceShortcutConsumeStatus.accepted);
    }
    unawaited(_acknowledgeHost(consumedId));
  }

  VoiceShortcutConsumeStatus markCancelled([String? requestId]) {
    captureEntries.cancelPending(requestId);
    final status = _ledger.retire(
      VoiceShortcutConsumeStatus.cancelled,
      requestId: requestId,
    );
    if (requestId != null && requestId.trim().isNotEmpty) {
      unawaited(_acknowledgeHost(requestId.trim()));
    }
    _publish(status);
    return status;
  }

  VoiceShortcutConsumeStatus markPermissionDenied([String? requestId]) {
    captureEntries.cancelPending(requestId);
    final status = _ledger.retire(
      VoiceShortcutConsumeStatus.permissionDenied,
      requestId: requestId,
    );
    if (requestId != null && requestId.trim().isNotEmpty) {
      unawaited(_acknowledgeHost(requestId.trim()));
    }
    _publish(status);
    return status;
  }

  VoiceShortcutConsumeStatus markUnsupportedHost([String? requestId]) {
    captureEntries.cancelPending(requestId);
    final status = _ledger.retire(
      VoiceShortcutConsumeStatus.unsupportedHost,
      requestId: requestId,
    );
    if (requestId != null && requestId.trim().isNotEmpty) {
      unawaited(_acknowledgeHost(requestId.trim()));
    }
    _publish(status);
    return status;
  }

  Future<VoiceShortcutHostAvailability> inspectAvailability(
    String locale,
  ) async {
    try {
      final caps = await speechInput.inspect(locale);
      final permission = !caps.available
          ? VoiceShortcutPermission.unavailable
          : (caps.authorized
                ? VoiceShortcutPermission.authorized
                : VoiceShortcutPermission.notDetermined);
      return VoiceShortcutHostAvailability(
        bridgeSupported: bridge.supported,
        recognizerAvailable: caps.available,
        permission: permission,
      );
    } on Object {
      return VoiceShortcutHostAvailability(
        bridgeSupported: bridge.supported,
        recognizerAvailable: false,
        permission: VoiceShortcutPermission.unavailable,
      );
    }
  }

  // Both the coordinator and the entry listener can observe the same claim.
  // Reserve the ID before the first await, including reentrant notifications.
  final _acknowledged = <String>{};

  Future<void> _acknowledgeHost(String requestId) async {
    if (!_acknowledged.add(requestId)) return;
    if (_acknowledged.length > _ledger.maxHistory) {
      _acknowledged.remove(_acknowledged.first);
    }
    await bridge.acknowledge(requestId);
    await launchReceipt?.acknowledgeLaunch(requestId);
  }

  VoiceShortcutSource _sourceFromCapture(CaptureSource source) =>
      switch (source) {
        CaptureSource.quickTile => VoiceShortcutSource.androidQuickTile,
        CaptureSource.quickAskVoice => VoiceShortcutSource.androidQuickAskVoice,
        _ => VoiceShortcutSource.iosAppIntent,
      };

  void _publish(VoiceShortcutConsumeStatus? status) {
    if (!mounted) return;
    state = VoiceShortcutState(
      pending: _ledger.pending,
      interactive: _ledger.interactive,
      bridgeSupported: bridge.supported,
      lastStatus: status,
      lastClaimedId: _ledger.lastClaimedId,
    );
  }

  @override
  void dispose() {
    unawaited(_signalSub?.cancel());
    _signalSub = null;
    super.dispose();
  }
}

final voiceShortcutCoordinatorProvider =
    StateNotifierProvider<VoiceShortcutCoordinator, VoiceShortcutState>((ref) {
      final host = ref.watch(assistHostProvider);
      final binding = WidgetsBinding.instance;
      final coordinator = VoiceShortcutCoordinator(
        bridge: ref.watch(voiceShortcutEntryBridgeProvider),
        captureEntries: ref.watch(quickCaptureEntryProvider.notifier),
        speechInput: ref.watch(speechInputProvider),
        launchReceipt: host is AssistLaunchReceipt
            ? host as AssistLaunchReceipt
            : null,
        initiallyInteractive: isInteractiveVoiceLifecycle(
          binding.lifecycleState,
        ),
      );
      ref.listen<QuickCaptureEntryState>(quickCaptureEntryProvider, (
        prev,
        next,
      ) {
        if (next.lastConsumedId != null &&
            next.lastConsumedId != prev?.lastConsumedId) {
          coordinator.observeExternalClaim(next.lastConsumedId);
        }
      });
      return coordinator;
    });

/// Lifecycle observer + cold-start inbox drain mounted by both `ToWorkApp`
/// and `QuickAssistApp`.
final voiceShortcutBootstrapProvider = Provider<void>((ref) {
  final coordinator = ref.watch(voiceShortcutCoordinatorProvider.notifier);
  final binding = WidgetsBinding.instance;
  final observer = _VoiceShortcutLifecycleObserver(coordinator, binding);
  // Publish initial lifecycle state only after Riverpod has built this provider.
  scheduleMicrotask(observer.start);
  ref.onDispose(observer.dispose);
});

class _VoiceShortcutLifecycleObserver with WidgetsBindingObserver {
  _VoiceShortcutLifecycleObserver(this.coordinator, this.binding) {
    binding.addObserver(this);
  }

  bool _disposed = false;

  void start() {
    if (_disposed) return;
    coordinator.setInteractive(
      isInteractiveVoiceLifecycle(binding.lifecycleState),
    );
    unawaited(coordinator.attach());
  }

  final VoiceShortcutCoordinator coordinator;
  final WidgetsBinding binding;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    coordinator.setInteractive(isInteractiveVoiceLifecycle(state));
  }

  void dispose() {
    _disposed = true;
    binding.removeObserver(this);
  }
}
