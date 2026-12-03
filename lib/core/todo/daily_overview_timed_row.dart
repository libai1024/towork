import 'package:flutter/material.dart';

import '../../domain/models/models.dart';
import '../../l10n/strings.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../../theme/winter_home_palette.dart';
import '../widgets/app_pressable.dart';
import 'todo_checkbox.dart';

/// Takes a small overview preview from already-sorted pending tasks. A due time
/// is not an appointment; date-only/midnight entries keep ordinary task rows.
({List<Todo> timed, List<Todo> remaining}) splitDailyTimedPreview(
  List<Todo> pending,
) {
  final timed = <Todo>[], remaining = <Todo>[];
  for (final todo in pending) {
    final due = todo.dueAt?.toLocal();
    if (timed.length < 2 && due != null && (due.hour != 0 || due.minute != 0)) {
      timed.add(todo);
    } else {
      remaining.add(todo);
    }
  }
  return (timed: timed, remaining: remaining);
}

/// Deadlines from the workspace, presented as schedule entries without adding a
/// duration, external calendar, or a second copy of a pending task.
class DailyOverviewTimedRow extends StatelessWidget {
  const DailyOverviewTimedRow({
    super.key,
    required this.todo,
    required this.onOpen,
    required this.onToggle,
    required this.roomy,
  });

  final Todo todo;
  final bool roomy;
  final VoidCallback onOpen, onToggle;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context), l = context.strings;
    final due = TimeOfDay.fromDateTime(todo.dueAt!.toLocal()).format(context);
    return Row(
      children: [
        Expanded(
          child: AppPressable(
            onTap: onOpen,
            child: Container(
              alignment: Alignment.centerLeft,
              margin: EdgeInsets.symmetric(vertical: roomy ? 10 : 5),
              padding: const EdgeInsetsDirectional.only(start: 11),
              decoration: const BoxDecoration(
                border: BorderDirectional(
                  start: BorderSide(
                    color: WinterHomePalette.warmMarker,
                    width: 3,
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${l.dueDate} $due',
                    style:
                        (roomy ? AppTextStyles.footnote : AppTextStyles.caption)
                            .copyWith(
                              color: WinterHomePalette.secondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                  ),
                  Text(
                    todo.title,
                    style:
                        (roomy
                                ? AppTextStyles.controlTitle
                                : AppTextStyles.body)
                            .copyWith(
                              color: c.labelPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                  ),
                ],
              ),
            ),
          ),
        ),
        TodoCheckbox(
          checked: false,
          size: 17,
          cornerRadius: 3,
          onTap: onToggle,
          semanticLabel: l.completeTask(todo.title),
        ),
      ],
    );
  }
}
