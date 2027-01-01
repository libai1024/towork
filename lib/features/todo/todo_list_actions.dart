part of 'todo_list_page.dart';

typedef _Choice = ({TodoFieldEdit edit, String title, String message});

extension _TodoListActions on _TodoListPageState {
  List<Todo> _selected(List<Todo> visible) =>
      visible.where((task) => _selectedIds.contains(task.id)).toList();

  bool _fitsTransaction(int count) {
    if (count <= WorkspaceCommand.maxActions) return true;
    AppToast.show(
      context,
      message: context.strings.tooManySelectedTasks(
        WorkspaceCommand.maxActions,
      ),
    );
    return false;
  }

  Future<void> _batchDone(List<Todo> visible) async {
    final tasks = visible.where((task) => task.isActive).toList();
    if (tasks.isEmpty || !_fitsTransaction(tasks.length)) return;
    if (!await confirmRemainingSteps(context, tasks) || !mounted) return;
    final mutation = await workspaceUi(
      context,
      () => _commands.editSelection(tasks, const TodoFieldEdit.complete()),
    );
    if (!mounted || mutation == null) return;
    _exitSelection();
    showTodoMutation(
      context,
      mutation,
      context.strings.completedTasks(mutation.count),
    );
  }

  Future<void> _batchDelete(List<Todo> targets) async {
    if (targets.isEmpty || !_fitsTransaction(targets.length)) return;
    final l = context.strings;
    final confirm = await confirmTodoAction(
      context,
      title: l.deleteTasks(targets.length),
      message: l.onlySelectedRecurringOccurrencesAreDeletedUndo,
      action: l.deleteLabel,
      destructive: true,
    );
    if (!mounted || !confirm) return;
    final mutation = await workspaceUi(
      context,
      () => _commands.deleteSelection(targets),
    );
    if (!mounted || mutation == null) return;
    _exitSelection();
    showTodoMutation(context, mutation, l.deletedTasks(mutation.count));
  }

  Future<void> _applyChoice(
    List<Todo> tasks,
    _Choice? choice, {
    required bool batch,
  }) async {
    if (!mounted || choice == null) return;
    final edit = choice.edit;
    final changed = tasks.where(edit.changes).toList();
    if (!_fitsTransaction(changed.length)) return;
    final series = changed.where((task) => task.seriesId != null);
    if (series.isNotEmpty) {
      if (tasks.length == 1) {
        final before = tasks.single;
        final saved = await saveTodoEdit(
          context,
          ref,
          before,
          edit.applyTo(before, ref.read(workspaceNowProvider)()),
        );
        if (saved && batch && mounted) _exitSelection();
        return;
      }
      // A batch may span unrelated series or several dates in the same series.
      // Confirm the exact displayed slots and never fork overlapping futures.
      final accepted = await confirmTodoAction(
        context,
        title: choice.title,
        message: context.strings.confirmSelectedOccurrences,
        action: context.strings.editOnlySelected,
      );
      if (!mounted || !accepted) return;
    }
    final mutation = await workspaceUi(
      context,
      () => _commands.editSelection(tasks, edit),
    );
    if (!mounted || mutation == null) return;
    if (batch) _exitSelection();
    showTodoMutation(context, mutation, choice.message);
  }

  Future<void> _batchSetCategory(List<Todo> tasks) async {
    if (tasks.isEmpty) return;
    final repo = ref.read(categoryListProvider.notifier);
    final roots = repo.roots;
    final l = context.strings;
    final choice = await AppSheet.show<_Choice>(
      context,
      title: l.changeCategory,
      child: Builder(
        builder: (sheet) {
          Widget row(Category? category, {Category? parent}) {
            final label = category?.name ?? l.uncategorized;
            final path = parent == null ? label : '${parent.name}/$label';
            return TodoOptionMenuRow(
              dotColor: category?.color,
              label: label,
              indent: parent == null ? 0 : 24,
              selected: tasks.every((task) => task.categoryId == category?.id),
              onTap: () => Navigator.of(sheet).pop<_Choice>((
                edit: TodoFieldEdit.categorize(category?.id),
                title: '${l.changeCategory}  $path',
                message: l.movedTo(path),
              )),
            );
          }

          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                row(null),
                for (final root in roots) ...[
                  row(root),
                  for (final child in repo.childrenOf(root.id))
                    row(child, parent: root),
                ],
                const SizedBox(height: 8),
              ],
            ),
          );
        },
      ),
    );
    await _applyChoice(tasks, choice, batch: true);
  }

  void _openReschedule(Todo todo) => _chooseDeadline([todo], batch: false);
  void _batchSetDue(List<Todo> tasks) => _chooseDeadline(tasks, batch: true);

  Future<void> _chooseDeadline(List<Todo> tasks, {required bool batch}) async {
    if (tasks.isEmpty) return;
    final l = context.strings;
    final warn = tasks.any(
      (task) => task.dueAt != null && task.hasRelativeReminders,
    );
    final choice = await AppSheet.show<_Choice>(
      context,
      title: batch ? l.changeDueDate : l.reschedule,
      child: Consumer(
        builder: (sheet, ref, _) {
          final now = ref.watch(workspaceClockProvider).now;
          final today = dayOnly(now);
          final options = <(String, DateTime?)>[
            (l.todayAt, defaultTodoDeadline(today)),
            (l.tomorrowAt, DateTime(today.year, today.month, today.day + 1, 9)),
            (
              l.nextMondayAt,
              DateTime(
                today.year,
                today.month,
                today.day + 8 - today.weekday,
                9,
              ),
            ),
            (l.clearDueDate, null),
          ];
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (label, due) in options)
                  TodoOptionMenuRow(
                    label: label,
                    selected: tasks.every((task) => task.dueAt == due),
                    onTap: () => Navigator.of(sheet).pop<_Choice>((
                      edit: TodoFieldEdit.reschedule(due),
                      title: due == null ? label : '${l.changeDueDate}  $label',
                      message: due == null
                          ? l.dueDateCleared
                          : batch
                          ? l.rescheduled(label)
                          : l.rescheduledTo(dueSmartLabel(due, now)),
                    )),
                  ),
                if (warn)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Text(
                      l.clearRelativeReminderHint,
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.of(sheet).labelSecondary,
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          );
        },
      ),
    );
    await _applyChoice(tasks, choice, batch: batch);
  }

  Widget _buildBatchBar(List<Todo> visible) {
    final tasks = _selected(visible);
    return TodoBatchBar(
      count: tasks.length,
      onComplete: tasks.any((todo) => todo.isActive)
          ? () => _batchDone(tasks)
          : null,
      onCategory: () => _batchSetCategory(tasks),
      onDeadline: () => _batchSetDue(tasks),
      onDelete: () => _batchDelete(tasks),
    );
  }
}
