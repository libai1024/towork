part of 'todo_list_page.dart';

/// Routes into an already open task page are distinct from task mutations.
extension _TodoEntryNavigation on _TodoListPageState {
  void _openTodayWidget() {
    if (widget.todayEntryToken?.isNotEmpty != true) return;
    _filter = TodoQuickFilter.today;
    _categoryFilterId = null;
    _subCategoryId = null;
    _selectionMode = false;
    _selectedIds.clear();
    _searchCtrl.clear();
  }

  void _openNotification() {
    if (widget.notificationKind == 'morning') _filter = TodoQuickFilter.today;
    final id = widget.notificationTodo;
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(todoListProvider.notifier).byId(id) == null) {
        AppToast.show(
          context,
          message: context.strings.theTaskForThisReminderNoLonger,
        );
      } else {
        showTodoDetailSheet(
          context,
          id,
          onDeleted: (todo) => _softDelete(todo),
        );
      }
    });
  }
}
