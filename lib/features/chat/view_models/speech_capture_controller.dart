import 'package:towork/l10n/strings.dart';

import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/chat/chat_input_limits.dart';
import '../../../domain/speech/speech_input.dart';
import '../../../domain/workspace/workspace_commands.dart';

enum SpeechPhase {
  idle,
  requesting,
  starting,
  recording,
  finalizing,
  pending,
  submitting,
  sent,
  draft,
  cancelled,
}

class SpeechCaptureState {
  const SpeechCaptureState({
    this.phase = SpeechPhase.idle,
    this.captureId,
    this.text = '',
    this.problem,
    this.capabilities,
    this.permissionDenied = false,
  });
  final SpeechPhase phase;
  final String? captureId;
  final String text;
  final String? problem;
  final SpeechCapabilities? capabilities;
  final bool permissionDenied;
}

/// PCM updates only repaint the level meter, independently of transcription.
class SpeechMeter extends ChangeNotifier {
  List<double> samples = const [];

  void reset() {
    samples = const [];
    notifyListeners();
  }

  void push(double level) {
    samples = [...samples.skip(samples.length == 9 ? 1 : 0), level];
    notifyListeners();
  }
}

/// One UI capture owns one native session. Only genuine finals are eligible for
/// delayed auto-send. No connectivity event can replay a retained draft.
class SpeechCaptureController extends StateNotifier<SpeechCaptureState> {
  SpeechCaptureController({
    required this.input,
    required this.submit,
    required this.cancelSubmission,
    this.autoSendDelay = const Duration(seconds: 2),
    this.finalTimeout = const Duration(seconds: 5),
    this.startTimeout = const Duration(seconds: 8),
    this.prepareTimeout = const Duration(minutes: 1),
    this.maxRecording = const Duration(seconds: 60),
    this.waitForRelease = false,
    String Function()? newId,
  }) : _newId = newId ?? (() => newWorkspaceId('speech')),
       super(const SpeechCaptureState()) {
    _subscription = input.events.listen(
      _event,
      onError: (Object _) => _fail(strings.voiceInputInterrupted),
    );
  }
  final SpeechInput input;
  final Future<bool> Function(String text, String inputId) submit;
  final void Function() cancelSubmission;
  final Duration autoSendDelay, finalTimeout, startTimeout, maxRecording;
  final Duration prepareTimeout;
  final bool waitForRelease;
  final String Function() _newId;
  StreamSubscription<SpeechEvent>? _subscription;
  Timer? _timer, _limit;
  String? _active;
  bool _acceptedFinal = false;
  bool _finishAsDraft = false;
  bool _interrupted = false;
  bool get interrupted => _interrupted;
  final levels = SpeechMeter();
  bool _sendAllowed = false;
  Completer<void>? _ended;
  Future<SpeechCapabilities>? _preparing;

  /// Preparation may finish after the system has taken the gesture. Retain
  /// actionable failures, never reopen the recorder or the permission prompt.
  Future<SpeechFailureCode?> preparationFailureAfterRelease() async {
    final pending = _preparing;
    if (pending == null || state.phase != SpeechPhase.requesting) return null;
    try {
      final reply = await pending.timeout(prepareTimeout);
      if (!reply.available) return SpeechFailureCode.unavailable;
      return reply.authorized ? null : SpeechFailureCode.permissionDenied;
    } on SpeechFailure catch (error) {
      return error.code == SpeechFailureCode.interrupted ? null : error.code;
    } on TimeoutException {
      return null;
    } catch (_) {
      return SpeechFailureCode.unavailable;
    }
  }

  SpeechCaptureState get snapshot => state;
  bool _current(String id) => mounted && _active == id;
  bool get _receiving => {
    SpeechPhase.starting,
    SpeechPhase.recording,
    SpeechPhase.finalizing,
  }.contains(state.phase);
  void _publish(
    SpeechPhase phase, {
    String? text,
    String? problem,
    SpeechCapabilities? capabilities,
    bool permissionDenied = false,
  }) {
    if (!mounted) return;
    state = SpeechCaptureState(
      phase: phase,
      captureId: state.captureId,
      text: text ?? state.text,
      problem: problem,
      permissionDenied: permissionDenied,
      capabilities: capabilities ?? state.capabilities,
    );
  }

  void _clearTimers() {
    _timer?.cancel();
    _limit?.cancel();
  }

  // An OS prompt, recorder open or final decode can outlive this capture.
  // Stop waiting when its ID is retired. Releasing the mic must never wait
  // behind the operation it is meant to interrupt.
  Future<void> _whileActive(String id, Future<void> Function() work) async {
    final ended = _ended;
    if (ended == null || !_current(id)) return;
    try {
      await Future.any<void>([
        ended.future,
        Future<void>.microtask(() async {
          if (_current(id)) await work();
        }),
      ]);
    } catch (error) {
      if (_current(id)) {
        _fail(
          speechErrorMessage(error),
          permissionDenied:
              error is SpeechFailure &&
              error.code == SpeechFailureCode.permissionDenied,
        );
      }
    }
  }

  Future<void> start({String? locale, bool onDevice = false}) async {
    if (!mounted || _active != null) return;
    final recognitionLocale = locale ?? speechLocale;
    final id = _newId();
    _active = id;
    _ended = Completer<void>();
    _preparing = null;
    _sendAllowed = !waitForRelease;
    _acceptedFinal = false;
    _finishAsDraft = false;
    _interrupted = false;
    levels.reset();
    state = SpeechCaptureState(phase: SpeechPhase.requesting, captureId: id);
    await _whileActive(id, () async {
      _timer = Timer(prepareTimeout, () {
        if (_current(id) && state.phase == SpeechPhase.requesting) {
          _fail(strings.voiceInputUnavailable);
        }
      });
      final preparation = _preparing = input.prepare(
        recognitionLocale,
        isCurrent: () => _current(id),
      );
      final capabilities = await preparation;
      if (!_current(id)) return;
      _preparing = null;
      _timer?.cancel();
      _publish(SpeechPhase.requesting, capabilities: capabilities);
      if (!capabilities.available) {
        throw const SpeechFailure(SpeechFailureCode.unavailable);
      }
      if (!capabilities.authorized) {
        throw const SpeechFailure(SpeechFailureCode.permissionDenied);
      }
      if (onDevice && !capabilities.onDeviceSupported) {
        throw const SpeechFailure(SpeechFailureCode.onDeviceUnavailable);
      }
      if (capabilities.locales.isNotEmpty &&
          !capabilities.locales.any(
            (l) =>
                l.replaceAll('_', '-').toLowerCase() ==
                recognitionLocale.toLowerCase(),
          )) {
        throw const SpeechFailure(SpeechFailureCode.localeUnavailable);
      }
      if (!_current(id)) return;
      _publish(SpeechPhase.starting);
      if (!_current(id)) return;
      _timer = Timer(startTimeout, () {
        if (_current(id) && state.phase == SpeechPhase.starting) {
          _fail(strings.couldntStartVoiceInput);
        }
      });
      await input.start(id, locale: recognitionLocale, onDevice: onDevice);
    });
  }

  void _event(SpeechEvent event) {
    if (!_current(event.captureId)) return;
    switch (event.kind) {
      case SpeechEventKind.level:
        if (state.phase == SpeechPhase.recording) {
          levels.push(event.level);
        }
      case SpeechEventKind.listening:
        if (state.phase != SpeechPhase.starting) return;
        _timer?.cancel();
        _limit = Timer(maxRecording, () {
          if (_current(event.captureId)) unawaited(stop(released: false));
        });
        _publish(SpeechPhase.recording);
      case SpeechEventKind.partial:
        if (_receiving && !_acceptedFinal) {
          if (event.text.length > chatInputLimit) {
            _fail(strings.transcriptIsTooLongSplitItInto);
            return;
          }
          if (event.text != state.text) _publish(state.phase, text: event.text);
        }
      case SpeechEventKind.finalResult:
        if (!_receiving || _acceptedFinal) return;
        _acceptedFinal = true;
        _clearTimers();
        if (event.text.trim().isEmpty) {
          _fail(strings.couldntHearThatTryAgain);
          return;
        }
        if (event.text.length > chatInputLimit) {
          _fail(strings.transcriptIsTooLongSplitItInto);
          return;
        }
        if (_finishAsDraft) {
          _active = null;
          _cleanup(event.captureId);
          _publish(SpeechPhase.draft, text: event.text.trim());
          return;
        }
        if (_sendAllowed) {
          _timer = Timer(
            autoSendDelay,
            () => unawaited(_send(event.captureId)),
          );
        }
        _publish(SpeechPhase.pending, text: event.text.trim());
      case SpeechEventKind.interrupted:
        interrupt();
      case SpeechEventKind.ended:
        if (_receiving) _waitForFinal();
      case SpeechEventKind.error:
        if (state.phase != SpeechPhase.submitting) {
          _fail(
            speechErrorMessage(
              SpeechFailure(event.error ?? SpeechFailureCode.interrupted),
            ),
            permissionDenied: event.error == SpeechFailureCode.permissionDenied,
          );
        }
    }
  }

  void _waitForFinal() {
    if (state.phase == SpeechPhase.finalizing) return;
    _clearTimers();
    final id = _active!;
    _timer = Timer(finalTimeout, () {
      if (_current(id)) _fail(strings.recognitionTimedOutTryAgain);
    });
    _publish(SpeechPhase.finalizing);
  }

  /// The OS took the gesture or the audio session. Flush the last words as
  /// a draft. A lost recorder must not block editing for the full ASR timeout.
  void interrupt() {
    final id = _active;
    if (id == null || _interrupted || state.phase == SpeechPhase.submitting) {
      return;
    }
    _interrupted = true;
    unawaited(stop(forEditing: true));
    const grace = Duration(seconds: 5);
    if (_current(id) &&
        state.phase == SpeechPhase.finalizing &&
        finalTimeout > grace) {
      _timer?.cancel();
      _timer = Timer(grace, () {
        if (_current(id)) _fail(strings.recordingInterrupted);
      });
    }
  }

  Future<void> stop({bool released = true, bool forEditing = false}) async {
    final id = _active;
    if (id == null) return;
    if (forEditing) _finishAsDraft = true;
    final wasHeld = released && !_sendAllowed;
    if (released) _sendAllowed = true;
    if (_finishAsDraft && state.phase == SpeechPhase.pending) {
      cancel(keepDraft: true);
      return;
    }
    if (wasHeld && state.phase == SpeechPhase.pending) {
      _timer = Timer(autoSendDelay, () => unawaited(_send(id)));
      return;
    }
    if (state.phase == SpeechPhase.requesting ||
        state.phase == SpeechPhase.starting) {
      cancel(); // Releasing before capture starts must not start a later recording.
      return;
    }
    if (state.phase != SpeechPhase.recording) return;
    _waitForFinal();
    await _whileActive(id, () => input.stop(id));
  }

  Future<void> _send(String id) async {
    if (!_current(id) || state.phase != SpeechPhase.pending) return;
    try {
      // The local commit must not wait for a platform connectivity query.
      // A real gateway failure belongs to the turn's normal retry flow.
      _publish(SpeechPhase.submitting);
      if (!_current(id)) return;
      final accepted = await submit(state.text, id);
      if (!_current(id)) return;
      _active = null;
      _cleanup(id);
      _publish(
        accepted ? SpeechPhase.sent : SpeechPhase.draft,
        problem: accepted ? null : strings.couldntSendYourTextIsSaved,
      );
    } catch (_) {
      if (_current(id)) _fail(strings.couldntSendYourTextIsSaved);
    }
  }

  void _cleanup(String id) {
    _ended?.complete();
    _ended = null;
    _preparing = null;
    Future<void>.sync(() => input.cancel(id)).ignore();
  }

  void _fail(String problem, {bool permissionDenied = false}) {
    if (!mounted) return;
    final id = _active;
    if (id == null) return;
    _active = null;
    _clearTimers();
    _cleanup(id);
    _publish(
      SpeechPhase.draft,
      problem: problem,
      permissionDenied: permissionDenied,
    );
  }

  void cancel({bool keepDraft = false}) {
    if (!mounted) return;
    final id = _active;
    _active = null;
    _clearTimers();
    if (state.phase == SpeechPhase.submitting) cancelSubmission();
    if (id != null) _cleanup(id);
    // keepDraft 是用户主动「转为文字修改」，不带提示；具体反馈由调用方给出。
    _publish(
      keepDraft ? SpeechPhase.draft : SpeechPhase.cancelled,
      text: keepDraft ? state.text : '',
    );
  }

  @override
  void dispose() {
    cancel();
    unawaited(_subscription?.cancel());
    levels.dispose();
    super.dispose();
  }
}

String speechErrorMessage(Object error) => switch (error) {
  SpeechFailure(code: SpeechFailureCode.permissionDenied) =>
    strings.allowMicrophoneAccessInSystemSettings,
  SpeechFailure(code: SpeechFailureCode.storage) =>
    strings.storageIsFullOrUnavailableFreeUp,
  SpeechFailure(code: SpeechFailureCode.localeUnavailable) =>
    strings.selectedLanguageIsUnavailable,
  SpeechFailure(code: SpeechFailureCode.onDeviceUnavailable) =>
    strings.thisRecognizerDoesNotSupportOnDevice,
  SpeechFailure(code: SpeechFailureCode.noResult) =>
    strings.couldntHearThatTryAgain,
  SpeechFailure(code: SpeechFailureCode.network) =>
    strings.couldntConnectToSpeechService,
  SpeechFailure(code: SpeechFailureCode.busy) => strings.microphoneInUse,
  SpeechFailure(code: SpeechFailureCode.interrupted) =>
    strings.recordingInterrupted,
  _ => strings.voiceInputUnavailable,
};
