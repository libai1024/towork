part of 'categories_page.dart';

/// Only a completed sheet action may change the active workspace.
extension _CategoryActionHandlers on _CategoriesPageState {
  Future<void> _createCategory() async {
    await CategoryEditSheet.showCreate(context);
  }

  Future<void> _createChild(Category parent) async {
    final created = await CategoryEditSheet.showCreate(
      context,
      parentId: parent.id,
      lockParent: true,
    );
    if (created != null && mounted) {
      _showChildren(parent.id);
    }
  }

  Future<void> _openEdit(Category category) async {
    final result = await CategoryEditSheet.showEdit(context, category);
    if (result == 'delete' && mounted) {
      await _deleteCategory(category.id);
    }
  }

  Future<void> _openActions(Category category) async {
    final repo = ref.read(categoryListProvider.notifier);
    final siblings = category.parentId == null
        ? repo.roots
        : repo.childrenOf(category.parentId!);
    final index = siblings.indexWhere((e) => e.id == category.id);
    final activeCount = ref
        .read(categoryListProvider)
        .where((e) => !e.archived)
        .length;
    final action = await showCategoryActions(
      context,
      isRoot: category.parentId == null,
      canSort: activeCount >= 2,
      canMoveUp: index > 0,
      canMoveDown: index >= 0 && index < siblings.length - 1,
    );
    if (action == null || !mounted) return;
    switch (action) {
      case CategoryAction.newChild:
        await _createChild(category);
      case CategoryAction.rename:
        await _openEdit(category);
      case CategoryAction.sort:
        _enterSortMode();
      case CategoryAction.moveUp:
        await workspaceUi(
          context,
          () => _categoryActions.moveWithin(category.id, -1),
        );
      case CategoryAction.moveDown:
        await workspaceUi(
          context,
          () => _categoryActions.moveWithin(category.id, 1),
        );
      case CategoryAction.archive:
        _archiveCategory(category);
      case CategoryAction.delete:
        await _deleteCategory(category.id);
    }
  }

  Future<void> _openArchivedActions(Category category) async {
    final action = await showArchivedActions(context);
    if (action == null || !mounted) return;
    switch (action) {
      case ArchivedAction.restore:
        try {
          final change = await _categoryActions.archiveCategory(
            category.id,
            false,
          );
          change.dispose();
          if (!mounted) return;
          AppToast.show(
            context,
            message: context.strings.restoredOpenarchivedactions(
              change.categoryName,
            ),
          );
        } catch (error) {
          if (mounted) {
            AppToast.show(context, message: workspaceErrorMessage(error));
          }
        }
      case ArchivedAction.delete:
        await _deleteCategory(category.id);
    }
  }

  /// 归档：轻操作无二次确认，Toast 带「撤销」（04 §5.5）。
  Future<void> _archiveCategory(Category category) async {
    try {
      final undo = await _categoryActions.archiveCategory(category.id, true);
      if (!mounted) {
        undo.dispose();
        return;
      }
      HapticFeedback.mediumImpact();
      showCategoryUndo(
        context,
        undo,
        message: context.strings.archivedAndHiddenWhenCreatingTasks(
          undo.categoryName,
        ),
      );
    } catch (error) {
      if (mounted) {
        AppToast.show(context, message: workspaceErrorMessage(error));
      }
    }
  }

  /// Confirm deletion before changing data; the shared sheet offers cancellation.
  Future<void> _deleteCategory(String id) async {
    final repo = ref.read(categoryListProvider.notifier);
    final category = repo.byId(id);
    if (category == null) return;
    final subtree = repo.subtreeIds(id);
    final childCount = subtree.length - 1;
    final todos = ref.read(todoListProvider);
    final preview = _categoryActions.previewCategoryDelete(id);
    final todoCount = todos
        .where((t) => t.categoryId != null && subtree.contains(t.categoryId))
        .length;

    final release = _categoryActions.session?.holdAutomaticWork();
    CategoryDeleteStrategy? strategy;
    try {
      strategy = await showCategoryDeleteConfirm(
        context,
        name: category.name,
        todoCount: todoCount,
        childCount: childCount,
        seriesCount: preview.seriesCount,
        detachedCount: preview.detachedCount,
      );
    } finally {
      release?.call();
    }
    if (strategy == null || !mounted) return;

    try {
      final undo = await _categoryActions.deleteCategory(
        id,
        preview: preview,
        policy: strategy == CategoryDeleteStrategy.deleteAll
            ? CategoryDeletionPolicy.deleteSubtree
            : CategoryDeletionPolicy.keepTodosAndChildren,
      );
      if (!mounted) {
        undo.dispose();
        return;
      }
      HapticFeedback.mediumImpact();
      showCategoryUndo(
        context,
        undo,
        message: context.strings.deletedEditcategory(undo.categoryName),
      );
    } catch (error) {
      if (mounted) {
        AppToast.show(context, message: workspaceErrorMessage(error));
      }
    }
  }
}
