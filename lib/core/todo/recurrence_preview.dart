import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';

import '../../domain/recurrence/recurrence_rule.dart';
import '../../domain/recurrence/recurrence_schedule.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';

/// Uses the same calendar engine that materialization and reminders consume.
/// When [includeAnchor] is true (creation & Agent confirmation cards), displays
/// the first three scheduled dates starting at [anchor]; otherwise displays
/// [anchor] as the current occurrence plus the next three dates after it.
class RecurrencePreview extends StatelessWidget {
  const RecurrencePreview({
    super.key,
    required this.rule,
    required this.anchor,
    required this.timezone,
    this.includeAnchor = false,
  });

  final String rule;
  final DateTime? anchor;
  final String timezone;
  final bool includeAnchor;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final style = AppTextStyles.footnote.copyWith(color: c.labelSecondary);
    final due = anchor;
    if (due == null) {
      return Text(context.strings.setADueTimeToPreviewUpcoming, style: style);
    }
    try {
      final schedule = RecurrenceSchedule(
        rule: RecurrenceRule.parse(rule),
        anchor: due,
        timezone: timezone,
      );
      String format(DateTime instant) {
        final wall = RecurrenceTimeZones.civil(instant, timezone);
        String two(int n) => n.toString().padLeft(2, '0');
        return '${wall.year}/${two(wall.month)}/${two(wall.day)} '
            '${two(wall.hour)}:${two(wall.minute)}';
      }

      if (includeAnchor) {
        final firstThree = schedule.occurrences(limit: 3);
        final fallback = schedule.usesWorkdayFallback(firstThree);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              firstThree.isEmpty
                  ? context.strings.noUpcomingDatesTheEndConditionHas
                  : context.strings.routineNextThreeDates,
              style: style,
            ),
            for (final occurrence in firstThree)
              Text(format(occurrence.dueAt), style: style),
            if (fallback) ...[
              const SizedBox(height: 4),
              Text(
                context.strings.routineWorkdayFallbackNotice,
                style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
              ),
            ],
          ],
        );
      }

      final allFour = schedule.occurrences(limit: 4);
      final next = schedule.occurrences(after: due, limit: 3);
      final fallback = schedule.usesWorkdayFallback([...allFour, ...next]);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.strings.thisOccurrenceBuild(format(due)), style: style),
          const SizedBox(height: 4),
          Text(
            next.isEmpty
                ? context.strings.noUpcomingDatesTheEndConditionHas
                : context.strings.upcomingDates,
            style: style,
          ),
          for (final occurrence in next)
            Text(format(occurrence.dueAt), style: style),
          if (fallback) ...[
            const SizedBox(height: 4),
            Text(
              context.strings.routineWorkdayFallbackNotice,
              style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
            ),
          ],
        ],
      );
    } on RecurrenceCoverageException catch (error) {
      return Text(
        context.strings.timeZoneDataIsAvailableThroughShorten(error.lastYear),
        style: style,
      );
    } on FormatException {
      return Text(
        context.strings.previewUnavailableForThisRuleOrTime,
        style: style,
      );
    } on StateError {
      return Text(context.strings.dateRangeIsTooLargeShortenThe, style: style);
    }
  }
}
