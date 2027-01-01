part of 'todo_list_page.dart';

extension _TodoBoardView on _TodoListPageState {
  Widget _buildBoardView(
    AppColors c,
    TodoOverview overview,
    double bottomClearance,
  ) {
    final now = overview.now;
    final columns = overview.columns;
    final statuses = columns.map((column) => column.status).toList();

    Widget buildColumn(int index) {
      final name = columns[index].title;
      final cards = columns[index].todos;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.subhead.copyWith(
                        color: c.labelPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${cards.length}',
                    style: AppTextStyles.footnote.copyWith(
                      color: c.labelTertiary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  AppPressable(
                    minSize: 48,
                    onTap: () => _openCreateTodo(statuses[index]),
                    behavior: HitTestBehavior.translucent,
                    semanticLabel: context.strings.newTaskIn(name),
                    child: Icon(
                      LucideIcons.plus,
                      size: 20,
                      color: c.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: cards.isEmpty
                  ? LayoutBuilder(
                      builder: (context, box) {
                        final line = MediaQuery.textScalerOf(context).scale(20);
                        return Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (box.maxHeight > line * 2 + 40) ...[
                              Icon(
                                LucideIcons.inbox,
                                size: 32,
                                color: c.labelQuaternary,
                              ),
                              const SizedBox(height: 8),
                            ],
                            Flexible(
                              child: Text(
                                context.strings.noItems,
                                textAlign: TextAlign.center,
                                style: AppTextStyles.footnote.copyWith(
                                  color: c.labelSecondary,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    )
                  : ListView.builder(
                      padding: EdgeInsets.only(bottom: bottomClearance),
                      itemCount: cards.length,
                      itemBuilder: (context, i) {
                        final todo = cards[i];
                        final (label, color) = _categoryDisplay(todo);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: TodoBoardCard(
                            key: ValueKey(todo.id),
                            todo: todo,
                            now: now,
                            categoryLabel: label,
                            categoryColor: color,
                            onTap: () => _openDetail(todo),
                            onToggleDone: () => _toggleDone(todo),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 620) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < 3; i++) Expanded(child: buildColumn(i)),
              ],
            ),
          );
        }
        return PageView.builder(
          controller: _boardCtrl,
          itemCount: 3,
          itemBuilder: (context, index) => buildColumn(index),
        );
      },
    );
  }
}
