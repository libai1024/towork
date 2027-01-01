import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/activity/activity_providers.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import 'activity_event_tile.dart';
import 'on_this_day_card.dart';

class ActivityTimelineEventList extends StatelessWidget {
  const ActivityTimelineEventList({
    super.key,
    required this.events,
    required this.onThisDay,
    required this.showOnThisDay,
    required this.hasActiveFilters,
    required this.loading,
    required this.hasMore,
    required this.error,
    required this.categoryNames,
    required this.onRefresh,
    required this.onLoadMore,
    required this.onClearFilters,
    required this.onOpenEventTodo,
    required this.onInspectEventSource,
    required this.onJumpToDate,
    required this.onDismissOnThisDay,
  });

  final List<ActivityEvent> events;
  final OnThisDaySummary? onThisDay;
  final bool showOnThisDay;
  final bool hasActiveFilters;
  final bool loading;
  final bool hasMore;
  final Object? error;
  final Map<String, String> categoryNames;
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;
  final VoidCallback onClearFilters;
  final ValueChanged<ActivityEvent> onOpenEventTodo;
  final ValueChanged<ActivityEvent> onInspectEventSource;
  final ValueChanged<DateTime> onJumpToDate;
  final VoidCallback onDismissOnThisDay;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;

    if (events.isEmpty && !showOnThisDay) {
      if (loading) {
        return const Center(child: CircularProgressIndicator.adaptive());
      }
      if (error != null) {
        return AppEmptyState(
          icon: LucideIcons.cloudOff,
          title: error is ActivityTimelineChanged
              ? s.activityTimelineUpdatedNotice
              : s.activityTimelineLoadFailed,
          actionLabel: s.retry,
          onAction: onRefresh,
        );
      }
      return AppEmptyState(
        icon: hasActiveFilters ? LucideIcons.search : LucideIcons.clock3,
        title: hasActiveFilters
            ? s.activityTimelineEmptyFiltered
            : s.activityTimelineEmptyPeriod,
        actionLabel: hasActiveFilters ? s.clearFilters : null,
        onAction: hasActiveFilters ? onClearFilters : null,
      );
    }

    final rows = <Object>[if (showOnThisDay && onThisDay != null) onThisDay!];
    String? currentDay;
    for (final event in events) {
      final day = formatActivityIsoDate(event.occurredAt);
      if (day != currentDay) {
        currentDay = day;
        rows.add(day);
      }
      rows.add(event);
    }

    return RefreshIndicator(
      color: c.brand,
      backgroundColor: c.bgPrimary,
      onRefresh: onRefresh,
      child: ListView.builder(
        key: const ValueKey('activity-timeline-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.md,
        ),
        itemCount: rows.length + 1,
        itemBuilder: (context, index) {
          if (index == rows.length) {
            return _buildFooter(c, s);
          }
          final item = rows[index];
          if (item is OnThisDaySummary) {
            return OnThisDayCard(
              summary: item,
              onOpenEvent: onOpenEventTodo,
              onJumpToDate: onJumpToDate,
              onDismiss: onDismissOnThisDay,
            );
          }
          if (item is String) {
            return Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 8),
              child: Semantics(
                header: true,
                child: Text(
                  item,
                  style: AppTextStyles.footnote.copyWith(
                    color: c.labelTertiary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            );
          }
          final ev = item as ActivityEvent;
          final catName = ev.categoryId == null
              ? s.uncategorized
              : (categoryNames[ev.categoryId!] ?? s.uncategorized);
          return ActivityEventTile(
            event: ev,
            categoryName: catName,
            onOpenTodo: () => onOpenEventTodo(ev),
            onInspectSource: () => onInspectEventSource(ev),
          );
        },
      ),
    );
  }

  Widget _buildFooter(AppColors c, AppLocalizations s) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator.adaptive()),
      );
    }
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            Text(
              error is ActivityTimelineChanged
                  ? s.activityTimelineUpdatedNotice
                  : s.activityTimelineLoadFailed,
              style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
            ),
            AppButton(
              label: s.retry,
              type: AppButtonType.ghost,
              onPressed: onRefresh,
            ),
          ],
        ),
      );
    }
    if (events.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(
            hasActiveFilters
                ? s.activityTimelineEmptyFiltered
                : s.activityTimelineEmptyPeriod,
            style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
          ),
        ),
      );
    }
    if (!hasMore) return const SizedBox.shrink();
    return Center(
      child: AppButton(
        key: const ValueKey('activity-load-more-btn'),
        label: s.loadMore,
        type: AppButtonType.ghost,
        onPressed: onLoadMore,
      ),
    );
  }
}
