import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:towork/l10n/strings.dart';

import '../../domain/capture/capture_models.dart';
import '../../domain/capture/capture_utterance_parser.dart';
import '../../domain/chat/chat_input_limits.dart';
import '../../domain/speech/speech_input.dart';
import '../../domain/workspace/workspace_commands.dart';
import 'quick_capture_post_commit.dart';
import 'quick_capture_service.dart';
import 'quick_capture_session_state.dart';
import 'quick_capture_speech_guard.dart';

export 'quick_capture_session_state.dart';

class QuickCaptureSessionController
    extends StateNotifier<QuickCaptureSessionState> {
  QuickCaptureSessionController({
    required this.input,
    required this.service,
    required CaptureSource source,
    this.categoryId,
    this.finalTimeout = const Duration(seconds: 15),
    this.startTimeout = const Duration(seconds: 8),
    this.prepareTimeout = const Duration(minutes: 1),
    this.maxRecording = const Duration(seconds: 60),
    String Function()? newId,
    Duration Function()? monotonicElapsed,
  }) : _newId = newId ?? (() => newWorkspaceId('qcap')),
       _monotonic = monotonicElapsed,
       super(QuickCaptureSessionState(source: source)) {
    _uptime.start();
    _subscription = input.events.listen(
      _onSpeechEvent,
      onError: (Object _) => _failAsr(
        CaptureFailureReason.interrupted,
        strings.voiceInputInterrupted,
      ),
    );
  }

  final SpeechInput input;
  final QuickCaptureService service;
  final String? categoryId;
  final Duration finalTimeout, startTimeout, prepareTimeout, maxRecording;
  final String Function() _newId;
  final Duration Function()? _monotonic;
  final Stopwatch _uptime = Stopwatch();
  QuickCaptureSessionState get snapshot => state;
  Duration get _elapsed => _monotonic?.call() ?? _uptime.elapsed;

  final QuickCaptureMeter levels = QuickCaptureMeter();
  final CapturePreviewTracker _preview = CapturePreviewTracker();

  StreamSubscription<SpeechEvent>? _subscription;
  Timer? _timer, _limit;
  String? _activeId, _pendingFinalText, _stagedRetryId;
  String _cachedZone = '';
  int _seq = 0;
  bool _acceptedFinal = false, _finishAsDraft = false, _released = false;
  Duration? _releasedAt;

  bool _isCurrent(String id) => mounted && _activeId == id;

  void _clearTimers() {
    _timer?.cancel();
    _limit?.cancel();
  }

  Future<void> startVoice({
    bool held = false,
    String? locale,
    bool onDevice = true,
  }) async {
    if (!mounted || _activeId != null) return;
    final id = _newId();
    _activeId = id;
    _seq = 0;
    _cachedZone = '';
    _acceptedFinal = false;
    _finishAsDraft = false;
    _released = !held;
    _releasedAt = null;
    _pendingFinalText = null;
    _stagedRetryId = null;
    levels.reset();
    _preview.begin(id);
    state = QuickCaptureSessionState(
      source: state.source,
      phase: QuickCapturePhase.requesting,
      captureId: id,
    );
    unawaited(
      service.readTimeZone().then<void>((z) {
        if (_isCurrent(id)) _cachedZone = z;
      }, onError: (_) {}),
    );
    await prepareAndStartCaptureMic(
      input: input,
      id: id,
      recognitionLocale: locale ?? speechLocale,
      onDevice: onDevice,
      prepareTimeout: prepareTimeout,
      startTimeout: startTimeout,
      isCurrent: () => _isCurrent(id),
      currentPhase: () => state.phase,
      setTimer: (t) => _timer = t,
      cancelTimer: () => _timer?.cancel(),
      onStarting: () => state = QuickCaptureSessionState(
        source: state.source,
        phase: QuickCapturePhase.starting,
        captureId: id,
      ),
      onFailure: _failAsr,
    );
  }

  void _onSpeechEvent(SpeechEvent event) {
    if (!_isCurrent(event.captureId)) return;
    switch (event.kind) {
      case SpeechEventKind.level:
        if (state.phase == QuickCapturePhase.recording) {
          levels.push(event.level);
        }
      case SpeechEventKind.listening:
        if (state.phase != QuickCapturePhase.starting) return;
        _timer?.cancel();
        _limit = Timer(maxRecording, () {
          if (_isCurrent(event.captureId)) {
            unawaited(stopVoice(released: false));
          }
        });
        state = QuickCaptureSessionState(
          source: state.source,
          phase: QuickCapturePhase.recording,
          captureId: event.captureId,
        );
      case SpeechEventKind.partial:
        if (!state.isListeningOrFinalizing || _acceptedFinal) return;
        if (event.text.length > chatInputLimit) {
          _failAsr(
            CaptureFailureReason.tooLong,
            strings.transcriptIsTooLongSplitItInto,
          );
          return;
        }
        final next = buildPartialPreviewState(
          current: state,
          tracker: _preview,
          id: event.captureId,
          sequence: ++_seq,
          text: event.text,
          now: service.clock(),
          timeZoneName: _cachedZone,
        );
        if (next != null) state = next;
      case SpeechEventKind.finalResult:
        _handleFinalTranscript(event.captureId, event.text);
      case SpeechEventKind.interrupted:
        interrupt();
      case SpeechEventKind.ended:
        if (state.phase == QuickCapturePhase.recording) {
          _releasedAt ??= _elapsed;
          _enterFinalizing(event.captureId);
        }
      case SpeechEventKind.error:
        if (state.phase != QuickCapturePhase.committing) {
          final f = SpeechFailure(event.error ?? SpeechFailureCode.interrupted);
          final (r, denied) = classifyCaptureSpeechError(f);
          _failAsr(r, captureSpeechErrorMessage(f), permissionDenied: denied);
        }
    }
  }

  void _handleFinalTranscript(String id, String rawText) {
    if (!state.isListeningOrFinalizing || _acceptedFinal) return;
    _acceptedFinal = true;
    _clearTimers();
    final trimmed = rawText.trim();
    if (validateFinalCaptureText(trimmed) case (final reason, final msg)) {
      _failAsr(reason, msg);
      return;
    }
    final parsed = service.parsePreviewSync(
      trimmed,
      timeZoneName: _cachedZone,
      captureId: id,
    );
    if (_finishAsDraft || !_released) {
      if (_finishAsDraft) _retireMic(id);
      if (!_finishAsDraft) _pendingFinalText = trimmed;
      state = QuickCaptureSessionState(
        source: state.source,
        phase: _finishAsDraft
            ? QuickCapturePhase.draft
            : QuickCapturePhase.finalizing,
        captureId: id,
        partialSequence: _finishAsDraft ? state.partialSequence : ++_seq,
        transcript: trimmed,
        previewCandidates: parsed.candidates,
        interrupted: state.interrupted,
      );
      return;
    }
    _releasedAt ??= _elapsed;
    unawaited(_commitFinal(id, trimmed));
  }

  void _enterFinalizing(String id) {
    if (state.phase == QuickCapturePhase.finalizing) return;
    _clearTimers();
    _timer = Timer(finalTimeout, () {
      if (_isCurrent(id)) {
        _failAsr(
          CaptureFailureReason.timeout,
          strings.recognitionTimedOutTryAgain,
        );
      }
    });
    state = QuickCaptureSessionState(
      source: state.source,
      phase: QuickCapturePhase.finalizing,
      captureId: id,
      partialSequence: state.partialSequence,
      transcript: state.transcript,
      previewCandidates: state.previewCandidates,
      interrupted: state.interrupted,
    );
  }

  void interrupt() {
    final id = _activeId;
    if (id == null ||
        state.interrupted ||
        state.phase == QuickCapturePhase.committing) {
      return;
    }
    _finishAsDraft = true;
    state = buildInterruptedCaptureState(state, id);
    unawaited(
      service.recordOutcome(
        captureId: id,
        source: state.source,
        reason: CaptureFailureReason.interrupted,
      ),
    );
    unawaited(stopVoice(forEditing: true));
    const grace = Duration(seconds: 5);
    if (_isCurrent(id) &&
        state.phase == QuickCapturePhase.finalizing &&
        finalTimeout > grace) {
      _timer?.cancel();
      _timer = Timer(grace, () {
        if (_isCurrent(id)) {
          _retireMic(id);
          state = buildInterruptedCaptureState(state, id, asDraft: true);
        }
      });
    }
  }

  Future<void> stopVoice({
    bool released = true,
    bool forEditing = false,
  }) async {
    final id = _activeId;
    if (id == null) return;
    if (forEditing) _finishAsDraft = true;
    if (released) {
      _released = true;
      _releasedAt ??= _elapsed;
    }
    if (_pendingFinalText != null && _released) {
      final pending = _pendingFinalText!;
      _pendingFinalText = null;
      if (_finishAsDraft) {
        _retireMic(id);
        state = buildInterruptedCaptureState(
          state,
          id,
          asDraft: true,
          transcript: pending,
        );
      } else {
        await _commitFinal(id, pending);
      }
      return;
    }
    if (state.phase == QuickCapturePhase.requesting ||
        state.phase == QuickCapturePhase.starting) {
      cancel();
      return;
    }
    if (state.phase != QuickCapturePhase.recording) return;
    _enterFinalizing(id);
    try {
      await input.stop(id);
    } on Object catch (error) {
      if (_isCurrent(id)) {
        final (r, denied) = classifyCaptureSpeechError(error);
        _failAsr(r, captureSpeechErrorMessage(error), permissionDenied: denied);
      }
    }
  }

  void updateDraftText(String text) {
    if (!mounted || state.isListeningOrFinalizing) return;
    state = QuickCapturePostCommitActions.buildDraftPreview(
      current: state,
      service: service,
      text: text,
      cachedZone: _cachedZone,
      stagedRetryId: _stagedRetryId,
    );
  }

  Future<bool> submitText(String text, {CaptureSource? overrideSource}) async {
    final trimmed = text.trim();
    if (!mounted ||
        state.isListeningOrFinalizing ||
        trimmed.isEmpty ||
        state.phase == QuickCapturePhase.committing) {
      return false;
    }
    final src = overrideSource ?? state.source;
    if (QuickCapturePostCommitActions.checkTextSubmissionLength(trimmed, src)
        case final overLimit?) {
      state = overLimit;
      return false;
    }
    final useRetry =
        _stagedRetryId != null &&
        trimmed == state.transcript &&
        state.canRetryStaged;
    final id = useRetry ? _stagedRetryId! : _newId();
    _releasedAt = _elapsed;
    _activeId = id;
    return _commitFinal(
      id,
      trimmed,
      sourceOverride: overrideSource ?? CaptureSource.textCapture,
      retryStaged: useRetry,
    );
  }

  Future<bool> retryFailedCommit() async {
    final id = _stagedRetryId;
    if (!mounted || id == null || state.phase == QuickCapturePhase.committing) {
      return false;
    }
    _releasedAt = _elapsed;
    _activeId = id;
    return _commitFinal(id, state.transcript, retryStaged: true);
  }

  Future<bool> _commitFinal(
    String id,
    String text, {
    CaptureSource? sourceOverride,
    bool retryStaged = false,
  }) async {
    final src = sourceOverride ?? state.source;
    final preview = state.previewCandidates;
    _preview.finalize(
      captureId: id,
      text: text,
      now: service.clock(),
      timeZoneName: _cachedZone,
    );
    _retireMic(id, keepActiveForCommit: true);
    state = QuickCaptureSessionState(
      source: src,
      phase: QuickCapturePhase.committing,
      captureId: id,
      transcript: text,
      previewCandidates: preview,
    );
    final releasedAt = _releasedAt ?? _elapsed;
    final (next, ok, retryId) = await executeCaptureCommit(
      service: service,
      id: id,
      text: text,
      source: src,
      previewCandidates: preview,
      measureLatency: () => (_elapsed - releasedAt).inMilliseconds,
      retryStaged: retryStaged,
      categoryId: categoryId,
      isActive: () => mounted && _activeId == id,
    );
    if (!mounted || _activeId != id) return false;
    _activeId = null;
    _stagedRetryId = retryId;
    state = next;
    return ok;
  }

  Future<void> answerClarification(
    CaptureTimeClarification clarification,
    CaptureTimeOption option,
  ) async {
    if (!mounted) return;
    final next = await QuickCapturePostCommitActions.resolveClarification(
      current: state,
      service: service,
      clarification: clarification,
      option: option,
    );
    if (mounted && next != null) state = next;
  }

  void dismissClarification(int candidateIndex) {
    if (mounted) {
      state = QuickCapturePostCommitActions.dismissClarification(
        state,
        candidateIndex,
      );
    }
  }

  Future<bool> undoCommitted() async {
    if (!mounted) return false;
    final next = await QuickCapturePostCommitActions.undoCommitted(state);
    if (next == null) return false;
    if (mounted) state = next;
    return true;
  }

  void cancel({bool keepDraft = false}) {
    if (!mounted) return;
    final id = _activeId;
    _activeId = null;
    _pendingFinalText = null;
    _clearTimers();
    _preview.cancel(id);
    if (id != null) {
      Future<void>.sync(() => input.cancel(id)).ignore();
      if (!keepDraft) {
        unawaited(
          service.recordOutcome(
            captureId: id,
            source: state.source,
            reason: CaptureFailureReason.cancelled,
          ),
        );
      }
    }
    if (!keepDraft && _stagedRetryId != null) {
      final staged = _stagedRetryId!;
      _stagedRetryId = null;
      unawaited(service.discardStaged(staged));
    }
    state = buildCancelledCaptureState(state, keepDraft: keepDraft, id: id);
  }

  void _retireMic(String id, {bool keepActiveForCommit = false}) {
    if (!keepActiveForCommit) _activeId = null;
    _clearTimers();
    Future<void>.sync(() => input.cancel(id)).ignore();
  }

  void _failAsr(
    CaptureFailureReason reason,
    String problem, {
    bool permissionDenied = false,
  }) {
    if (!mounted) return;
    final id = _activeId;
    if (id == null) return;
    _retireMic(id);
    _preview.cancel(id);
    unawaited(
      service.recordOutcome(
        captureId: id,
        source: state.source,
        reason: reason,
      ),
    );
    state = buildFailedAsrDraftState(
      current: state,
      id: id,
      problem: problem,
      permissionDenied: permissionDenied,
    );
  }

  @override
  void dispose() {
    if (_activeId != null) {
      final id = _activeId!;
      _activeId = null;
      _clearTimers();
      Future<void>.sync(() => input.cancel(id)).ignore();
    }
    unawaited(_subscription?.cancel());
    levels.dispose();
    super.dispose();
  }
}
