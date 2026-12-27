part of 'calendar_card.dart';

/// The pager and its rows share the actual card width and scaled type sizes.
/// Budget room for both draggable tasks and the remaining count on any day.
class _CalendarLayout {
  _CalendarLayout(this.width, TextScaler scaler)
    : dateSize = math.min(
        math.max(0, width - 8),
        math.max(24, scaler.scale(13) + 8),
      ),
      chipHeight = math.max(16, scaler.scale(12).ceilToDouble() + 4),
      countHeight = scaler.scale(12).ceilToDouble() + 2;

  final double width, dateSize, chipHeight, countHeight;

  double get height => math
      .max(
        math.min(width * 1.1, 108.0),
        8 + dateSize + 2 + 2 * (chipHeight + 2) + countHeight,
      )
      .ceilToDouble();
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.now,
    required this.layout,
    required this.todosOn,
    required this.colorOf,
    required this.onTapDay,
    required this.onAccept,
  });

  final DateTime month;
  final DateTime now;
  final _CalendarLayout layout;
  final List<Todo> Function(DateTime day) todosOn;
  final Color Function(String? categoryId) colorOf;
  final ValueChanged<DateTime> onTapDay;
  final void Function(Todo todo, DateTime day) onAccept;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final first = DateTime(month.year, month.month, 1);
    final start = mondayOf(first);
    final dates = List.generate(42, (i) => dayOnly(start, offset: i));
    final today = dayOnly(now);

    return Column(
      children: [
        for (var row = 0; row < 6; row++)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var col = 0; col < 7; col++)
                Expanded(
                  child: _DayCell(
                    date: dates[row * 7 + col],
                    month: month,
                    today: today,
                    now: now,
                    layout: layout,
                    todos: todosOn(dates[row * 7 + col]),
                    colors: c,
                    colorOf: colorOf,
                    onTap: onTapDay,
                    onAccept: onAccept,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.month,
    required this.today,
    required this.now,
    required this.layout,
    required this.todos,
    required this.colors,
    required this.colorOf,
    required this.onTap,
    required this.onAccept,
  });

  final DateTime date;
  final DateTime month;
  final DateTime today;
  final DateTime now;
  final _CalendarLayout layout;
  final List<Todo> todos;
  final AppColors colors;
  final Color Function(String? categoryId) colorOf;
  final ValueChanged<DateTime> onTap;
  final void Function(Todo todo, DateTime day) onAccept;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final inMonth = date.month == month.month;
    final isToday = sameDay(date, today);
    final hasOverdue = todos.any(
      (t) => t.isOverdue(now) && !sameDay(date, today),
    );
    final visible = todos.take(2).toList();
    final overflow = todos.length - visible.length;

    final dateColor = isToday
        ? c.onBrand
        : hasOverdue
        ? c.overdueForeground
        : inMonth
        ? c.labelPrimary
        : c.labelQuaternary;

    return DragTarget<Todo>(
      key: ValueKey(date),
      onWillAcceptWithDetails: (details) {
        final due = details.data.dueAt;
        return due != null && !sameDay(due, date);
      },
      onAcceptWithDetails: (details) => onAccept(details.data, date),
      builder: (context, candidates, _) {
        final highlight = candidates.isNotEmpty;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onTap(date),
          child: Semantics(
            label: context.strings.tasksBuild2(
              date.month,
              date.day,
              isToday ? context.strings.todayBuild : '',
              todos.length,
              hasOverdue ? context.strings.overdueItems : '',
            ),
            button: true,
            excludeSemantics: true,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: layout.height,
              decoration: BoxDecoration(
                color: highlight ? c.brand25 : null,
                border: Border(
                  top: BorderSide(color: c.separator, width: 0.5),
                  left: BorderSide(
                    color: highlight ? c.brand : Colors.transparent,
                  ),
                  right: BorderSide(
                    color: highlight ? c.brand : Colors.transparent,
                  ),
                  bottom: BorderSide(
                    color: highlight ? c.brand : Colors.transparent,
                  ),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(3, 4, 3, 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: layout.dateSize,
                    height: layout.dateSize,
                    padding: const EdgeInsets.all(2),
                    decoration: isToday
                        ? BoxDecoration(color: c.brand, shape: BoxShape.circle)
                        : null,
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${date.day}',
                        style: AppTextStyles.footnote.copyWith(
                          color: dateColor,
                          height: 1,
                          fontWeight: inMonth || isToday
                              ? FontWeight.w500
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  for (final todo in visible)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: _TodoChip(
                        todo: todo,
                        color: colorOf(todo.categoryId),
                        colors: c,
                        height: layout.chipHeight,
                      ),
                    ),
                  if (overflow > 0)
                    SizedBox(
                      height: layout.countHeight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '+$overflow',
                          style: AppTextStyles.caption.copyWith(
                            color: c.labelSecondary,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 日历 Todo 条：小面积雾彩分类底 + 中性文字；
/// 长按 300ms 进入拖拽（浮起 1.05 倍 + 阴影），原位置留 40% 残影。
class _TodoChip extends StatelessWidget {
  const _TodoChip({
    required this.todo,
    required this.color,
    required this.colors,
    required this.height,
  });

  final Todo todo;
  final Color color;
  final AppColors colors;
  final double height;

  @override
  Widget build(BuildContext context) {
    final chip = _buildChip(colors);
    return LongPressDraggable<Todo>(
      data: todo,
      delay: const Duration(milliseconds: 300),
      onDragStarted: () => HapticFeedback.mediumImpact(),
      feedback: Transform.scale(
        scale: 1.05,
        child: Container(
          width: 120,
          decoration: BoxDecoration(
            borderRadius: AppRadii.brXs,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.10),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: _buildChip(colors),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: chip),
      child: chip,
    );
  }

  Widget _buildChip(AppColors c) {
    final done = todo.status == TodoStatus.done;
    return Container(
      height: height,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: c.categorySurface(color),
        borderRadius: AppRadii.brXs,
      ),
      alignment: Alignment.centerLeft,
      child: Text(
        todo.title,
        style: AppTextStyles.caption.copyWith(
          color: c.categoryForeground,
          height: 1,
          decoration: done ? TextDecoration.lineThrough : null,
          decorationColor: c.categoryForeground,
        ),
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
      ),
    );
  }
}
