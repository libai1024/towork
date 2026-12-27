part of 'todo_detail_sheet.dart';

extension _TodoDetailFields on _TodoDetailSheetState {
  // C. 字段区
  Widget _buildFields(AppColors c, Todo todo) {
    final categories = ref.watch(categoryListProvider);
    final category = ref
        .read(categoryListProvider.notifier)
        .byId(todo.categoryId);
    final categoryArchived = category != null && category.archived;
    final now = ref.watch(workspaceClockProvider).now;
    final countdown = countdownLabel(todo, now);

    return Column(
      children: [
        TodoFieldRow(
          icon: LucideIcons.circleDot,
          label: context.strings.status,
          value: todo.status.label,
          onTap: () => _afterDraft(_pickStatus),
        ),
        TodoFieldRow(
          icon: LucideIcons.flag,
          label: context.strings.priority,
          value: todo.priority.label,
          onTap: () => _afterDraft(_pickPriority),
        ),
        TodoFieldRow(
          icon: LucideIcons.folder,
          label: context.strings.category,
          value: categoryArchived
              ? context.strings.originalCategoryArchived
              : _categoryPath(todo, categories) ??
                    context.strings.uncategorized,
          valueColor: category == null || categoryArchived
              ? c.labelTertiary
              : null,
          onTap: () =>
              _afterDraft((current) => _pickCategory(current, categories)),
        ),
        TodoFieldRow(
          icon: LucideIcons.calendar,
          label: context.strings.dueBuildfields,
          value: todo.dueAt == null
              ? context.strings.noDueDate
              : dueSmartLabel(todo.dueAt!, now) +
                    (todo.isOverdue(now)
                        ? '（${countdown ?? context.strings.overdueBuildfields}）'
                        : ''),
          valueColor: todo.isOverdue(now)
              ? c.overdueForeground
              : (todo.dueAt == null ? c.labelTertiary : null),
          caption: countdown != null && !todo.isOverdue(now) ? countdown : null,
          captionColor: c.labelSecondary,
          expanded: _expanded == 'due',
          onTap: () => _toggleField('due'),
          editor: TodoDueEditor(
            todo: todo,
            onChanged: (dueAt) =>
                _update(todo, (item) => item.rescheduled(dueAt)),
          ),
        ),
        TodoFieldRow(
          icon: LucideIcons.bell,
          label: context.strings.reminder,
          value: remindSummaryOf(todo.remindRules),
          valueColor: todo.remindRules.isEmpty ? c.labelTertiary : null,
          expanded: _expanded == 'remind',
          onTap: () => _toggleField('remind'),
          editor: TodoReminderEditor(
            todo: todo,
            onChanged: (rules) => _update(
              todo,
              (item) => item.copyWith(remindRules: rules, remindAt: null),
            ),
          ),
        ),
        TodoFieldRow(
          icon: LucideIcons.repeat,
          label: context.strings.repeat,
          value: repeatLabelOf(todo.repeatRule),
          valueColor: todo.repeatRule == null ? c.labelTertiary : null,
          expanded: _expanded == 'repeat',
          onTap: () => _toggleField('repeat'),
          editor: TodoRepeatEditor(
            todo: todo,
            onChanged: (rule, zone) => _update(
              todo,
              (item) => item.copyWith(
                repeatRule: rule,
                repeatTimezone: rule == null ? null : zone,
              ),
              repeatSettings: true,
            ),
          ),
        ),
        TodoFieldRow(
          icon: LucideIcons.tag,
          label: context.strings.tags,
          value: todo.tags.isEmpty
              ? context.strings.addTag
              : todo.tags.map((t) => '#$t').join(' '),
          valueColor: todo.tags.isEmpty ? c.labelTertiary : null,
          expanded: _expanded == 'tags',
          onTap: () => _toggleField('tags'),
          editor: TodoTagsEditor(
            todo: todo,
            controller: _tagCtrl,
            onAdd: _saveTag,
            onRemove: (tag) => _update(
              todo,
              (item) => item.copyWith(
                tags: item.tags.where((t) => t != tag).toList(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  String? _categoryPath(Todo todo, List<Category> categories) {
    final direct = ref
        .read(categoryListProvider.notifier)
        .byId(todo.categoryId);
    if (direct == null) return null;
    if (direct.parentId == null) return direct.name;
    Category? parent;
    for (final e in categories) {
      if (e.id == direct.parentId) parent = e;
    }
    return parent == null ? direct.name : '${parent.name} / ${direct.name}';
  }
}
