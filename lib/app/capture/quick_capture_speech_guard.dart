import 'dart:async';

import 'package:towork/l10n/strings.dart';

import '../../domain/capture/capture_models.dart';
import '../../domain/capture/capture_utterance_parser.dart';
import '../../domain/chat/chat_input_limits.dart';
import '../../domain/speech/speech_input.dart';
import 'quick_capture_service.dart';
import 'quick_capture_session_state.dart';

void verifyCaptureSpeechCapabilities(
  SpeechCapabilities capabilities, {
  required String recognitionLocale,
  required bool onDevice,
}) {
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
}

Future<void> prepareAndStartCaptureMic({
  required SpeechInput input,
  required String id,
  required String recognitionLocale,
  required bool onDevice,
  required Duration prepareTimeout,
  required Duration startTimeout,
  required bool Function() isCurrent,
  required QuickCapturePhase Function() currentPhase,
  required void Function(Timer) setTimer,
  required void Function() cancelTimer,
  required void Function() onStarting,
  required void Function(CaptureFailureReason, String, {bool permissionDenied})
  onFailure,
}) async {
  setTimer(
    Timer(prepareTimeout, () {
      if (isCurrent() && currentPhase() == QuickCapturePhase.requesting) {
        onFailure(
          CaptureFailureReason.recognizerUnavailable,
          strings.voiceInputUnavailable,
        );
      }
    }),
  );
  try {
    final cap = await input.prepare(recognitionLocale, isCurrent: isCurrent);
    if (!isCurrent()) return;
    cancelTimer();
    verifyCaptureSpeechCapabilities(
      cap,
      recognitionLocale: recognitionLocale,
      onDevice: onDevice,
    );
    onStarting();
    setTimer(
      Timer(startTimeout, () {
        if (isCurrent() && currentPhase() == QuickCapturePhase.starting) {
          onFailure(
            CaptureFailureReason.recognizerUnavailable,
            strings.couldntStartVoiceInput,
          );
        }
      }),
    );
    await input.start(id, locale: recognitionLocale, onDevice: onDevice);
  } on Object catch (error) {
    if (!isCurrent()) return;
    final (r, denied) = classifyCaptureSpeechError(error);
    onFailure(r, captureSpeechErrorMessage(error), permissionDenied: denied);
  }
}

(CaptureFailureReason, String)? validateFinalCaptureText(String trimmed) {
  if (trimmed.isEmpty) {
    return (CaptureFailureReason.noResult, strings.couldntHearThatTryAgain);
  }
  if (trimmed.length > chatInputLimit) {
    return (
      CaptureFailureReason.tooLong,
      strings.transcriptIsTooLongSplitItInto,
    );
  }
  return null;
}

QuickCaptureSessionState? buildPartialPreviewState({
  required QuickCaptureSessionState current,
  required CapturePreviewTracker tracker,
  required String id,
  required int sequence,
  required String text,
  required DateTime now,
  required String timeZoneName,
}) {
  final preview = tracker.updatePartial(
    captureId: id,
    sequence: sequence,
    text: text,
    now: now,
    timeZoneName: timeZoneName,
  );
  if (preview == null) return null;
  return QuickCaptureSessionState(
    source: current.source,
    phase: current.phase,
    captureId: id,
    partialSequence: sequence,
    transcript: text,
    previewCandidates: preview.candidates,
    interrupted: current.interrupted,
  );
}

QuickCaptureSessionState buildFailedAsrDraftState({
  required QuickCaptureSessionState current,
  required String id,
  required String problem,
  required bool permissionDenied,
}) => QuickCaptureSessionState(
  source: current.source,
  phase: QuickCapturePhase.draft,
  captureId: id,
  transcript: current.transcript,
  previewCandidates: current.previewCandidates,
  problem: problem,
  permissionDenied: permissionDenied,
  interrupted: current.interrupted,
);

QuickCaptureSessionState buildInterruptedCaptureState(
  QuickCaptureSessionState current,
  String id, {
  bool asDraft = false,
  String? transcript,
}) => QuickCaptureSessionState(
  source: current.source,
  phase: asDraft ? QuickCapturePhase.draft : current.phase,
  captureId: id,
  partialSequence: current.partialSequence,
  transcript: transcript ?? current.transcript,
  previewCandidates: current.previewCandidates,
  interrupted: true,
);

QuickCaptureSessionState buildCancelledCaptureState(
  QuickCaptureSessionState current, {
  required bool keepDraft,
  required String? id,
}) => QuickCaptureSessionState(
  source: current.source,
  phase: keepDraft ? QuickCapturePhase.draft : QuickCapturePhase.cancelled,
  captureId: keepDraft ? id : null,
  transcript: keepDraft ? current.transcript : '',
  previewCandidates: keepDraft ? current.previewCandidates : const [],
);

Future<(QuickCaptureSessionState, bool, String?)> executeCaptureCommit({
  required QuickCaptureService service,
  required String id,
  required String text,
  required CaptureSource source,
  required List<CaptureCandidate> previewCandidates,
  required int Function() measureLatency,
  required bool retryStaged,
  String? categoryId,
  required bool Function() isActive,
}) async {
  try {
    final res = retryStaged && service.store != null
        ? await service.retry(
            captureId: id,
            source: source,
            measureLatency: measureLatency,
          )
        : await service.commit(
            captureId: id,
            source: source,
            text: text,
            categoryId: categoryId,
            measureLatency: measureLatency,
          );
    if (!isActive()) {
      return (QuickCaptureSessionState(source: source), false, null);
    }
    return (
      QuickCaptureSessionState(
        source: source,
        phase: QuickCapturePhase.committed,
        captureId: id,
        transcript: text,
        committed: res,
        clarifications: res.clarifications,
      ),
      true,
      null,
    );
  } on Object {
    if (!isActive()) {
      return (QuickCaptureSessionState(source: source), false, null);
    }
    return (
      QuickCaptureSessionState(
        source: source,
        phase: QuickCapturePhase.draft,
        captureId: id,
        transcript: text,
        previewCandidates: previewCandidates,
        problem: strings.quickCaptureSaveFailedDraftRetained,
        canRetryStaged: true,
      ),
      false,
      id,
    );
  }
}
