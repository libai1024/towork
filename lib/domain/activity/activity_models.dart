import '../local_calendar.dart';

export 'activity_query.dart';

enum ActivityEventKind {
  created('created'),
  completed('completed'),
  rescheduled('rescheduled'),
  cancelled('cancelled');

  const ActivityEventKind(this.wire);
  final String wire;

  static ActivityEventKind? tryFromWire(String? value) {
    if (value == null) return null;
    for (final item in ActivityEventKind.values) {
      if (item.wire == value) return item;
    }
    return null;
  }

  static ActivityEventKind fromWire(String value) =>
      tryFromWire(value) ??
      (throw FormatException('Unknown ActivityEventKind: $value'));
}

enum ActivityPeriodUnit { day, week, month }

enum ActivitySourceStatus {
  available,
  noTranscript,
  transcriptCleared,
  chatUnavailable,
  sourceDeleted,
}

enum ActivityVerificationStatus {
  valid,
  undone,
  deleted,
  notFound,
  versionMismatch,
}

String buildActivityEventId({
  required String operationId,
  required String entityId,
  required ActivityEventKind kind,
}) => '$operationId:$entityId:${kind.wire}';

/// Half-open local calendar window `[start, end)` for day, ISO week, or month.
({DateTime start, DateTime end}) activityPeriodBounds(
  DateTime anchor,
  ActivityPeriodUnit unit,
) {
  final local = anchor.toLocal();
  return switch (unit) {
    ActivityPeriodUnit.day => (
      start: DateTime(local.year, local.month, local.day),
      end: DateTime(local.year, local.month, local.day + 1),
    ),
    ActivityPeriodUnit.week => () {
      final monday = weekStart(local);
      return (
        start: monday,
        end: DateTime(monday.year, monday.month, monday.day + 7),
      );
    }(),
    ActivityPeriodUnit.month => (
      start: DateTime(local.year, local.month),
      end: DateTime(local.year, local.month + 1),
    ),
  };
}

DateTime shiftActivityAnchor(
  DateTime anchor,
  ActivityPeriodUnit unit,
  int delta,
) {
  final local = anchor.toLocal();
  return switch (unit) {
    ActivityPeriodUnit.day => DateTime(
      local.year,
      local.month,
      local.day + delta,
    ),
    ActivityPeriodUnit.week => DateTime(
      local.year,
      local.month,
      local.day + 7 * delta,
    ),
    ActivityPeriodUnit.month => () {
      final targetMonthStart = DateTime(local.year, local.month + delta);
      final maxDay = DateTime(
        targetMonthStart.year,
        targetMonthStart.month + 1,
        0,
      ).day;
      final clampedDay = local.day <= maxDay ? local.day : maxDay;
      return DateTime(
        targetMonthStart.year,
        targetMonthStart.month,
        clampedDay,
      );
    }(),
  };
}

/// Resolves exact calendar counterparts for "last month today" and "last year
/// today". Missing calendar dates (e.g. Feb 29 in a non-leap year, or the 31st
/// following a 28/29/30-day month) return `null` instead of clamping.
({DateTime? lastMonthDate, DateTime? lastYearDate}) resolveOnThisDayDates(
  DateTime today,
) {
  final local = today.toLocal();
  final prevYear = local.month == 1 ? local.year - 1 : local.year;
  final prevMonth = local.month == 1 ? 12 : local.month - 1;
  final daysInPrevMonth = DateTime(prevYear, prevMonth + 1, 0).day;
  final lastMonth = local.day <= daysInPrevMonth
      ? DateTime(prevYear, prevMonth, local.day)
      : null;

  final priorYear = local.year - 1;
  final daysInPriorYearMonth = DateTime(priorYear, local.month + 1, 0).day;
  final lastYear = local.day <= daysInPriorYearMonth
      ? DateTime(priorYear, local.month, local.day)
      : null;

  return (lastMonthDate: lastMonth, lastYearDate: lastYear);
}

typedef ActivityCursor = ({int occurredAtMicros, String eventId, int revision});

class ActivityTimelineChanged implements Exception {
  const ActivityTimelineChanged();
}

class ActivityEvent {
  const ActivityEvent({
    required this.eventId,
    required this.operationId,
    required this.entityId,
    required this.kind,
    required this.occurredAtMicros,
    required this.committedAtMicros,
    required this.title,
    required this.currentTitle,
    required this.todoVersion,
    required this.operationSource,
    required this.todoSource,
    this.categoryId,
    this.snapshotCategoryId,
    this.sourceMessageId,
    this.captureId,
    this.captureSource,
    this.hasRawTranscript = false,
    this.isRawTranscriptCleared = false,
    this.previousDueAtMicros,
    this.dueAtMicros,
    this.isUndone = false,
    this.undoneByOperationId,
    this.undoneAtMicros,
  });

  final String eventId;
  final String operationId;
  final String entityId;
  final ActivityEventKind kind;
  final int occurredAtMicros;
  final int committedAtMicros;
  final String title;
  final String currentTitle;
  final int todoVersion;
  final String operationSource;
  final String todoSource;
  final String? categoryId;
  final String? snapshotCategoryId;
  final String? sourceMessageId;
  final String? captureId;
  final String? captureSource;
  final bool hasRawTranscript;
  final bool isRawTranscriptCleared;
  final int? previousDueAtMicros;
  final int? dueAtMicros;
  final bool isUndone;
  final String? undoneByOperationId;
  final int? undoneAtMicros;

  String get displayTitle => currentTitle.isNotEmpty ? currentTitle : title;

  DateTime get occurredAt => DateTime.fromMicrosecondsSinceEpoch(
    occurredAtMicros,
    isUtc: true,
  ).toLocal();

  DateTime get committedAt => DateTime.fromMicrosecondsSinceEpoch(
    committedAtMicros,
    isUtc: true,
  ).toLocal();

  DateTime? get previousDueAt => previousDueAtMicros == null
      ? null
      : DateTime.fromMicrosecondsSinceEpoch(
          previousDueAtMicros!,
          isUtc: true,
        ).toLocal();

  DateTime? get dueAt => dueAtMicros == null
      ? null
      : DateTime.fromMicrosecondsSinceEpoch(
          dueAtMicros!,
          isUtc: true,
        ).toLocal();
}

class ActivityPage {
  ActivityPage({
    required List<ActivityEvent> items,
    required this.revision,
    this.next,
    this.fullTextSearchUsed = false,
  }) : items = List.unmodifiable(items);

  final List<ActivityEvent> items;
  final ActivityCursor? next;
  final int revision;
  final bool fullTextSearchUsed;
}

class ActivityPeriodSummary {
  const ActivityPeriodSummary({
    required this.created,
    required this.completed,
    required this.rescheduled,
    required this.cancelled,
  });

  final int created;
  final int completed;
  final int rescheduled;
  final int cancelled;

  int get total => created + completed + rescheduled + cancelled;
}

class OnThisDaySummary {
  OnThisDaySummary({
    required this.dismissed,
    this.lastMonthDate,
    this.lastYearDate,
    List<ActivityEvent> lastMonthEvents = const [],
    List<ActivityEvent> lastYearEvents = const [],
  }) : lastMonthEvents = List.unmodifiable(lastMonthEvents),
       lastYearEvents = List.unmodifiable(lastYearEvents);

  final bool dismissed;
  final DateTime? lastMonthDate;
  final DateTime? lastYearDate;
  final List<ActivityEvent> lastMonthEvents;
  final List<ActivityEvent> lastYearEvents;

  bool get hasVisibleMemories =>
      !dismissed && (lastMonthEvents.isNotEmpty || lastYearEvents.isNotEmpty);
}
