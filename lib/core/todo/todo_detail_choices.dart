part of 'todo_detail_sheet.dart';

extension _TodoDetailChoices on _TodoDetailSheetState {
  // A. 头部条
  Widget _buildHeader(AppColors c, Todo todo) {
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          AppPressable(
            onTap: _close,
            behavior: HitTestBehavior.translucent,
            semanticLabel: context.strings.close,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Icon(LucideIcons.x, size: 24, color: c.labelSecondary),
            ),
          ),
          if (todo.dueAt != null && todo.steps.isNotEmpty)
            Flexible(
              child: Text(
                dueBadgeLabel(todo, ref.watch(workspaceClockProvider).now),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
              ),
            ),
          const Spacer(),
          if (todo.source == TodoSource.ai)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: c.fill1,
                borderRadius: AppRadii.brFull,
              ),
              alignment: Alignment.center,
              child: Text(
                'AI',
                style: AppTextStyles.caption.copyWith(
                  color: c.labelSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          AppPressable(
            onTap: () => _afterDraft(_showMoreMenu),
            behavior: HitTestBehavior.translucent,
            semanticLabel: context.strings.more,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Icon(
                LucideIcons.moreHorizontal,
                size: 24,
                color: c.labelSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // F. 危险区
  Widget _buildDanger() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: AppButton(
        label: context.strings.deleteThisTask,
        type: AppButtonType.destructive,
        icon: LucideIcons.trash2,
        expand: true,
        onPressed: () => _afterDraft(_confirmDelete),
      ),
    );
  }

  void _showMoreMenu(Todo todo) {
    AppSheet.show<void>(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TodoOptionRow(
            icon: LucideIcons.copy,
            label: context.strings.copyTitle,
            onTap: () {
              Navigator.of(context).pop();
              copyTextWithFeedback(
                context,
                todo.title,
                success: context.strings.titleCopied,
              );
            },
          ),
          TodoOptionRow(
            icon: LucideIcons.trash2,
            label: context.strings.deleteLabel,
            onTap: () {
              Navigator.of(context).pop();
              _afterDraft(_confirmDelete);
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  void _pickStatus(Todo todo) {
    AppSheet.show<void>(
      context,
      title: context.strings.status,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final s in TodoStatus.values)
            TodoOptionRow(
              label: s.label,
              selected: todo.status == s,
              onTap: () async {
                Navigator.of(context).pop();
                if (s == TodoStatus.done &&
                    (!await confirmRemainingSteps(context, [todo]) ||
                        !mounted)) {
                  return;
                }
                _update(
                  todo,
                  (item) => item.copyWith(
                    status: s,
                    completedAt: s == TodoStatus.done ? DateTime.now() : null,
                  ),
                );
              },
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  void _pickPriority(Todo todo) {
    final c = AppColors.of(context);
    AppSheet.show<void>(
      context,
      title: context.strings.priority,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final p in TodoPriority.values)
            TodoOptionRow(
              icon: p == TodoPriority.none ? null : LucideIcons.flag,
              iconColor: c.labelSecondary,
              label: p.label,
              selected: todo.priority == p,
              onTap: () {
                Navigator.of(context).pop();
                _update(todo, (item) => item.copyWith(priority: p));
              },
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  void _pickCategory(Todo todo, List<Category> categories) {
    final roots =
        categories.where((e) => e.parentId == null && !e.archived).toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    AppSheet.show<void>(
      context,
      title: context.strings.category,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TodoOptionRow(
              label: context.strings.uncategorized,
              selected: todo.categoryId == null,
              onTap: () {
                Navigator.of(context).pop();
                _update(todo, (item) => item.copyWith(categoryId: null));
              },
            ),
            for (final root in roots) ...[
              TodoOptionRow(
                dotColor: root.color,
                label: root.name,
                selected: todo.categoryId == root.id,
                onTap: () {
                  Navigator.of(context).pop();
                  _update(todo, (item) => item.copyWith(categoryId: root.id));
                },
              ),
              for (final child in categories.where(
                (e) => e.parentId == root.id && !e.archived,
              ))
                TodoOptionRow(
                  dotColor: child.color,
                  label: child.name,
                  indent: 24,
                  selected: todo.categoryId == child.id,
                  onTap: () {
                    Navigator.of(context).pop();
                    _update(
                      todo,
                      (item) => item.copyWith(categoryId: child.id),
                    );
                  },
                ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(Todo current) async {
    if (current.seriesId != null) {
      final deleted = await _whileEditing(
        () => deleteRecurringTodo(context, ref, current),
      );
      if (mounted && deleted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
      return;
    }
    final l = context.strings;
    final accepted = await confirmTodoAction(
      context,
      title: l.deleteThisTaskConfirmdelete,
      message: l.willBeDeletedYouCanUndoWithin(current.title),
      action: l.deleteLabel,
      destructive: true,
    );
    if (!mounted || !accepted || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final deleted = await _whileEditing(() async {
      final receipt = await workspaceUi(
        context,
        () => ref.read(asyncTodoCommandsProvider).deleteSelection([current]),
      );
      if (!mounted || receipt == null || receipt.count == 0) return false;
      showTodoMutation(context, receipt, l.deleted);
      return true;
    });
    if (mounted && deleted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }
}
