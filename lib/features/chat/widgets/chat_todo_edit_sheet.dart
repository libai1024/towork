import 'package:towork/l10n/strings.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/category_color.dart';
import '../../../app/todo/todo_view_model.dart';
import '../../../app/workspace_clock.dart';
import '../../../core/todo/todo_mutation_feedback.dart';
import '../../../core/todo/todo_utils.dart';
import '../../../core/workspace_actions.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/sheet_form_guard.dart';

import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/app_field_label.dart';
import '../../../domain/models/models.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';

/// 「修改」底部 Sheet：标题 / 截止 / 分类内联编辑，预填 AI 解析值。
class ChatTodoEditSheet extends ConsumerStatefulWidget {
  const ChatTodoEditSheet({
    super.key,
    required this.todo,
    this.onSteps,
    required this.categories,
    required this.onSave,
  });

  final Todo todo;
  final VoidCallback? onSteps;
  final List<Category> categories;
  final Future<TodoMutation> Function(Todo) onSave;

  @override
  ConsumerState<ChatTodoEditSheet> createState() => ChatTodoEditSheetState();
}

class ChatTodoEditSheetState extends ConsumerState<ChatTodoEditSheet> {
  late final TextEditingController _titleController = TextEditingController(
    text: widget.todo.title,
  );
  late DateTime? _dueAt = widget.todo.dueAt;
  late String? _categoryId = widget.todo.categoryId;

  bool _saving = false;

  bool get _changed =>
      _titleController.text.trim() != widget.todo.title ||
      _dueAt != widget.todo.dueAt ||
      _categoryId != widget.todo.categoryId;

  Future<void> _save() async {
    if (_saving || !_changed || ModalRoute.isCurrentOf(context) != true) return;
    final title = _titleController.text.trim();
    if (title.isEmpty) return;
    setState(() => _saving = true);
    final task = widget.todo.dueAt == _dueAt
        ? widget.todo
        : widget.todo.rescheduled(_dueAt);
    final mutation = await workspaceUi(
      context,
      () => widget.onSave(task.copyWith(title: title, categoryId: _categoryId)),
    );
    if (!mounted) return;
    if (mutation == null) {
      setState(() => _saving = false);
      return;
    }
    showTodoMutation(context, mutation, context.strings.updatedEdittodo);
    AppSheet.finish<void>(context);
  }

  void _openSteps() {
    if (_saving || _changed || ModalRoute.isCurrentOf(context) != true) return;
    AppSheet.finish<void>(context);
    widget.onSteps?.call();
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final now = ref.watch(workspaceClockProvider).now;
    // Include a custom deadline and a selection made before midnight.
    // Compare instants so UTC and local versions of one time share a chip.
    final dueOptions = <DateTime>{
      ?widget.todo.dueAt?.toLocal(),
      for (final offset in [0, 1, 7]) defaultTodoDeadline(now, offset: offset),
      ?_dueAt?.toLocal(),
    };
    final selectableCategories =
        widget.categories
            .where((e) => !e.archived || e.id == widget.todo.categoryId)
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    return SheetFormGuard(
      isSaving: () => _saving,
      hasChanges: () => _changed,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AppFieldLabel(
              label: context.strings.title,
              child: TextField(
                controller: _titleController,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
                style: AppTextStyles.body.copyWith(color: c.labelPrimary),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              context.strings.due,
              style: AppTextStyles.footnote.copyWith(color: c.labelTertiary),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final day in dueOptions)
                  AppChip(
                    label: dueSmartLabel(day, now),
                    selected: _dueAt?.isAtSameMomentAs(day) ?? false,
                    onTap: () => setState(() {
                      final original = widget.todo.dueAt;
                      _dueAt =
                          original != null && original.isAtSameMomentAs(day)
                          ? original
                          : day;
                    }),
                  ),
                AppChip(
                  label: context.strings.noDueDate,
                  selected: _dueAt == null,
                  onTap: () => setState(() => _dueAt = null),
                ),
              ],
            ),
            if (_dueAt == null &&
                widget.todo.dueAt != null &&
                widget.todo.hasRelativeReminders)
              Text(
                context.strings.clearRelativeReminderHint,
                style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
              ),
            const SizedBox(height: 12),
            Text(
              context.strings.category,
              style: AppTextStyles.footnote.copyWith(color: c.labelTertiary),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                AppChip(
                  label: context.strings.uncategorized,
                  selected: _categoryId == null,
                  onTap: () => setState(() => _categoryId = null),
                ),
                for (final cat in selectableCategories)
                  AppChip(
                    label: cat.name,
                    color: cat.color,
                    selected: _categoryId == cat.id,
                    onTap: () => setState(() => _categoryId = cat.id),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (widget.onSteps != null)
              TextButton.icon(
                onPressed: _changed || _saving ? null : _openSteps,
                icon: const Icon(LucideIcons.plus, size: 16),
                label: Text(context.strings.addStep),
              ),
            AppButton(
              expand: true,
              label: context.strings.save,
              enabled: _titleController.text.trim().isNotEmpty && _changed,
              loading: _saving,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}
