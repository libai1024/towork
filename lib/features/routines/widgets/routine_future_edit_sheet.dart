import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/routines_provider.dart';
import '../../../app/workspace_clock.dart';
import '../../../core/todo/create_todo_repeat_sheet.dart';
import '../../../core/todo/recurrence_preview.dart';
import '../../../core/todo/todo_field_row.dart';
import '../../../core/todo/todo_time_picker.dart';
import '../../../core/todo/todo_utils.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_inline_input.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/workspace_actions.dart';
import '../../../domain/models/todo.dart';
import '../../../domain/recurrence/recurrence_rule.dart';
import '../../../domain/recurrence/recurrence_schedule.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import 'routine_sheets.dart';

class RoutineFutureEditSheet extends ConsumerStatefulWidget {
  const RoutineFutureEditSheet({super.key, required this.item});

  final RoutineSeriesItem item;

  @override
  ConsumerState<RoutineFutureEditSheet> createState() =>
      _RoutineFutureEditSheetState();
}

class _RoutineFutureEditSheetState
    extends ConsumerState<RoutineFutureEditSheet> {
  late final TextEditingController _titleCtrl;
  late String _rule;
  late String _timezone;
  late DateTime _dueAt;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.item.title);
    _rule = widget.item.rule;
    _timezone = widget.item.timezone;
    final now = ref.read(workspaceClockProvider).now;
    _dueAt = (widget.item.nextDueAt ?? defaultTodoDeadline(now)).toLocal();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final commands = ref.read(routineCommandsProvider);
    final title = _titleCtrl.text.trim();
    if (_saving || commands == null || title.isEmpty) return;
    setState(() => _saving = true);
    final patch = <String, Object?>{
      'title': title,
      'repeat_rule': _rule,
      'repeat_timezone': _timezone,
      'due_at': _dueAt.toUtc().toIso8601String(),
    };
    final change = await workspaceUi(
      context,
      () => commands.editFuture(
        widget.item.seriesId,
        fromIndex: widget.item.actionIndex,
        patch: patch,
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (change != null) {
      showRoutineUndoToast(
        context,
        change,
        context.strings.recurringTaskUpdated,
      );
      AppSheet.finish<void>(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    final now = ref.watch(workspaceClockProvider).now;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('routine-future-title'),
            controller: _titleCtrl,
            enabled: !_saving,
            style: AppTextStyles.body.copyWith(color: c.labelPrimary),
            decoration: appInlineInput(
              hintText: s.taskTitle,
              hintStyle: AppTextStyles.body.copyWith(color: c.labelTertiary),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              constraints: const BoxConstraints(minHeight: 44),
            ),
          ),
          const SizedBox(height: 8),
          TodoFieldRow(
            icon: LucideIcons.repeat,
            label: s.repeat,
            value: repeatLabelOf(_rule),
            inset: 0,
            onTap: () async {
              final picked = await showCreateTodoRepeatSheet(
                context,
                initialRule: _rule,
                initialTimezone: _timezone,
                currentDueAt: _dueAt,
                now: now,
              );
              if (!mounted || picked == null || picked.rule == null) return;
              setState(() {
                _rule = picked.rule!;
                _timezone = picked.timezone;
                if (picked.dueAt != null) _dueAt = picked.dueAt!;
              });
            },
          ),
          TodoFieldRow(
            icon: LucideIcons.clock,
            label: s.setTime,
            value: timeLabel(_dueAt),
            inset: 0,
            onTap: () async {
              final picked = await pickTodoTime(context, _dueAt);
              if (!mounted || picked == null) return;
              final parsed = RecurrenceRule.tryParse(_rule);
              setState(() {
                _dueAt = parsed == null
                    ? picked
                    : RecurrenceSchedule.alignAnchor(
                        rule: parsed,
                        reference: picked,
                        now: now,
                        timezone: _timezone,
                      ).toLocal();
              });
            },
          ),
          const SizedBox(height: 8),
          RecurrencePreview(
            rule: _rule,
            anchor: _dueAt,
            timezone: _timezone,
            includeAnchor: true,
          ),
          const SizedBox(height: 16),
          AppButton(
            key: const ValueKey('routine-future-save'),
            label: s.confirmChanges,
            expand: true,
            loading: _saving,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}
