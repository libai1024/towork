import '../models/todo.dart';

enum _Operation { toggle, complete, reschedule, categorize }

class TodoFieldEdit {
  const TodoFieldEdit._(this._operation, {this.dueAt, this.categoryId});

  const TodoFieldEdit.toggleDone() : this._(_Operation.toggle);
  const TodoFieldEdit.complete() : this._(_Operation.complete);
  const TodoFieldEdit.reschedule(DateTime? dueAt)
    : this._(_Operation.reschedule, dueAt: dueAt);
  const TodoFieldEdit.categorize(String? categoryId)
    : this._(_Operation.categorize, categoryId: categoryId);

  final _Operation _operation;
  final DateTime? dueAt;
  final String? categoryId;

  bool includes(Todo todo) =>
      _operation != _Operation.complete || todo.isActive;

  bool changes(Todo todo) => switch (_operation) {
    _Operation.reschedule =>
      todo.dueAt == null
          ? dueAt != null
          : dueAt == null || !todo.dueAt!.isAtSameMomentAs(dueAt!),
    _Operation.categorize => todo.categoryId != categoryId,
    _Operation.toggle || _Operation.complete => includes(todo),
  };

  TodoStatus _status(Todo todo) =>
      _operation == _Operation.toggle && todo.status == TodoStatus.done
      ? TodoStatus.pending
      : TodoStatus.done;

  Map<String, Object?> patch(Todo todo) => switch (_operation) {
    _Operation.reschedule => {
      'due_at': dueAt?.toUtc().toIso8601String(),
      if (dueAt == null && todo.hasRelativeReminders)
        'remind_rules': [
          for (final rule in todo.absoluteReminders) rule.toJson(),
        ],
    },
    _Operation.categorize => {'category_id': categoryId},
    _Operation.toggle || _Operation.complete => {'status': _status(todo).name},
  };

  Todo applyTo(Todo todo, DateTime now) => switch (_operation) {
    _Operation.reschedule => todo.rescheduled(dueAt),
    _Operation.categorize => todo.copyWith(categoryId: categoryId),
    _Operation.toggle || _Operation.complete => todo.copyWith(
      status: _status(todo),
      completedAt: _status(todo) == TodoStatus.done ? now : null,
    ),
  };
}
