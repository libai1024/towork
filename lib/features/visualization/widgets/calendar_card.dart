import 'dart:math' as math;

import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../app/todo/async_todo_commands.dart';
import '../../../core/todo/recurrence_action_sheet.dart';
import '../../../core/todo/todo_mutation_feedback.dart';
import '../../../domain/local_calendar.dart' show localTimeOnDay;
import '../../../app/providers.dart';
import '../../../app/workspace_clock.dart';
import '../../../core/workspace_actions.dart';
import '../../../domain/models/models.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import '../viz_stats.dart';
import 'viz_card.dart';
import 'viz_day_sheet.dart';

part 'calendar_grid.dart';

/// D2 日历（05 文档 §3.3）：月视图，Todo 按截止日分布，
/// 点日期出当日明细，长按 Todo 条拖拽改期（Toast 可撤销）。
class CalendarCard extends ConsumerStatefulWidget {
  const CalendarCard({
    super.key,
    required this.todos,
    required this.categories,
  });

  /// 已按全局过滤条过滤后的 Todo。
  final List<Todo> todos;
  final List<Category> categories;

  @override
  ConsumerState<CalendarCard> createState() => _CalendarCardState();
}

class _CalendarCardState extends ConsumerState<CalendarCard> {
  static int _pageOf(DateTime instant) {
    final d = instant.toLocal();
    return d.year * 12 + d.month - 1;
  }

  static DateTime _monthOf(int page) => DateTime(page ~/ 12, page % 12 + 1);

  late int _page = _pageOf(ref.read(workspaceNowProvider)());
  late final PageController _pageController = PageController(
    initialPage: _page,
    keepPage: false,
  );

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _navigate(int page) {
    if (!_pageController.hasClients || page < 0) return;
    if (MediaQuery.disableAnimationsOf(context) || (page - _page).abs() > 2) {
      _pageController.jumpToPage(page);
    } else {
      _pageController.animateToPage(
        page,
        duration: AppMotion.tabSwitch,
        curve: Curves.easeOut,
      );
    }
  }

  void _openDay(DateTime day, List<Todo> displayed) {
    final ids = {for (final todo in displayed) todo.id};
    HapticFeedback.lightImpact();
    AppSheet.show<void>(
      context,
      child: VizDaySheet(
        title: context.strings.formattedValueOpenday(
          day.month,
          day.day,
          weekdayLabel(day),
        ),
        filter: (t) =>
            ids.contains(t.id) &&
            t.status != TodoStatus.cancelled &&
            t.dueAt != null &&
            sameDay(t.dueAt!, day),
      ),
    );
  }

  Future<void> _reschedule(Todo todo, DateTime day) async {
    final old = todo.dueAt;
    if (old == null ||
        sameDay(old, day) ||
        todo.status == TodoStatus.cancelled) {
      return;
    }
    final newDue = localTimeOnDay(old, day);
    if (todo.seriesId != null) {
      await saveTodoEdit(context, ref, todo, todo.rescheduled(newDue));
      return;
    }
    final change = await workspaceUi(
      context,
      () => ref.read(asyncTodoCommandsProvider).editSelection([
        todo,
      ], TodoFieldEdit.reschedule(newDue)),
    );
    if (!mounted || change == null) return;
    HapticFeedback.mediumImpact();

    // 冲突轻提示：当天高优先级 ≥ 3 件时追加说明
    final highOnDay = ref
        .read(todoListProvider)
        .where(
          (t) =>
              t.id != todo.id &&
              t.dueAt != null &&
              sameDay(t.dueAt!, day) &&
              (t.priority == TodoPriority.high ||
                  t.priority == TodoPriority.urgent) &&
              t.isActive,
        )
        .length;
    final suffix = highOnDay >= 3
        ? context.strings.alreadyHighPriorityItemsThatDay(highOnDay)
        : '';
    showTodoMutation(
      context,
      change,
      context.strings.movedToReschedule(day.month, day.day, suffix),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final now = ref.watch(workspaceClockProvider).now.toLocal();
    // Stay on the current month across midnight, but don't move a calendar
    // that the user deliberately paged to another month.
    ref.listen(workspaceClockProvider.select((time) => _pageOf(time.now)), (
      previous,
      next,
    ) {
      if (_page == previous && _pageController.hasClients) {
        _pageController.jumpToPage(next);
      }
    });
    final month = _monthOf(_page);
    final todayPage = _pageOf(now);
    final byDay = calendarEntries(widget.todos);
    final colors = {
      for (final category in widget.categories) category.id: category.color,
    };
    List<Todo> entries(DateTime day) => byDay[day] ?? const [];
    final monthHasTodos = byDay.keys.any((day) => _pageOf(day) == _page);

    return VizCard(
      title: context.strings.formattedValueBuild2(month.year, month.month),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppPressable(
            onTap: () => _navigate(_page - 1),
            behavior: HitTestBehavior.translucent,
            semanticLabel: context.strings.previousMonthBuild,
            child: Icon(
              LucideIcons.chevronLeft,
              size: 20,
              color: c.labelSecondary,
            ),
          ),
          AppPressable(
            onTap: _page == todayPage ? null : () => _navigate(todayPage),
            behavior: HitTestBehavior.translucent,
            semanticLabel: context.strings.backToToday,
            child: ExcludeSemantics(
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  context.strings.today,
                  style: AppTextStyles.footnote.copyWith(color: c.brand),
                ),
              ),
            ),
          ),
          AppPressable(
            onTap: () => _navigate(_page + 1),
            behavior: HitTestBehavior.translucent,
            semanticLabel: context.strings.nextMonthBuild,
            child: Icon(
              LucideIcons.chevronRight,
              size: 20,
              color: c.labelSecondary,
            ),
          ),
        ],
      ),
      child: Column(
        children: [
          // 星期头
          Row(
            children: [
              for (final label in weekdayLabels)
                Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: AppTextStyles.caption.copyWith(
                        color: c.labelTertiary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, box) {
              final layout = _CalendarLayout(
                box.maxWidth / 7,
                MediaQuery.textScalerOf(context),
              );
              return SizedBox(
                height: layout.height * 6,
                child: PageView.builder(
                  controller: _pageController,
                  onPageChanged: (page) => setState(() => _page = page),
                  itemBuilder: (context, page) => _MonthGrid(
                    month: _monthOf(page),
                    now: now,
                    layout: layout,
                    todosOn: entries,
                    colorOf: (id) => colors[id] ?? c.fill4,
                    onTapDay: (day) => _openDay(day, entries(day)),
                    onAccept: _reschedule,
                  ),
                ),
              );
            },
          ),
          if (!monthHasTodos) ...[
            const SizedBox(height: 8),
            Text(
              context.strings.noTasksThisMonth,
              style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
            ),
          ],
        ],
      ),
    );
  }
}
