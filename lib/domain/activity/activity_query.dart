import 'activity_models.dart';

class ActivitySourceInspection {
  const ActivitySourceInspection({
    required this.eventId,
    required this.todoId,
    required this.status,
    this.event,
    this.currentTodoVersion,
    this.rawTranscript,
    this.captureId,
    this.captureSource,
    this.captureCreatedAtMicros,
    this.sourceMessageId,
    this.sourceSessionId,
    this.chatPromptExcerpt,
  });

  final String eventId;
  final String todoId;
  final ActivitySourceStatus status;
  final ActivityEvent? event;
  final int? currentTodoVersion;
  final String? rawTranscript;
  final String? captureId;
  final String? captureSource;
  final int? captureCreatedAtMicros;
  final String? sourceMessageId;
  final String? sourceSessionId;
  final String? chatPromptExcerpt;

  bool get todoAvailable =>
      status != ActivitySourceStatus.sourceDeleted && event != null;

  bool get hasOpenableChat =>
      sourceSessionId != null && sourceMessageId != null;

  DateTime? get captureCreatedAt => captureCreatedAtMicros == null
      ? null
      : DateTime.fromMicrosecondsSinceEpoch(
          captureCreatedAtMicros!,
          isUtc: true,
        ).toLocal();
}

/// Bounded read-only recall query contract reserved for D5 Agent tools.
class ActivityRecallQuery {
  static const int maxLimit = 20;
  static const int maxTerms = 12;
  static const int maxQueryChars = 160;

  ActivityRecallQuery({
    this.query = '',
    List<String>? terms,
    this.start,
    this.end,
    Set<ActivityEventKind>? kinds,
    Set<String>? categoryIds,
    int limit = 10,
  }) : terms = terms == null
           ? null
           : List.unmodifiable(
               terms
                   .map((e) => e.trim())
                   .where((e) => e.isNotEmpty)
                   .take(maxTerms),
             ),
       kinds = kinds == null ? null : Set.unmodifiable(kinds),
       categoryIds = categoryIds == null ? null : Set.unmodifiable(categoryIds),
       limit = limit.clamp(1, maxLimit);

  final String query;
  final List<String>? terms;
  final DateTime? start;
  final DateTime? end;
  final Set<ActivityEventKind>? kinds;
  final Set<String>? categoryIds;
  final int limit;
}

class ActivityRecallHit {
  const ActivityRecallHit({
    required this.eventId,
    required this.operationId,
    required this.todoId,
    required this.todoVersion,
    required this.kind,
    required this.occurredAtMicros,
    required this.title,
    required this.excerpt,
    this.categoryId,
    this.captureId,
    this.hasTranscript = false,
    this.sourceMessageId,
  });

  final String eventId;
  final String operationId;
  final String todoId;
  final int todoVersion;
  final ActivityEventKind kind;
  final int occurredAtMicros;
  final String title;
  final String excerpt;
  final String? categoryId;
  final String? captureId;
  final bool hasTranscript;
  final String? sourceMessageId;

  DateTime get occurredAt => DateTime.fromMicrosecondsSinceEpoch(
    occurredAtMicros,
    isUtc: true,
  ).toLocal();
}

class ActivityRecallResult {
  ActivityRecallResult({
    required List<ActivityRecallHit> hits,
    required this.fullText,
  }) : hits = List.unmodifiable(hits);

  final List<ActivityRecallHit> hits;
  final bool fullText;
}

class ActivityVerifiedEvent {
  const ActivityVerifiedEvent({
    required this.eventId,
    required this.status,
    this.event,
    this.todoVersion,
    this.hasOpenableTranscript = false,
    this.hasOpenableChat = false,
  });

  final String eventId;
  final ActivityVerificationStatus status;
  final ActivityEvent? event;
  final int? todoVersion;
  final bool hasOpenableTranscript;
  final bool hasOpenableChat;

  bool get isValid =>
      status == ActivityVerificationStatus.valid &&
      event != null &&
      !event!.isUndone;
}

abstract interface class ActivityQueryStore {
  static const int maxVerifyBatch = 50;

  Future<ActivityPage> queryPage({
    DateTime? start,
    DateTime? end,
    Set<ActivityEventKind>? kinds,
    Set<String>? categoryIds,
    bool uncategorizedOnly = false,
    String? searchQuery,
    bool includeUndone = true,
    ActivityCursor? after,
    int limit = 50,
  });

  Future<ActivityPeriodSummary> summarizePeriod({
    required DateTime start,
    required DateTime end,
    Set<String>? categoryIds,
    bool uncategorizedOnly = false,
  });

  Future<OnThisDaySummary> loadOnThisDay(DateTime today, {int perSection = 5});

  Future<bool> isOnThisDayDismissed();

  Future<void> setOnThisDayDismissed(bool dismissed);

  Future<List<ActivityEvent>> loadMonthEvents(
    int year,
    int month, {
    Set<String>? categoryIds,
    bool uncategorizedOnly = false,
  });

  Future<ActivitySourceInspection> inspectEventSource(
    String eventId, {
    int? expectedTodoVersion,
  });

  Future<void> clearEventTranscript(String captureId);

  /// D5 bounded read-only recall search (never includes undone or deleted items).
  Future<ActivityRecallResult> searchRecallEvidence(ActivityRecallQuery query);

  /// D5 bounded verify-by-ID re-check before rendering or opening citations.
  Future<Map<String, ActivityVerifiedEvent>> verifyEventsByIds(
    Iterable<String> eventIds, {
    Map<String, int>? expectedTodoVersions,
  });
}
