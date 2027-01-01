import '../models/todo.dart';
import 'report_documents.dart';

/// The dates needed to compute FC5. The same events feed both windows.
class TodoEvents {
  const TodoEvents({
    required this.createdAt,
    required this.status,
    this.dueAt,
    this.completedAt,
    this.cancelledAt,
    this.recurring = false,
  });

  factory TodoEvents.fromTodo(Todo todo) => TodoEvents(
    createdAt: todo.createdAt,
    status: todo.status,
    dueAt: todo.dueAt,
    completedAt: todo.completedAt,
    cancelledAt: todo.cancelledAt,
    recurring: todo.seriesId != null,
  );

  final DateTime createdAt;
  final TodoStatus status;
  final DateTime? dueAt, completedAt, cancelledAt;
  final bool recurring;

  DateTime get newAt => recurring ? dueAt ?? createdAt : createdAt;
}

/// FC5 v2. All comparisons use instants inside a half-open calendar window.
class TodoPeriod {
  TodoPeriod({required this.startAt, required this.endAt});
  final int startAt, endAt;
  int _created = 0, _completed = 0, _open = 0, _carried = 0;
  int _due = 0, _doneByEnd = 0, _cancelled = 0, _unknown = 0;

  int get created => _created;
  int get completed => _completed;
  int get openAtEnd => _open;
  int get carried => _carried;
  int get cancelled => _cancelled;
  int get unknownCancellations => _unknown;

  bool _beforeEnd(DateTime at) => at.microsecondsSinceEpoch < endAt;
  bool _contains(DateTime at) =>
      at.microsecondsSinceEpoch >= startAt && _beforeEnd(at);

  ({bool created, bool completed}) add(TodoEvents item) {
    if (!_beforeEnd(item.createdAt)) return (created: false, completed: false);
    final created = _contains(item.newAt);
    if (created) _created++;
    final done = item.status == TodoStatus.done ? item.completedAt : null;
    final completed = done != null && _contains(done);
    if (completed) _completed++;
    // A pre-generated occurrence can be finished early. Only its actual
    // completion belongs to this window, never the future slot itself.
    final cancel = item.cancelledAt;
    if (item.status == TodoStatus.cancelled &&
        cancel != null &&
        _contains(cancel)) {
      _cancelled++;
    }
    final contribution = (created: created, completed: completed);
    if (!_beforeEnd(item.newAt)) return contribution;
    if (item.status == TodoStatus.cancelled) {
      if (cancel == null) _unknown++;
      if (cancel == null || _beforeEnd(cancel)) return contribution;
    }
    final finished = done != null && _beforeEnd(done);
    if (!finished) _open++;
    final due = item.dueAt;
    if (due == null || !_beforeEnd(due)) return contribution;
    if (!finished) _carried++;
    if (_contains(due)) {
      _due++;
      if (finished) _doneByEnd++;
    }
    return contribution;
  }

  ReportRate get rate => ReportRate(
    numerator: _doneByEnd,
    denominator: _due,
    label: 'v2 本期到期且期末前未取消的事项中，期末前已完成的占比',
  );
}
