import '../models/todo.dart';

/// Explicit offline quick-capture entrypoints. Chat voice and share prefill
/// stay on their own paths and never enter [CaptureSource].
enum CaptureSource {
  quickAskVoice('quick_ask_voice'),
  quickTile('quick_tile'),
  todoVoice('todo_voice'),
  textCapture('text_capture'),
  systemShortcut('system_shortcut');

  const CaptureSource(this.wire);
  final String wire;

  static CaptureSource fromWire(String value) =>
      CaptureSource.values.firstWhere(
        (item) => item.wire == value,
        orElse: () => CaptureSource.textCapture,
      );
}

/// High-level user action across chat, Quick Ask, system shortcuts and tasks.
enum CaptureEntryKind {
  quickAskVoiceCapture,
  quickTile,
  todoHoldToSpeak,
  explicitTextCapture,
  systemVoiceShortcut,
  chatVoice,
  quickAskVoiceChat,
  shareText,
  selectionText,
}

enum CaptureRouteTarget { localCapture, agentChat, prefillOnly }

class CaptureEntryDecision {
  const CaptureEntryDecision({
    required this.kind,
    required this.target,
    this.captureSource,
  });

  final CaptureEntryKind kind;
  final CaptureRouteTarget target;
  final CaptureSource? captureSource;

  bool get usesOfflineCapture => target == CaptureRouteTarget.localCapture;
  bool get usesAgent => target == CaptureRouteTarget.agentChat;
  bool get isPrefillOnly => target == CaptureRouteTarget.prefillOnly;
}

/// Deterministic routing table for V1 1.1: separates offline quick capture
/// from ordinary conversational voice and share/selection prefill.
CaptureEntryDecision resolveCaptureEntry(CaptureEntryKind kind) =>
    switch (kind) {
      CaptureEntryKind.quickAskVoiceCapture => const CaptureEntryDecision(
        kind: CaptureEntryKind.quickAskVoiceCapture,
        target: CaptureRouteTarget.localCapture,
        captureSource: CaptureSource.quickAskVoice,
      ),
      CaptureEntryKind.quickTile => const CaptureEntryDecision(
        kind: CaptureEntryKind.quickTile,
        target: CaptureRouteTarget.localCapture,
        captureSource: CaptureSource.quickTile,
      ),
      CaptureEntryKind.todoHoldToSpeak => const CaptureEntryDecision(
        kind: CaptureEntryKind.todoHoldToSpeak,
        target: CaptureRouteTarget.localCapture,
        captureSource: CaptureSource.todoVoice,
      ),
      CaptureEntryKind.explicitTextCapture => const CaptureEntryDecision(
        kind: CaptureEntryKind.explicitTextCapture,
        target: CaptureRouteTarget.localCapture,
        captureSource: CaptureSource.textCapture,
      ),
      CaptureEntryKind.systemVoiceShortcut => const CaptureEntryDecision(
        kind: CaptureEntryKind.systemVoiceShortcut,
        target: CaptureRouteTarget.localCapture,
        captureSource: CaptureSource.systemShortcut,
      ),
      CaptureEntryKind.chatVoice => const CaptureEntryDecision(
        kind: CaptureEntryKind.chatVoice,
        target: CaptureRouteTarget.agentChat,
      ),
      CaptureEntryKind.quickAskVoiceChat => const CaptureEntryDecision(
        kind: CaptureEntryKind.quickAskVoiceChat,
        target: CaptureRouteTarget.agentChat,
      ),
      CaptureEntryKind.shareText => const CaptureEntryDecision(
        kind: CaptureEntryKind.shareText,
        target: CaptureRouteTarget.prefillOnly,
      ),
      CaptureEntryKind.selectionText => const CaptureEntryDecision(
        kind: CaptureEntryKind.selectionText,
        target: CaptureRouteTarget.prefillOnly,
      ),
    };

enum CaptureParseStatus {
  resolved('resolved'),
  needsReview('needs_review'),
  ambiguousTime('ambiguous_time'),
  undone('undone'),
  deleted('deleted');

  const CaptureParseStatus(this.wire);
  final String wire;

  bool get requiresAttention =>
      this == CaptureParseStatus.needsReview ||
      this == CaptureParseStatus.ambiguousTime;

  static CaptureParseStatus fromWire(String value) =>
      CaptureParseStatus.values.firstWhere(
        (item) => item.wire == value,
        orElse: () => CaptureParseStatus.needsReview,
      );
}

enum CaptureCommitState {
  staged('staged'),
  committed('committed'),
  undone('undone');

  const CaptureCommitState(this.wire);
  final String wire;

  static CaptureCommitState fromWire(String value) =>
      CaptureCommitState.values.firstWhere(
        (item) => item.wire == value,
        orElse: () => CaptureCommitState.staged,
      );
}

enum CaptureFailureReason {
  cancelled('cancelled'),
  interrupted('interrupted'),
  noResult('no_result'),
  permissionDenied('permission_denied'),
  recognizerUnavailable('recognizer_unavailable'),
  timeout('timeout'),
  tooLong('too_long'),
  storageFailure('storage_failure'),
  conflict('conflict');

  const CaptureFailureReason(this.wire);
  final String wire;

  static CaptureFailureReason fromWire(String value) =>
      CaptureFailureReason.values.firstWhere(
        (item) => item.wire == value,
        orElse: () => CaptureFailureReason.storageFailure,
      );
}

enum CaptureDayPeriod { morning, afternoon, evening }

class CaptureTimeOption {
  const CaptureTimeOption({
    required this.period,
    required this.hour,
    required this.minute,
    required this.resolvedDueAt,
  });

  final CaptureDayPeriod period;
  final int hour;
  final int minute;
  final DateTime resolvedDueAt;

  String get hhmm =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

/// Time-only clarification prompt (V2 1.4). Dismissing it preserves the saved
/// `needsReview` task and its raw transcript without fabricating an alarm.
class CaptureTimeClarification {
  CaptureTimeClarification({
    required this.candidateIndex,
    required this.resolvedTitle,
    required this.rawHour,
    required this.minute,
    required List<CaptureTimeOption> options,
    this.remindOffsetMinutes,
    this.todoId,
    this.expectedVersion,
  }) : options = List.unmodifiable(options);

  final int candidateIndex;
  final String resolvedTitle;
  final int rawHour;
  final int minute;
  final List<CaptureTimeOption> options;
  final int? remindOffsetMinutes;
  final String? todoId;
  final int? expectedVersion;

  CaptureTimeClarification bindTodo({
    required String id,
    required int version,
  }) => CaptureTimeClarification(
    candidateIndex: candidateIndex,
    resolvedTitle: resolvedTitle,
    rawHour: rawHour,
    minute: minute,
    options: options,
    remindOffsetMinutes: remindOffsetMinutes,
    todoId: id,
    expectedVersion: version,
  );
}

class CaptureCandidate {
  const CaptureCandidate({
    required this.index,
    required this.title,
    required this.rawClause,
    required this.parseStatus,
    this.dueAt,
    this.hasExplicitTime = false,
    this.remindOffsetMinutes,
    this.repeatRule,
    this.repeatTimezone,
    this.clarification,
  });

  final int index;
  final String title;
  final String rawClause;
  final CaptureParseStatus parseStatus;
  final DateTime? dueAt;
  final bool hasExplicitTime;
  final int? remindOffsetMinutes;
  final String? repeatRule;
  final String? repeatTimezone;
  final CaptureTimeClarification? clarification;

  bool get isRecurring => repeatRule != null && repeatTimezone != null;
  bool get hasReminder => dueAt != null && remindOffsetMinutes != null;
  bool get needsReview => parseStatus.requiresAttention;

  List<RemindRule> buildRemindRules(String idPrefix) {
    if (dueAt == null || remindOffsetMinutes == null || needsReview) {
      return const [];
    }
    return [
      RemindRule(id: '${idPrefix}_r0', offsetMinutes: remindOffsetMinutes),
    ];
  }
}

class CaptureParseResult {
  CaptureParseResult({
    required this.rawText,
    required List<CaptureCandidate> candidates,
    this.captureId,
    this.sequence = 0,
    this.isTemporary = false,
  }) : candidates = List.unmodifiable(candidates);

  final String rawText;
  final List<CaptureCandidate> candidates;
  final String? captureId;
  final int sequence;
  final bool isTemporary;

  bool get isEmpty => candidates.isEmpty;

  CaptureParseStatus get overallStatus {
    if (candidates.any(
      (c) => c.parseStatus == CaptureParseStatus.ambiguousTime,
    )) {
      return CaptureParseStatus.ambiguousTime;
    }
    if (candidates.any(
      (c) => c.parseStatus == CaptureParseStatus.needsReview,
    )) {
      return CaptureParseStatus.needsReview;
    }
    return CaptureParseStatus.resolved;
  }
}

class CaptureTrace {
  const CaptureTrace({
    required this.captureId,
    required this.operationId,
    required this.source,
    required this.parseStatus,
    required this.commitState,
    required this.itemCount,
    required this.createdAt,
    this.todoParseStatus,
    this.rawText,
    this.rawClearedAt,
    this.committedAt,
    this.undoneAt,
    this.deletedAt,
    this.latencyMs,
  });

  final String captureId;
  final String operationId;
  final CaptureSource source;
  final CaptureParseStatus parseStatus;
  final CaptureParseStatus? todoParseStatus;
  final CaptureCommitState commitState;
  final int itemCount;
  final DateTime createdAt;
  final String? rawText;
  final DateTime? rawClearedAt;
  final DateTime? committedAt;
  final DateTime? undoneAt;
  final DateTime? deletedAt;
  final int? latencyMs;

  bool get hasRawText => rawText != null && rawText!.isNotEmpty;
  bool get isRawCleared => !hasRawText && rawClearedAt != null;
  CaptureParseStatus get effectiveItemStatus => todoParseStatus ?? parseStatus;
}

class CaptureSourceMetrics {
  CaptureSourceMetrics({
    required this.source,
    required this.validCaptures,
    required this.firstPassSucceeded,
    required this.committedOperations,
    required this.undoneOperations,
    required List<int> latenciesMs,
    this.cancelledCount = 0,
    this.interruptedCount = 0,
    Map<CaptureFailureReason, int> failureCounts = const {},
  }) : latenciesMs = List.unmodifiable([...latenciesMs]..sort()),
       failureCounts = Map.unmodifiable(failureCounts);

  final CaptureSource? source;
  final int validCaptures;
  final int firstPassSucceeded;
  final int committedOperations;
  final int undoneOperations;
  final List<int> latenciesMs;
  final int cancelledCount;
  final int interruptedCount;
  final Map<CaptureFailureReason, int> failureCounts;

  int? get medianLatencyMs {
    if (latenciesMs.isEmpty) return null;
    final mid = latenciesMs.length ~/ 2;
    return latenciesMs.length.isOdd
        ? latenciesMs[mid]
        : ((latenciesMs[mid - 1] + latenciesMs[mid]) / 2).round();
  }

  int? get averageLatencyMs {
    if (latenciesMs.isEmpty) return null;
    final sum = latenciesMs.fold<int>(0, (a, b) => a + b);
    return (sum / latenciesMs.length).round();
  }
}

class CaptureMetricsSummary {
  CaptureMetricsSummary({
    required this.overall,
    required Map<CaptureSource, CaptureSourceMetrics> bySource,
  }) : bySource = Map.unmodifiable(bySource);

  final CaptureSourceMetrics overall;
  final Map<CaptureSource, CaptureSourceMetrics> bySource;
}

/// Narrow hook payload for V2.2 optional model refinement. Deliberately omits
/// raw transcripts so unconsented or automatic raw text exposure cannot occur.
class CaptureRefinementItem {
  const CaptureRefinementItem({
    required this.todoId,
    required this.expectedVersion,
    required this.title,
    this.dueAt,
    this.categoryId,
  });

  final String todoId;
  final int expectedVersion;
  final String title;
  final DateTime? dueAt;
  final String? categoryId;
}

class CaptureRefinementTarget {
  CaptureRefinementTarget({
    required this.captureId,
    required this.operationId,
    required List<CaptureRefinementItem> items,
  }) : items = List.unmodifiable(items);

  final String captureId;
  final String operationId;
  final List<CaptureRefinementItem> items;
}

abstract interface class CaptureRefinementGateway {
  Future<void> requestRefinement(CaptureRefinementTarget target);
}
