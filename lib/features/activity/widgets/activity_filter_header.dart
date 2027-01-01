import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/activity/activity_providers.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/workspace_nav_bar.dart';
import '../../../domain/models/category.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import 'activity_sheets.dart';

class ActivityTimelineFilterHeader extends StatelessWidget {
  const ActivityTimelineFilterHeader({
    super.key,
    required this.unit,
    required this.anchor,
    required this.now,
    required this.summary,
    required this.categorySelection,
    required this.kindFilter,
    required this.categories,
    required this.categoryNames,
    required this.onUnitChanged,
    required this.onPrevPeriod,
    required this.onNextPeriod,
    required this.onPickDate,
    required this.onJumpCurrent,
    required this.onCategoryChanged,
    required this.onKindChanged,
  });

  final ActivityPeriodUnit unit;
  final DateTime anchor;
  final DateTime now;
  final ActivityPeriodSummary summary;
  final String categorySelection;
  final ActivityEventKind? kindFilter;
  final List<Category> categories;
  final Map<String, String> categoryNames;
  final ValueChanged<ActivityPeriodUnit> onUnitChanged;
  final VoidCallback onPrevPeriod;
  final VoidCallback onNextPeriod;
  final VoidCallback onPickDate;
  final VoidCallback onJumpCurrent;
  final ValueChanged<String> onCategoryChanged;
  final ValueChanged<ActivityEventKind?> onKindChanged;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xxs,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WorkspaceSegmentedControl(
            labels: [
              s.activityTimelineUnitDay,
              s.activityTimelineUnitWeek,
              s.activityTimelineUnitMonth,
            ],
            selectedIndex: unit.index,
            onChanged: (index) {
              final nextUnit = ActivityPeriodUnit.values[index];
              if (nextUnit != unit) onUnitChanged(nextUnit);
            },
          ),
          const SizedBox(height: AppSpacing.xs),
          _buildPeriodRow(c, s),
          const SizedBox(height: AppSpacing.xs),
          _buildChipsRow(context, c, s),
        ],
      ),
    );
  }

  Widget _buildPeriodRow(AppColors c, AppLocalizations s) {
    final bounds = activityPeriodBounds(anchor, unit);
    final currentBounds = activityPeriodBounds(now, unit);
    final isCurrent = bounds.start == currentBounds.start;
    final label = switch (unit) {
      ActivityPeriodUnit.day => formatActivityIsoDate(bounds.start),
      ActivityPeriodUnit.week =>
        '${formatActivityIsoDate(bounds.start)} – '
            '${formatActivityIsoDate(bounds.end.subtract(const Duration(days: 1)))}',
      ActivityPeriodUnit.month => formatActivityIsoMonth(
        bounds.start.year,
        bounds.start.month,
      ),
    };

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppPressable(
              key: const ValueKey('activity-prev-period'),
              minSize: 48,
              semanticLabel: s.activityTimelinePreviousPeriod,
              borderRadius: AppRadii.brFull,
              onTap: onPrevPeriod,
              child: Icon(
                LucideIcons.chevronLeft,
                size: 20,
                color: c.labelPrimary,
              ),
            ),
            Flexible(
              child: AppPressable(
                key: const ValueKey('activity-choose-date'),
                minSize: 48,
                semanticLabel: '${s.activityTimelineChooseDate} $label',
                borderRadius: AppRadii.brMd,
                onTap: onPickDate,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 8,
                  ),
                  child: Text(
                    label,
                    style: AppTextStyles.title2.copyWith(
                      color: c.labelPrimary,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
            AppPressable(
              key: const ValueKey('activity-next-period'),
              minSize: 48,
              semanticLabel: s.activityTimelineNextPeriod,
              borderRadius: AppRadii.brFull,
              onTap: onNextPeriod,
              child: Icon(
                LucideIcons.chevronRight,
                size: 20,
                color: c.labelPrimary,
              ),
            ),
          ],
        ),
        if (!isCurrent)
          AppPressable(
            key: const ValueKey('activity-jump-current'),
            minSize: 36,
            borderRadius: AppRadii.brFull,
            onTap: onJumpCurrent,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: c.fill2,
                borderRadius: AppRadii.brFull,
              ),
              child: Text(
                s.activityTimelineBackToCurrent,
                style: AppTextStyles.caption.copyWith(color: c.labelPrimary),
              ),
            ),
          ),
        Text(
          s.activityTimelinePeriodCounts(summary.created, summary.completed),
          key: const ValueKey('activity-period-counts'),
          style: AppTextStyles.caption.copyWith(
            color: c.labelSecondary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _buildChipsRow(BuildContext context, AppColors c, AppLocalizations s) {
    final categoryLabel = switch (categorySelection) {
      activityCategoryAll => s.activityTimelineAllCategories,
      activityCategoryUncategorized => s.uncategorized,
      _ => categoryNames[categorySelection] ?? s.uncategorized,
    };
    final kinds = <(ActivityEventKind?, String, String)>[
      (null, s.allLabel, 'all'),
      (ActivityEventKind.created, s.activityTimelineKindCreated, 'created'),
      (
        ActivityEventKind.completed,
        s.activityTimelineKindCompleted,
        'completed',
      ),
      (
        ActivityEventKind.rescheduled,
        s.activityTimelineKindRescheduled,
        'rescheduled',
      ),
      (
        ActivityEventKind.cancelled,
        s.activityTimelineKindCancelled,
        'cancelled',
      ),
    ];

    Widget chip({
      required Key key,
      required String label,
      required bool active,
      required VoidCallback onTap,
      IconData? trailingIcon,
    }) => Semantics(
      selected: active,
      child: AppPressable(
        key: key,
        minSize: 38,
        borderRadius: AppRadii.brFull,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: active ? c.brand : c.bgTertiary,
            borderRadius: AppRadii.brFull,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: AppTextStyles.footnote.copyWith(
                  color: active ? c.onBrand : c.labelSecondary,
                  fontWeight: active ? FontWeight.w500 : FontWeight.w400,
                ),
              ),
              if (trailingIcon != null) ...[
                const SizedBox(width: 4),
                Icon(
                  trailingIcon,
                  size: 14,
                  color: active ? c.onBrand : c.labelSecondary,
                ),
              ],
            ],
          ),
        ),
      ),
    );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          chip(
            key: const ValueKey('activity-category-filter-btn'),
            label: categoryLabel,
            active: categorySelection != activityCategoryAll,
            trailingIcon: LucideIcons.chevronDown,
            onTap: () async {
              final next = await showActivityCategorySheet(
                context,
                categories: categories,
                selected: categorySelection,
              );
              if (next != null && next != categorySelection) {
                onCategoryChanged(next);
              }
            },
          ),
          for (final (kind, label, tag) in kinds) ...[
            const SizedBox(width: 6),
            chip(
              key: ValueKey('activity-kind-filter-$tag'),
              label: label,
              active: kindFilter == kind,
              onTap: () {
                if (kindFilter != kind) onKindChanged(kind);
              },
            ),
          ],
        ],
      ),
    );
  }
}
