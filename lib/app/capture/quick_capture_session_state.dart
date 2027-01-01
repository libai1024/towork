import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:towork/l10n/strings.dart';

import '../../domain/capture/capture_models.dart';
import '../../domain/speech/speech_input.dart';
import 'quick_capture_service.dart';

enum QuickCapturePhase {
  idle,
  requesting,
  starting,
  recording,
  finalizing,
  committing,
  committed,
  draft,
  cancelled,
}

class QuickCaptureMeter extends ChangeNotifier {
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

class QuickCaptureSessionState {
  QuickCaptureSessionState({
    required this.source,
    this.phase = QuickCapturePhase.idle,
    this.captureId,
    this.partialSequence = 0,
    this.transcript = '',
    List<CaptureCandidate> previewCandidates = const [],
    this.committed,
    List<CaptureTimeClarification> clarifications = const [],
    this.problem,
    this.permissionDenied = false,
    this.interrupted = false,
    this.canRetryStaged = false,
    this.undone = false,
  }) : previewCandidates = List.unmodifiable(previewCandidates),
       clarifications = List.unmodifiable(clarifications);

  final CaptureSource source;
  final QuickCapturePhase phase;
  final String? captureId;
  final int partialSequence;
  final String transcript;
  final List<CaptureCandidate> previewCandidates;
  final QuickCaptureCommitResult? committed;
  final List<CaptureTimeClarification> clarifications;
  final String? problem;
  final bool permissionDenied;
  final bool interrupted;
  final bool canRetryStaged;
  final bool undone;

  bool get isListeningOrFinalizing =>
      phase == QuickCapturePhase.requesting ||
      phase == QuickCapturePhase.starting ||
      phase == QuickCapturePhase.recording ||
      phase == QuickCapturePhase.finalizing;
}

(CaptureFailureReason, bool) classifyCaptureSpeechError(Object error) =>
    switch (error) {
      SpeechFailure(code: SpeechFailureCode.permissionDenied) => (
        CaptureFailureReason.permissionDenied,
        true,
      ),
      SpeechFailure(code: SpeechFailureCode.noResult) => (
        CaptureFailureReason.noResult,
        false,
      ),
      SpeechFailure(code: SpeechFailureCode.finalTimeout) => (
        CaptureFailureReason.timeout,
        false,
      ),
      SpeechFailure(code: SpeechFailureCode.tooLong) => (
        CaptureFailureReason.tooLong,
        false,
      ),
      SpeechFailure(code: SpeechFailureCode.interrupted) => (
        CaptureFailureReason.interrupted,
        false,
      ),
      SpeechFailure(code: SpeechFailureCode.storage) => (
        CaptureFailureReason.storageFailure,
        false,
      ),
      _ => (CaptureFailureReason.recognizerUnavailable, false),
    };

String captureSpeechErrorMessage(Object error) => switch (error) {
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
