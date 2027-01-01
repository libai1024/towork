import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local/workspace_model_codec.dart';
import '../workspace_clock.dart';
import '../workspace_ui_commands.dart';
import '../../domain/models/models.dart';
import '../../domain/recurrence/recurrence_plans.dart';
import '../../domain/workspace/append_todo.dart';
import '../../domain/workspace/workspace_commands.dart';
import '../../domain/workspace/workspace_validation.dart';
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
    String? repeatRule,
    String? repeatTimezone,
    RoutineConfig? routine,
    TodoStatus status = TodoStatus.pending,
    String? operationId,
  }) async {
    if (repeatRule != null) {
      final id = operationId ?? newWorkspaceId('create');
      final now = clock();
      final effectiveDue = dueAt ?? defaultTodoDeadline(now);
      final zone = repeatTimezone ?? 'Asia/Shanghai';
      final local = commands.session;
      final base = AppendTodo(
        operationId: id,
        title: title,
        note: note,
        priority: priority,
        status: status,
        steps: steps,
        remindRules: remindRules,
        categoryId: categoryId,
        dueAt: effectiveDue,
      );
      if (local != null) {
        final snapshot = local.activeOnly
            ? await local.store.load()
            : local.snapshot;
        final anchorUtc = effectiveDue.toUtc();
        final nowUtc = now.toUtc();
        final through = (anchorUtc.isAfter(nowUtc) ? anchorUtc : nowUtc).add(
          const Duration(days: 90),
        );
        final cmd = RecurrencePlans(snapshot, now: nowUtc).create(
          {...base.patch, 'sort_order': snapshot.todos.length},
          todoId: base.entityId,
          rule: repeatRule,
          timezone: zone,
          operationId: id,
          through: through,
          routine: routine,
        );
        final receipt = await local.execute(cmd);
        final created = receipt.affected.firstWhere(
          (e) => e.kind == WorkspaceEntityKind.todo && e.id == base.entityId,
        );
        return workspaceTodo(created);
      }
      final change = await commands.run((t, _) {
        final data = applyWorkspacePatch(base.kind, null, {
          ...base.patch,
          'repeat_rule': repeatRule,
          'repeat_timezone': zone,
          'sort_order': t.snapshot.length,
        }, now);
        final todo = workspaceTodo(
          WorkspaceEntity(
            kind: base.kind,
            id: base.entityId,
            version: 0,
            data: data,
            createdAt: now,
            updatedAt: now,
          ),
        );
        t.insertRaw(todo);
        return todo;
      }, operationId: id);
      return change.value;
    }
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
