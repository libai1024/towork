import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/capture/quick_capture_entry.dart';
import 'package:towork/app/voice_shortcuts/voice_shortcut_coordinator.dart';
import 'package:towork/domain/assist/quick_assist.dart';
import 'package:towork/domain/capture/capture_models.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/domain/voice_shortcuts/voice_shortcut.dart';

import '../support/free/fake_speech.dart';

class _FakeVoiceBridge implements VoiceShortcutEntryBridge {
  _FakeVoiceBridge({this.supported = true});

  @override
  final bool supported;

  final bus = StreamController<void>.broadcast(sync: true);
  VoiceShortcutRequest? pending;
  final acknowledged = <String>[];

  @override
  Stream<void> get signals => bus.stream;

  @override
  Future<VoiceShortcutRequest?> takePending() async {
    final next = pending;
    pending = null;
    return next;
  }

  @override
  Future<void> acknowledge(String requestId) async {
    acknowledged.add(requestId);
  }

  @override
  void dispose() {
    unawaited(bus.close());
  }
}

class _FakeAssistReceipt implements AssistLaunchReceipt {
  final acknowledged = <String>[];

  @override
  Future<void> acknowledgeLaunch(String requestId) async {
    acknowledged.add(requestId);
  }
}

void main() {
  late _FakeVoiceBridge bridge;
  late _FakeAssistReceipt receipt;
  late QuickCaptureEntryController entries;
  late FakeSpeechInput speech;
  late VoiceShortcutCoordinator coordinator;

  setUp(() {
    bridge = _FakeVoiceBridge();
    receipt = _FakeAssistReceipt();
    entries = QuickCaptureEntryController();
    speech = FakeSpeechInput();
    coordinator = VoiceShortcutCoordinator(
      bridge: bridge,
      captureEntries: entries,
      speechInput: speech,
      launchReceipt: receipt,
    );
  });

  tearDown(() async {
    coordinator.dispose();
    entries.dispose();
    bridge.dispose();
    await speech.bus.close();
  });

  test('old host leaves the system request unclaimed', () async {
    final old = _FakeVoiceBridge(supported: false)
      ..pending = const VoiceShortcutRequest(
        requestId: 'unavailable',
        source: VoiceShortcutSource.iosAppIntent,
      );
    addTearDown(old.dispose);
    final other = VoiceShortcutCoordinator(
      bridge: old,
      captureEntries: entries,
      speechInput: speech,
    );
    addTearDown(other.dispose);
    await other.attach();
    expect(await other.drainHostInbox(), isNull);
    expect(other.claimIfInteractive(), isNull);
    expect(old.pending, isNotNull);
    expect(entries.state.pending, isNull);
    expect(speech.starts, isEmpty);
  });

  test(
    'cold start, warm signal, and duplicate callbacks consume once',
    () async {
      const first = VoiceShortcutRequest(
        requestId: 'ios_vc_1',
        source: VoiceShortcutSource.iosAppIntent,
        issuedAtEpochMs: 100,
      );
      bridge.pending = first;
      await coordinator.attach();

      expect(coordinator.state.lastStatus, VoiceShortcutConsumeStatus.accepted);
      expect(coordinator.state.canClaimNow, isTrue);
      expect(entries.state.canDispatchNow, isTrue);

      // Duplicate callback before claiming is rejected.
      expect(
        coordinator.offerRequest(first),
        VoiceShortcutConsumeStatus.duplicate,
      );

      final claimed = coordinator.claimIfInteractive();
      expect(claimed, first);
      expect(coordinator.state.pending, isNull);
      expect(entries.state.pending, isNull);
      await pumpEventQueue();
      expect(bridge.acknowledged, ['ios_vc_1']);
      expect(receipt.acknowledged, ['ios_vc_1']);

      // Duplicate callback after claiming is also rejected.
      bridge.pending = first;
      bridge.bus.add(null);
      await pumpEventQueue();
      expect(
        coordinator.state.lastStatus,
        VoiceShortcutConsumeStatus.duplicate,
      );
      expect(coordinator.claimIfInteractive(), isNull);

      // A fresh request ID succeeds on warm wakeup.
      const second = VoiceShortcutRequest(
        requestId: 'ios_cc_2',
        source: VoiceShortcutSource.iosControlCenter,
        issuedAtEpochMs: 200,
      );
      bridge.pending = second;
      bridge.bus.add(null);
      await pumpEventQueue();
      expect(coordinator.state.lastStatus, VoiceShortcutConsumeStatus.accepted);
      expect(coordinator.claimIfInteractive(), second);
    },
  );

  test(
    'locked or inactive host queues request without claiming until resumed',
    () async {
      coordinator.setInteractive(false);
      const lockedReq = VoiceShortcutRequest(
        requestId: 'ios_locked_1',
        source: VoiceShortcutSource.iosControlCenter,
      );
      expect(
        coordinator.offerRequest(lockedReq),
        VoiceShortcutConsumeStatus.queuedUntilInteractive,
      );
      expect(coordinator.claimIfInteractive(), isNull);
      expect(entries.claimPending(), isNull);
      expect(bridge.acknowledged, isEmpty);

      // Device unlocks and enters resumed interactive foreground.
      coordinator.setInteractive(true);
      expect(coordinator.state.canClaimNow, isTrue);
      final claimed = coordinator.claimIfInteractive();
      expect(claimed, lockedReq);
      await pumpEventQueue();
      expect(bridge.acknowledged, ['ios_locked_1']);
    },
  );

  test(
    'tile routes only explicit quick capture and never prefilled text',
    () async {
      for (final launch in const [
        AssistLaunch(source: AssistSource.tile, voice: true),
        AssistLaunch(source: AssistSource.shortcut, voice: true),
        AssistLaunch(
          source: AssistSource.share,
          voice: true,
          quickCapture: true,
          requestId: 'share_1',
          text: '明天交报告',
        ),
        AssistLaunch(
          source: AssistSource.selection,
          quickCapture: true,
          requestId: 'selection_1',
          text: '明天交报告',
        ),
      ]) {
        expect(
          coordinator.handleAssistLaunch(launch),
          VoiceShortcutConsumeStatus.invalid,
        );
        expect(entries.claimPending(), isNull);
      }
      const tile = AssistLaunch(
        source: AssistSource.tile,
        quickCapture: true,
        voice: true,
        requestId: 'tile_1',
      );
      expect(
        coordinator.handleAssistLaunch(tile),
        VoiceShortcutConsumeStatus.accepted,
      );
      expect(entries.state.pending?.source, CaptureSource.quickTile);
      expect(
        coordinator.claimIfInteractive()?.source,
        VoiceShortcutSource.androidQuickTile,
      );
      expect(
        coordinator.handleAssistLaunch(tile),
        VoiceShortcutConsumeStatus.duplicate,
      );
      expect(entries.claimPending(), isNull);
      await pumpEventQueue();
      expect(receipt.acknowledged, ['tile_1']);
    },
  );

  test(
    'Android widget launch deduplicates host rebuild and rapid retries',
    () async {
      const freshLaunch = AssistLaunch(
        source: AssistSource.captureWidget,
        voice: true,
        quickCapture: true,
        requestId: 'and_vc_9',
      );
      expect(
        coordinator.handleAssistLaunch(freshLaunch),
        VoiceShortcutConsumeStatus.accepted,
      );
      expect(entries.state.pending?.source, CaptureSource.systemShortcut);

      // Simulate QuickAssistPanel claiming directly from QuickCaptureEntryController.
      final claimedIntent = entries.claimPending();
      expect(claimedIntent?.requestId, 'and_vc_9');
      coordinator.observeExternalClaim(claimedIntent?.requestId);
      await pumpEventQueue();
      expect(receipt.acknowledged, ['and_vc_9']);

      // Simulate Activity recreation re-delivering the consumed requestId.
      const rebuiltLaunch = AssistLaunch(
        source: AssistSource.captureWidget,
        voice: false,
        quickCapture: true,
        requestId: 'and_vc_9',
        alreadyConsumed: true,
      );
      expect(
        coordinator.handleAssistLaunch(rebuiltLaunch),
        VoiceShortcutConsumeStatus.duplicate,
      );
      expect(entries.state.pending, isNull);
    },
  );

  test(
    'permission denial and cancellation clear pending and never auto-resume',
    () async {
      coordinator.setInteractive(false);
      const req = VoiceShortcutRequest(
        requestId: 'ios_denied_1',
        source: VoiceShortcutSource.iosAppIntent,
      );
      coordinator.offerRequest(req);
      coordinator.markPermissionDenied('ios_denied_1');
      expect(
        coordinator.state.lastStatus,
        VoiceShortcutConsumeStatus.permissionDenied,
      );
      expect(coordinator.state.pending, isNull);
      expect(entries.state.pending, isNull);

      // User returns from system settings -> resumed -> nothing is pending.
      coordinator.setInteractive(true);
      expect(coordinator.claimIfInteractive(), isNull);
      expect(entries.claimPending(), isNull);

      // Active cancellation behaves identically.
      const req2 = VoiceShortcutRequest(
        requestId: 'ios_cancel_2',
        source: VoiceShortcutSource.iosAppIntent,
      );
      coordinator.offerRequest(req2);
      coordinator.markCancelled('ios_cancel_2');
      expect(coordinator.claimIfInteractive(), isNull);
      expect(
        coordinator.offerRequest(req2),
        VoiceShortcutConsumeStatus.duplicate,
      );
    },
  );

  test(
    'availability inspection reports permission and degraded recognizer',
    () async {
      var avail = await coordinator.inspectAvailability('zh-CN');
      expect(avail.bridgeSupported, isTrue);
      expect(avail.recognizerAvailable, isTrue);
      expect(avail.permission, VoiceShortcutPermission.authorized);
      expect(avail.canAttemptVoice, isTrue);

      speech.capabilities = SpeechCapabilities(
        available: true,
        authorized: false,
        locales: const ['zh-CN'],
        onDeviceSupported: true,
      );
      avail = await coordinator.inspectAvailability('zh-CN');
      expect(avail.permission, VoiceShortcutPermission.notDetermined);
      expect(avail.canAttemptVoice, isTrue);

      speech.capabilities = SpeechCapabilities(
        available: false,
        authorized: false,
        locales: const [],
        onDeviceSupported: false,
      );
      avail = await coordinator.inspectAvailability('zh-CN');
      expect(avail.recognizerAvailable, isFalse);
      expect(avail.permission, VoiceShortcutPermission.unavailable);
      expect(avail.canAttemptVoice, isFalse);
    },
  );
}
