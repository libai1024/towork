import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../workspace_clock.dart';
import '../workspace_ui_commands.dart';
import '../../domain/models/models.dart';
import '../../domain/workspace/workspace_commands.dart';
import 'todo_view_model.dart';

final asyncTodoCommandsProvider = Provider<AsyncTodoCommands>(
  (ref) => AsyncTodoCommands(
    ref.watch(workspaceUiCommandsProvider),
    ref.watch(workspaceNowProvider),
  ),
);

class AsyncTodoCommands {
  AsyncTodoCommands(this.commands, this.clock);
  final WorkspaceUiCommands commands;
  final DateTime Function() clock;
  Future<TodoMutation> _change(
    TodoMutation Function(TodoViewModel) action,
  ) async {
    final change = await commands.run(
      (t, c) => action(TodoViewModel(todos: t, categories: c, clock: clock)),
    );
    return TodoMutation(count: change.value.count, undo: change.undo);
  }

  Future<TodoMutation> _edit(Iterable<String> ids, TodoFieldEdit edit) async {
    final result = await commands.editTodoFields(ids, edit, clock: clock);
    return TodoMutation(count: result.value, undo: result.undo);
  }

  Future<TodoMutation> toggleDone(String id) =>
      _edit([id], const TodoFieldEdit.toggleDone());
  Future<TodoMutation> complete(Iterable<String> ids) =>
      _edit(ids, const TodoFieldEdit.complete());
  Future<TodoMutation> delete(Iterable<String> ids) =>
      _change((vm) => vm.delete(ids));

  /// Revalidate the full selection before starting the synchronous plan. The
  /// durable command also checks those versions inside its transaction.
  List<Todo> _checked(Iterable<Todo> displayed) {
    final selected = {for (final item in displayed) item.id: item};
    final local = commands.session;
    final fixtures = local != null
        ? null
        : {for (final todo in commands.todos.snapshot) todo.id: todo};
    for (final task in selected.values) {
      if (local != null) {
        final current = local.snapshot.find(WorkspaceEntityKind.todo, task.id);
        if (current != null &&
            !current.isDeleted &&
            current.version == task.version) {
          continue;
        }
      } else if (identical(task, fixtures![task.id])) {
        continue;
      }
      throw WorkspaceFailure(
        WorkspaceFailureCode.versionConflict,
        entityId: task.id,
      );
    }
    return selected.values.toList();
  }

  Future<TodoMutation> editSelection(
    Iterable<Todo> displayed,
    TodoFieldEdit edit,
  ) async {
    final selected = _checked(displayed);
    final categoryId = edit.categoryId;
    if (categoryId != null &&
        commands.categories.byId(categoryId)?.archived != false) {
      throw const WorkspaceFailure(WorkspaceFailureCode.versionConflict);
    }
    return _edit(selected.where(edit.changes).map((t) => t.id), edit);
  }

  /// A card can remain open while a different window edits the task or
  /// archives the destination category. Only save against what was displayed.
  Future<TodoMutation> saveEdit(Todo before, Todo after) async {
    _checked([before]);
    final category = after.categoryId;
    if (after.id != before.id ||
        after.version != before.version ||
        (category != null &&
            category != before.categoryId &&
            commands.categories.byId(category)?.archived != false)) {
      throw const WorkspaceFailure(WorkspaceFailureCode.versionConflict);
    }
    final receipt = await commands.run((draft, _) => draft.updateTodo(after));
    return TodoMutation(count: 1, undo: receipt.undo);
  }

  Future<TodoMutation> deleteSelection(Iterable<Todo> displayed) async =>
      delete(_checked(displayed).map((todo) => todo.id));

  Future<Todo> create({
    required String title,
    String? note,
    TodoPriority priority = TodoPriority.none,
    List<TodoStep> steps = const [],
    List<RemindRule> remindRules = const [],
    String? categoryId,
    DateTime? dueAt,
    TodoStatus status = TodoStatus.pending,
    String? operationId,
  }) async {
    final result = await commands.appendTodo(
      title: title,
      note: note,
      priority: priority,
      steps: steps,
      remindRules: remindRules,
      categoryId: categoryId,
      dueAt: dueAt,
      status: status,
      operationId: operationId,
      clock: clock,
    );
    return result.value;
  }
}
