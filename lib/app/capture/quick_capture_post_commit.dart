import 'package:towork/l10n/strings.dart';

import '../../domain/capture/capture_models.dart';
import '../../domain/chat/chat_input_limits.dart';
import 'quick_capture_service.dart';
import 'quick_capture_session_state.dart';

/// Pure state transitions for text drafts, post-commit clarification answers,
/// dismissals, and receipt undo on [QuickCaptureSessionState].
class QuickCapturePostCommitActions {
  const QuickCapturePostCommitActions._();

  static QuickCaptureSessionState buildDraftPreview({
    required QuickCaptureSessionState current,
    required QuickCaptureService service,
    required String text,
    required String cachedZone,
    required String? stagedRetryId,
  }) {
    final parsed = service.parsePreviewSync(
      text,
      timeZoneName: cachedZone,
      captureId: current.captureId,
    );
    return QuickCaptureSessionState(
      source: current.source,
      phase: QuickCapturePhase.draft,
      captureId: current.captureId,
      transcript: text,
      previewCandidates: parsed.candidates,
      canRetryStaged: stagedRetryId != null && text == current.transcript,
    );
  }

  static QuickCaptureSessionState? checkTextSubmissionLength(
    String trimmed,
    CaptureSource source,
  ) {
    if (trimmed.length <= chatInputLimit) return null;
    return QuickCaptureSessionState(
      source: source,
      phase: QuickCapturePhase.draft,
      transcript: trimmed,
      problem: strings.transcriptIsTooLongSplitItInto,
    );
  }

  static Future<QuickCaptureSessionState?> resolveClarification({
    required QuickCaptureSessionState current,
    required QuickCaptureService service,
    required CaptureTimeClarification clarification,
    required CaptureTimeOption option,
  }) async {
    final committed = current.committed;
    if (committed == null) return null;
    final updated = await service.resolveClarification(
      clarification: clarification,
      chosen: option,
    );
    if (updated == null) return null;
    final nextClarifications = [
      for (final c in current.clarifications)
        if (c.candidateIndex != clarification.candidateIndex) c,
    ];
    return QuickCaptureSessionState(
      source: current.source,
      phase: QuickCapturePhase.committed,
      captureId: current.captureId,
      transcript: current.transcript,
      committed: QuickCaptureCommitResult(
        captureId: committed.captureId,
        operationId: committed.operationId,
        source: committed.source,
        todos: [
          for (final t in committed.todos)
            if (t.id == updated.id) updated else t,
        ],
        trace: committed.trace,
        clarifications: nextClarifications,
        receipt: committed.receipt,
        undo: committed.undo,
      ),
      clarifications: nextClarifications,
    );
  }

  static QuickCaptureSessionState dismissClarification(
    QuickCaptureSessionState current,
    int candidateIndex,
  ) => QuickCaptureSessionState(
    source: current.source,
    phase: current.phase,
    captureId: current.captureId,
    transcript: current.transcript,
    committed: current.committed,
    clarifications: [
      for (final c in current.clarifications)
        if (c.candidateIndex != candidateIndex) c,
    ],
  );

  static Future<QuickCaptureSessionState?> undoCommitted(
    QuickCaptureSessionState current,
  ) async {
    final committed = current.committed;
    if (committed == null || current.undone) return null;
    await committed.undo();
    return QuickCaptureSessionState(
      source: current.source,
      phase: QuickCapturePhase.committed,
      captureId: current.captureId,
      transcript: current.transcript,
      committed: committed,
      undone: true,
    );
  }
}
