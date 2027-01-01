import 'package:towork/l10n/strings.dart';

import '../../domain/capture/capture_models.dart';

String captureSourceLabel(AppLocalizations l, CaptureSource source) =>
    switch (source) {
      CaptureSource.quickAskVoice => l.quickCaptureSourceQuickAsk,
      CaptureSource.quickTile => l.quickCaptureSourceTile,
      CaptureSource.todoVoice => l.quickCaptureSourceTodoVoice,
      CaptureSource.textCapture => l.quickCaptureSourceText,
      CaptureSource.systemShortcut => l.quickCaptureSourceSystemShortcut,
    };

String captureFailureReasonLabel(
  AppLocalizations l,
  CaptureFailureReason reason,
) => switch (reason) {
  CaptureFailureReason.noResult => l.quickCaptureFailureNoResult,
  CaptureFailureReason.permissionDenied => l.quickCaptureFailurePermission,
  CaptureFailureReason.recognizerUnavailable => l.quickCaptureFailureRecognizer,
  CaptureFailureReason.timeout => l.quickCaptureFailureTimeout,
  CaptureFailureReason.tooLong => l.quickCaptureFailureTooLong,
  CaptureFailureReason.storageFailure => l.quickCaptureFailureStorage,
  CaptureFailureReason.conflict => l.quickCaptureFailureConflict,
  CaptureFailureReason.cancelled => l.cancel,
  CaptureFailureReason.interrupted => l.recordingInterrupted,
};

String captureTimeOptionLabel(AppLocalizations l, CaptureTimeOption option) =>
    switch (option.period) {
      CaptureDayPeriod.morning => l.quickCaptureClarifyMorning(option.hhmm),
      CaptureDayPeriod.afternoon => l.quickCaptureClarifyAfternoon(option.hhmm),
      CaptureDayPeriod.evening => l.quickCaptureClarifyEvening(option.hhmm),
    };
