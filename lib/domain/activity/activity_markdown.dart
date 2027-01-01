import 'activity_models.dart';

class ActivityMarkdownLabels {
  const ActivityMarkdownLabels({
    required this.heading,
    required this.rangeLine,
    required this.summaryLine,
    required this.emptyText,
    required this.uncategorized,
    required this.kindCreated,
    required this.kindCompleted,
    required this.kindRescheduled,
    required this.kindCancelled,
    required this.dueFormatter,
    required this.dueCleared,
  });

  final String Function(String month) heading;
  final String Function(String range) rangeLine;
  final String Function(
    int total,
    int created,
    int completed,
    int rescheduled,
    int cancelled,
  )
  summaryLine;
  final String emptyText;
  final String uncategorized;
  final String kindCreated;
  final String kindCompleted;
  final String kindRescheduled;
  final String kindCancelled;
  final String Function(String due) dueFormatter;
  final String dueCleared;

  String labelFor(ActivityEventKind kind) => switch (kind) {
    ActivityEventKind.created => kindCreated,
    ActivityEventKind.completed => kindCompleted,
    ActivityEventKind.rescheduled => kindRescheduled,
    ActivityEventKind.cancelled => kindCancelled,
  };
}

/// Escapes inline Markdown control characters and collapses line breaks so
/// arbitrary user titles or category names cannot corrupt exported structure.
String escapeActivityMarkdownText(String raw) {
  final singleLine = raw.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
  final buffer = StringBuffer();
  for (final rune in singleLine.runes) {
    final ch = String.fromCharCode(rune);
    if (r'\`*_{}[]()#+!|<>~'.contains(ch)) {
      buffer.write('\\');
    }
    buffer.write(ch);
  }
  return buffer.toString();
}

String _two(int n) => n.toString().padLeft(2, '0');

String formatActivityIsoDate(DateTime date) {
  final d = date.toLocal();
  return '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';
}

String formatActivityIsoMonth(int year, int month) =>
    '${year.toString().padLeft(4, '0')}-${_two(month)}';

String formatActivityLocalTime(DateTime instant) {
  final d = instant.toLocal();
  return '${_two(d.hour)}:${_two(d.minute)}';
}

String formatActivityLocalDateTime(DateTime instant) {
  final d = instant.toLocal();
  return '${formatActivityIsoDate(d)} ${formatActivityLocalTime(d)}';
}

/// Builds a deterministic monthly Markdown log from visible active events.
/// Excludes undone events and raw transcripts by design, and never touches
/// finalized period reports.
String buildActivityMonthlyMarkdown({
  required int year,
  required int month,
  required Iterable<ActivityEvent> events,
  required Map<String, String> categoryNames,
  required ActivityMarkdownLabels labels,
}) {
  final monthStart = DateTime(year, month);
  final nextMonthStart = DateTime(year, month + 1);
  final lastDay = DateTime(year, month + 1, 0);
  final startUs = monthStart.toUtc().microsecondsSinceEpoch;
  final endUs = nextMonthStart.toUtc().microsecondsSinceEpoch;

  final active =
      [
        for (final e in events)
          if (!e.isUndone &&
              e.occurredAtMicros >= startUs &&
              e.occurredAtMicros < endUs)
            e,
      ]..sort((a, b) {
        final cmp = b.occurredAtMicros.compareTo(a.occurredAtMicros);
        return cmp != 0 ? cmp : b.eventId.compareTo(a.eventId);
      });

  var created = 0;
  var completed = 0;
  var rescheduled = 0;
  var cancelled = 0;
  final byDay = <String, List<ActivityEvent>>{};

  for (final event in active) {
    switch (event.kind) {
      case ActivityEventKind.created:
        created++;
      case ActivityEventKind.completed:
        completed++;
      case ActivityEventKind.rescheduled:
        rescheduled++;
      case ActivityEventKind.cancelled:
        cancelled++;
    }
    final dayKey = formatActivityIsoDate(event.occurredAt);
    (byDay[dayKey] ??= <ActivityEvent>[]).add(event);
  }

  final monthLabel = formatActivityIsoMonth(year, month);
  final rangeLabel =
      '${formatActivityIsoDate(monthStart)} – ${formatActivityIsoDate(lastDay)}';

  final out = StringBuffer()
    ..writeln('# ${labels.heading(monthLabel)}')
    ..writeln()
    ..writeln('- ${labels.rangeLine(rangeLabel)}')
    ..writeln(
      '- ${labels.summaryLine(active.length, created, completed, rescheduled, cancelled)}',
    );

  if (active.isEmpty) {
    out
      ..writeln()
      ..writeln(labels.emptyText);
    return out.toString();
  }

  for (final entry in byDay.entries) {
    out
      ..writeln()
      ..writeln('## ${entry.key}')
      ..writeln();
    for (final event in entry.value) {
      final hhmm = formatActivityLocalTime(event.occurredAt);
      final kindText = labels.labelFor(event.kind);
      final safeTitle = escapeActivityMarkdownText(event.displayTitle);
      final catId = event.categoryId;
      final rawCat = catId == null
          ? labels.uncategorized
          : (categoryNames[catId] ?? labels.uncategorized);
      final safeCat = escapeActivityMarkdownText(rawCat);
      final metaParts = <String>[safeCat];
      if (event.kind == ActivityEventKind.rescheduled) {
        final due = event.dueAt;
        metaParts.add(
          due == null
              ? labels.dueCleared
              : labels.dueFormatter(formatActivityLocalDateTime(due)),
        );
      }
      out.writeln('- $hhmm [$kindText] $safeTitle (${metaParts.join(', ')})');
    }
  }
  return out.toString();
}
