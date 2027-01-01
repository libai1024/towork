import 'package:towork/l10n/strings.dart';

import '../../../core/todo/todo_mutation_feedback.dart';

import 'package:flutter/material.dart';

import '../../../app/todo/async_todo_commands.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/widgets/app_day_calendar.dart';
import '../../../core/widgets/workspace_nav_bar.dart';
import '../../../domain/models/models.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import '../../../core/todo/todo_detail_sheet.dart';
import '../../../core/todo/todo_item.dart';
import '../view_models/schedule_overview.dart';

/// The same calendar and agenda stack on phones and sit side by side when their
/// actual parent offers enough width. Both layouts share task mutation paths.
class ScheduleAgenda extends ConsumerWidget {
  const ScheduleAgenda({
    super.key,
    required this.data,
    required this.weekOnly,
    required this.onWeekModeChanged,
    required this.onSelected,
    this.searching = false,
  });

  final ScheduleOverview data;
  final bool weekOnly;
  final ValueChanged<bool> onWeekModeChanged;
  final ValueChanged<DateTime> onSelected;
  final bool searching;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    ref.watch(categoryListProvider);
    final categories = ref.read(categoryListProvider.notifier);
    final model = ref.watch(asyncTodoCommandsProvider);
    final entries = <Object>[
      if (data.pending.isNotEmpty) ...[context.strings.task, ...data.pending],
      if (data.completed.isNotEmpty) ...[
        context.strings.completed,
        ...data.completed,
      ],
    ];

    Widget task(Todo todo) => TodoListItem(
      key: ValueKey('schedule-task-${todo.id}'),
      todo: todo,
      now: data.now,
      plainCategory: true,
      categoryLabel: categories.byId(todo.categoryId)?.name,
      onToggleDone: () => toggleTodoWithUndo(context, model, todo),
      onTap: () => showTodoDetailSheet(context, todo.id),
    );

    Widget entry(int index) {
      final value = entries[index];
      if (value is Todo) return task(value);
      final count = value == context.strings.task
          ? data.pending.length
          : data.completed.length;
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 3),
        child: Text(
          '$value $count',
          style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
        ),
      );
    }

    final labels = [context.strings.month, context.strings.week];
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final stacked =
        scale > 1.25 ||
        labels.any((label) => label.length > 2) ||
        MediaQuery.sizeOf(context).width < 350;
    final segment = WorkspaceSegmentedControl(
      labels: labels,
      selectedIndex: weekOnly ? 1 : 0,
      onChanged: (value) => onWeekModeChanged(value == 1),
    );
    final calendar = Padding(
      key: const ValueKey('schedule-calendar-pane'),
      // Keep all seven 44 dp day targets visible on a 320 dp phone.
      padding: EdgeInsets.symmetric(
        horizontal: ((MediaQuery.sizeOf(context).width - 7 * 44) / 2).clamp(
          0,
          16,
        ),
        vertical: 8,
      ),
      child: Column(
        children: [
          if (stacked) segment,
          AppDayCalendar(
            selected: data.day,
            now: data.now,
            weekOnly: weekOnly,
            dayCounts: data.dayCounts,
            onSelected: onSelected,
            onPageChanged: onSelected,
            headerTrailing: stacked
                ? null
                : SizedBox(width: 104, child: segment),
          ),
        ],
      ),
    );
    final heading = Padding(
      key: const ValueKey('schedule-agenda-heading'),
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              context.strings.formattedValueBuild5(
                data.day.month,
                data.day.day,
                context.strings.mtwtfss[data.day.weekday - 1],
              ),
              style: AppTextStyles.title3.copyWith(color: c.labelPrimary),
            ),
          ),
          Text(
            context.strings.itemsBuild(data.total),
            key: const ValueKey('schedule-count'),
            style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
          ),
        ],
      ),
    );
    final empty = Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
      child: Text(
        searching
            ? context.strings.noMatchingTasksBuild
            : context.strings.noTasksOnThisDay,
        style: AppTextStyles.body.copyWith(color: c.labelSecondary),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 760) {
          return Row(
            key: const ValueKey('schedule-split-layout'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: (constraints.maxWidth * .43).clamp(350.0, 440.0),
                child: SingleChildScrollView(child: calendar),
              ),
              VerticalDivider(width: 1, thickness: .5, color: c.separator),
              Expanded(
                child: CustomScrollView(
                  key: const ValueKey('schedule-agenda-list'),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
                      sliver: SliverToBoxAdapter(child: heading),
                    ),
                    if (entries.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: empty,
                        ),
                      ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 16, 24),
                      sliver: SliverList.builder(
                        itemCount: entries.length,
                        itemBuilder: (context, index) => entry(index),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        return CustomScrollView(
          key: const ValueKey('schedule-stacked-layout'),
          slivers: [
            SliverToBoxAdapter(child: calendar),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              sliver: SliverToBoxAdapter(child: heading),
            ),
            if (entries.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: empty,
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
              sliver: SliverList.builder(
                itemCount: entries.length,
                itemBuilder: (context, index) => entry(index),
              ),
            ),
          ],
        );
      },
    );
  }
}
