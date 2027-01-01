import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/activity/activity_providers.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';

class OnThisDayCard extends StatelessWidget {
  const OnThisDayCard({
    super.key,
    required this.summary,
    required this.onOpenEvent,
    required this.onJumpToDate,
    required this.onDismiss,
  });

  final OnThisDaySummary summary;
  final ValueChanged<ActivityEvent> onOpenEvent;
  final ValueChanged<DateTime> onJumpToDate;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    if (!summary.hasVisibleMemories) return const SizedBox.shrink();
    final c = AppColors.of(context);
    final s = context.strings;
    return Container(
      key: const ValueKey('activity-on-this-day-card'),
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: c.bgPrimary,
        borderRadius: AppRadii.brPanel,
        border: Border.all(color: c.separator, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.sparkles, size: 16, color: c.accentText),
              const SizedBox(width: 6),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    s.activityTimelineOnThisDayTitle,
                    style: AppTextStyles.body.copyWith(
                      color: c.labelPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              AppPressable(
                key: const ValueKey('activity-dismiss-on-this-day'),
                minSize: 44,
                semanticLabel: s.activityTimelineDismissForever,
                borderRadius: AppRadii.brFull,
                onTap: onDismiss,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Text(
                    s.activityTimelineDismissForever,
                    style: AppTextStyles.caption.copyWith(
                      color: c.labelSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (summary.lastMonthDate != null &&
              summary.lastMonthEvents.isNotEmpty)
            _buildSection(
              context,
              c,
              sectionKey: 'last-month',
              heading: s.activityTimelineLastMonthToday,
              date: summary.lastMonthDate!,
              events: summary.lastMonthEvents,
            ),
          if (summary.lastYearDate != null && summary.lastYearEvents.isNotEmpty)
            _buildSection(
              context,
              c,
              sectionKey: 'last-year',
              heading: s.activityTimelineLastYearToday,
              date: summary.lastYearDate!,
              events: summary.lastYearEvents,
            ),
        ],
      ),
    );
  }

  Widget _buildSection(
    BuildContext context,
    AppColors c, {
    required String sectionKey,
    required String heading,
    required DateTime date,
    required List<ActivityEvent> events,
  }) {
    final s = context.strings;
    final dateText = formatActivityIsoDate(date);
    return Padding(
      key: ValueKey('activity-on-this-day-$sectionKey'),
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppPressable(
            key: ValueKey('on-this-day-date-$sectionKey'),
            minSize: 44,
            borderRadius: AppRadii.brXl,
            semanticLabel: '$heading $dateText',
            onTap: () => onJumpToDate(date),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      '$heading  $dateText',
                      style: AppTextStyles.caption.copyWith(
                        color: c.labelSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 14,
                    color: c.labelTertiary,
                  ),
                ],
              ),
            ),
          ),
          for (final event in events.take(3))
            AppPressable(
              key: ValueKey('on-this-day-event-${event.eventId}'),
              minSize: 44,
              borderRadius: AppRadii.brMd,
              onTap: () => onOpenEvent(event),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(
                  children: [
                    Text(
                      _kindLabel(s, event.kind),
                      style: AppTextStyles.caption.copyWith(
                        color: c.labelSecondary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        event.displayTitle,
                        style: AppTextStyles.footnote.copyWith(
                          color: c.labelPrimary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _kindLabel(AppLocalizations s, ActivityEventKind kind) =>
      switch (kind) {
        ActivityEventKind.created => s.activityTimelineKindCreated,
        ActivityEventKind.completed => s.activityTimelineKindCompleted,
        ActivityEventKind.rescheduled => s.activityTimelineKindRescheduled,
        ActivityEventKind.cancelled => s.activityTimelineKindCancelled,
      };
}
