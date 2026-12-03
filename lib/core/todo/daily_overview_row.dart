import 'package:flutter/material.dart';

import '../../domain/models/models.dart';
import '../../l10n/strings.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../../theme/winter_home_palette.dart';
import '../widgets/plush_edge.dart';
import '../widgets/app_pressable.dart';
import 'todo_checkbox.dart';
import 'todo_summary.dart';
import 'todo_utils.dart';

/// A full-width agenda row. On narrow layouts the deadline follows the title.
class DailyOverviewRow extends StatelessWidget {
  const DailyOverviewRow({
    super.key,
    required this.todo,
    required this.day,
    required this.now,
    required this.onOpen,
    required this.onToggle,
    this.category,
  });

  final Todo todo;
  final DateTime day, now;
  final String? category;
  final VoidCallback onOpen, onToggle;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context), s = context.strings;
    final winter = PlushEdgeScope.referenceHomeOf(context);
    final done = todo.status == TodoStatus.done;
    final due = todo.dueAt!.toLocal();
    final earlier = !DateUtils.isSameDay(due, day);
    final late = todo.isOverdue(now);
    final isTimed = due.hour != 0 || due.minute != 0;
    final dates = Localizations.of<MaterialLocalizations>(
      context,
      MaterialLocalizations,
    )!;
    final date = due.year == day.year
        ? dates.formatShortMonthDay(due)
        : dates.formatShortDate(due);
    final caption = AppTextStyles.caption.copyWith(color: c.labelSecondary);
    final title = Text(
      todo.title,
      style: (winter ? AppTextStyles.controlTitle : AppTextStyles.body)
          .copyWith(
            color: done ? c.labelSecondary : c.labelPrimary,
            decoration: done ? TextDecoration.lineThrough : null,
            fontWeight: done ? FontWeight.w400 : FontWeight.w500,
          ),
    );
    final stamp = [if (earlier) date, if (isTimed) timeLabel(due)].join(' ');
    final deadline = Text(
      stamp.isEmpty ? s.allDay : stamp,
      style: caption.copyWith(
        color: late ? c.overdueForeground : c.labelSecondary,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return Row(
      children: [
        TodoCheckbox(
          checked: done,
          size: winter ? 17 : 18,
          cornerRadius: winter ? 3 : null,
          onTap: onToggle,
          semanticLabel: done
              ? s.restoreTask(todo.title)
              : s.completeTask(todo.title),
        ),
        Expanded(
          child: AppPressable(
            onTap: onOpen,
            child: Container(
              constraints: BoxConstraints(minHeight: winter ? 44 : 48),
              padding: EdgeInsets.symmetric(vertical: winter ? 4 : 6),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    width: .5,
                    color: winter
                        ? WinterHomePalette.of(context).hairline
                        : c.separator,
                  ),
                ),
              ),
              alignment: Alignment.centerLeft,
              child: LayoutBuilder(
                builder: (context, box) {
                  final stacked =
                      box.maxWidth /
                          (MediaQuery.textScalerOf(context).scale(14) / 14) <
                      210;
                  final details = <Widget>[
                    if (stacked && (isTimed || earlier || late)) deadline,
                    if (category != null) Text(category!, style: caption),
                    if (todo.steps.isNotEmpty)
                      Text(
                        s.stepsStepprogress(
                          todo.completedSteps,
                          todo.steps.length,
                        ),
                        style: caption,
                      ),
                    if (!done && todo.priority != TodoPriority.none)
                      PriorityFlag(priority: todo.priority, emphasize: true),
                  ];
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (stacked)
                        title
                      else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Expanded(child: title),
                            if (isTimed || earlier || late) ...[
                              const SizedBox(width: 8),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: box.maxWidth * .46,
                                ),
                                child: deadline,
                              ),
                            ],
                          ],
                        ),
                      if (details.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: details,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}
