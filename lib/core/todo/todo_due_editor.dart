import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/workspace_clock.dart';
import '../../domain/models/models.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../widgets/app_button.dart';
import '../widgets/app_chip.dart';
import '../widgets/app_day_calendar.dart';
import '../widgets/app_toast.dart';
import 'todo_editor_controls.dart';
import 'todo_time_picker.dart';
import 'todo_utils.dart';

class TodoDueEditor extends ConsumerStatefulWidget {
  const TodoDueEditor({super.key, required this.todo, required this.onChanged});

  final Todo todo;
  final ValueChanged<DateTime?> onChanged;

  @override
  ConsumerState<TodoDueEditor> createState() => _DueEditorState();
}

class _DueEditorState extends ConsumerState<TodoDueEditor> {
  bool _showCalendar = false;

  DateTime _withCurrentTime(DateTime day) {
    final due = widget.todo.dueAt?.toLocal();
    if (due == null) return defaultTodoDeadline(day);
    if (isSameDay(day, due)) return due;
    return DateTime(day.year, day.month, day.day, due.hour, due.minute);
  }

  Future<void> _pickTime() async {
    final original = widget.todo;
    final today = ref.read(workspaceNowProvider)();
    final picked = await pickTodoTime(
      context,
      original.dueAt ?? defaultTodoDeadline(today),
    );
    if (picked == null || !mounted) return;
    if (original.id != widget.todo.id || original.dueAt != widget.todo.dueAt) {
      AppToast.show(
        context,
        message: context.strings.theTaskOrItsCardHasChanged,
      );
      return;
    }
    if (original.dueAt?.isAtSameMomentAs(picked) != true) {
      widget.onChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final today = dayOnly(ref.watch(workspaceClockProvider).now);
    final due = widget.todo.dueAt?.toLocal();

    final quick = <(String, DateTime)>[
      (context.strings.today, _withCurrentTime(today)),
      (context.strings.tomorrow, _withCurrentTime(dayOnly(today, offset: 1))),
      (
        context.strings.nextMonday,
        _withCurrentTime(dayOnly(today, offset: 8 - today.weekday)),
      ),
    ];

    return TodoEditorBox(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (label, target) in quick)
              AppChip(
                label: label,
                selected: due != null && isSameDay(due, target),
                onTap: () => widget.onChanged(target),
              ),
            AppChip(
              label: context.strings.chooseDateBuild2,
              icon: LucideIcons.calendar,
              selected: _showCalendar,
              onTap: () => setState(() => _showCalendar = !_showCalendar),
            ),
          ],
        ),
        if (_showCalendar) ...[
          const SizedBox(height: 12),
          AppDayCalendar(
            now: today,
            selected: due,
            onSelected: (day) => widget.onChanged(_withCurrentTime(day)),
          ),
        ],
        const SizedBox(height: 12),
        Divider(height: 0.5, color: c.separator),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              context.strings.time,
              style: AppTextStyles.body.copyWith(color: c.labelSecondary),
            ),
            AppButton(
              label: due == null ? context.strings.addTime : timeLabel(due),
              icon: LucideIcons.clock,
              type: AppButtonType.secondary,
              onPressed: _pickTime,
            ),
            if (due != null && due != defaultTodoDeadline(due))
              AppButton(
                label: context.strings.resetDueTime,
                type: AppButtonType.ghost,
                maxLabelLines: null,
                onPressed: () => widget.onChanged(defaultTodoDeadline(due)),
              ),
          ],
        ),
        if (due != null) ...[
          const SizedBox(height: 8),
          Divider(height: 0.5, color: c.separator),
          const SizedBox(height: 4),
          Center(
            child: AppButton(
              label: context.strings.clearDueDate,
              type: AppButtonType.ghost,
              onPressed: () => widget.onChanged(null),
            ),
          ),
          Center(
            child: Text(
              widget.todo.hasRelativeReminders
                  ? context.strings.clearRelativeReminderHint
                  : context.strings.removesTheTaskFromTodayThisWeek,
              textAlign: TextAlign.center,
              style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
            ),
          ),
        ],
      ],
    );
  }
}
