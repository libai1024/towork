import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/routines_provider.dart';
import '../../../core/todo/todo_detail_sheet.dart';
import '../../../core/todo/todo_utils.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/workspace_actions.dart';
import '../../../domain/recurrence/recurrence_schedule.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import 'routine_sheets.dart';

class RoutineCard extends ConsumerWidget {
  const RoutineCard({
    super.key,
    required this.item,
    required this.existingGroups,
  });

  final RoutineSeriesItem item;
  final List<String> existingGroups;

  static String formatShortDate(DateTime instant, String timezone) {
    final wall = RecurrenceTimeZones.civil(instant, timezone);
    return '${wall.year}/${twoDigits(wall.month)}/${twoDigits(wall.day)}';
  }

  static String formatPeriodMonthDay(RoutinePeriodEntry entry) {
    final wall = RecurrenceTimeZones.civil(entry.dueAt, entry.timezone);
    return '${wall.month}/${twoDigits(wall.day)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final s = context.strings;
    final commands = ref.read(routineCommandsProvider);
    final overdue =
        !item.isPaused &&
        item.recentPeriods.any(
          (period) =>
              period.occurrenceIndex == item.actionIndex &&
              period.status == RoutinePeriodStatus.overdue,
        );
    final nextText = item.isPaused
        ? (item.pausedUntilDate == null
              ? s.routinePausedBadge
              : s.routinePausedUntilDate(
                  formatShortDate(item.pausedUntilDate!, item.timezone),
                ))
        : (item.nextDueAt == null
              ? s.noUpcomingDatesTheEndConditionHas
              : overdue
              ? '${s.routinePeriodOverdue}  ${formatShortDate(item.nextDueAt!, item.timezone)}'
              : s.routineNextDue(
                  formatShortDate(item.nextDueAt!, item.timezone),
                ));
    final catchUpShort = item.config.catchUp == RoutineCatchUp.latest
        ? s.routineCatchUpShortLatest
        : s.routineCatchUpShortAll;
    final leadLabel = s.routineLeadDaysValue(item.config.leadDays);

    return Container(
      key: ValueKey('routine-card-${item.seriesId}'),
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, 8, AppSpacing.md, 8),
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
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      item.title,
                      style: AppTextStyles.subhead.copyWith(
                        color: c.labelPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (item.isPaused)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.fill2,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          s.routinePausedBadge,
                          style: AppTextStyles.caption.copyWith(
                            color: c.labelSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('routine-edit-${item.seriesId}'),
                tooltip: '${s.edit} ${item.title}',
                icon: Icon(
                  LucideIcons.ellipsis,
                  size: 20,
                  color: c.labelSecondary,
                ),
                onPressed: () =>
                    showRoutineEditMenu(context, ref, item, existingGroups),
              ),
            ],
          ),
          if (!item.isPaused || item.pausedUntilDate != null) ...[
            const SizedBox(height: 4),
            Text(
              nextText,
              style: AppTextStyles.callout.copyWith(
                color: overdue
                    ? c.overdueForeground
                    : item.isPaused
                    ? c.labelSecondary
                    : c.labelPrimary,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 2,
            children: [
              Text(
                repeatLabelOf(item.rule),
                style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
              ),
              if (item.categoryName != null)
                Text(
                  item.categoryName!,
                  style: AppTextStyles.caption.copyWith(
                    color: c.labelSecondary,
                  ),
                ),
              Text(
                '$catchUpShort  $leadLabel',
                style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (item.isPaused)
                Semantics(
                  button: true,
                  label: '${s.routineResumeAction} ${item.title}',
                  child: AppButton(
                    key: ValueKey('routine-resume-${item.seriesId}'),
                    maxLabelLines: null,
                    label: s.routineResumeAction,
                    type: AppButtonType.primary,
                    onPressed: commands == null
                        ? null
                        : () async {
                            final change = await workspaceUi(
                              context,
                              () => commands.resume(item.seriesId),
                            );
                            if (change != null && context.mounted) {
                              showRoutineUndoToast(
                                context,
                                change,
                                context.strings.routineResumedToast,
                              );
                            }
                          },
                  ),
                )
              else ...[
                Semantics(
                  button: true,
                  label: '${s.routineSkipAction} ${item.title}',
                  child: AppButton(
                    key: ValueKey('routine-skip-${item.seriesId}'),
                    maxLabelLines: null,
                    label: s.routineSkipAction,
                    type: AppButtonType.secondary,
                    onPressed: commands == null
                        ? null
                        : () async {
                            final label = item.nextDueAt == null
                                ? '#${item.actionIndex + 1}'
                                : formatShortDate(
                                    item.nextDueAt!,
                                    item.timezone,
                                  );
                            final change = await workspaceUi(
                              context,
                              () => commands.skip(
                                item.seriesId,
                                occurrenceIndex: item.actionIndex,
                              ),
                            );
                            if (change != null && context.mounted) {
                              showRoutineUndoToast(
                                context,
                                change,
                                context.strings.routineSkippedToast(label),
                              );
                            }
                          },
                  ),
                ),
                Semantics(
                  button: true,
                  label: '${s.routinePauseAction} ${item.title}',
                  child: AppButton(
                    key: ValueKey('routine-pause-${item.seriesId}'),
                    maxLabelLines: null,
                    label: s.routinePauseAction,
                    type: AppButtonType.secondary,
                    onPressed: () => showRoutinePauseSheet(context, ref, item),
                  ),
                ),
              ],
            ],
          ),
          if (item.recentPeriods.isNotEmpty) ...[
            Divider(color: c.separator, height: 17, thickness: .5),
            _PeriodHistory(
              key: ValueKey(item.seriesId),
              entries: item.recentPeriods,
            ),
          ],
        ],
      ),
    );
  }
}

class _PeriodHistory extends StatefulWidget {
  const _PeriodHistory({super.key, required this.entries});
  final List<RoutinePeriodEntry> entries;
  @override
  State<_PeriodHistory> createState() => _PeriodHistoryState();
}

class _PeriodHistoryState extends State<_PeriodHistory> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: expanded,
          child: AppPressable(
            minSize: 48,
            onTap: () => setState(() => expanded = !expanded),
            behavior: HitTestBehavior.opaque,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    context.strings.routineRecentSixLabel,
                    style: AppTextStyles.footnote.copyWith(
                      color: c.labelSecondary,
                    ),
                  ),
                ),
                Icon(
                  expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  color: c.labelSecondary,
                  size: 17,
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final period in widget.entries) _PeriodPill(period: period),
            ],
          ),
      ],
    );
  }
}

class _PeriodPill extends StatelessWidget {
  const _PeriodPill({required this.period});

  final RoutinePeriodEntry period;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    final dateText = RoutineCard.formatPeriodMonthDay(period);
    final (statusText, IconData icon, Color fg) = switch (period.status) {
      RoutinePeriodStatus.done => (
        s.routinePeriodDone,
        LucideIcons.check,
        c.labelPrimary,
      ),
      RoutinePeriodStatus.paused => (
        s.routinePeriodPaused,
        LucideIcons.pause,
        c.labelTertiary,
      ),
      RoutinePeriodStatus.skippedManual => (
        s.routinePeriodSkipped,
        LucideIcons.skipForward,
        c.labelTertiary,
      ),
      RoutinePeriodStatus.skippedCatchUp => (
        s.routinePeriodSkippedCatchUp,
        LucideIcons.skipForward,
        c.labelTertiary,
      ),
      RoutinePeriodStatus.cancelled => (
        s.canceled,
        LucideIcons.ban,
        c.labelTertiary,
      ),
      RoutinePeriodStatus.overdue => (
        s.routinePeriodOverdue,
        LucideIcons.clockAlert,
        c.overdueForeground,
      ),
      RoutinePeriodStatus.upcoming => (
        s.routinePeriodUpcoming,
        LucideIcons.calendar,
        c.labelSecondary,
      ),
    };

    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(color: c.fill1, borderRadius: AppRadii.brXl),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              '$dateText $statusText',
              style: AppTextStyles.caption.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );

    if (period.todoId == null) {
      return Semantics(
        label: '$dateText $statusText',
        child: ExcludeSemantics(child: pill),
      );
    }
    return AppPressable(
      semanticLabel: '$dateText $statusText',
      borderRadius: AppRadii.brXl,
      onTap: () => showTodoDetailSheet(context, period.todoId!),
      child: ExcludeSemantics(child: pill),
    );
  }
}
