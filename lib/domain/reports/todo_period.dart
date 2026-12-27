import '../models/todo.dart';
import 'report_documents.dart';

/// The FC5 definition used by both the live chart and frozen report snapshots.
/// A task created earlier can be completed in this period. Its completion
/// belongs in the numerator even if no tasks were created in this window.
class TodoPeriod {
  TodoPeriod({required this.startAt, required this.endAt});

  /// Inclusive start and exclusive end, expressed as Unix microseconds.
  final int startAt, endAt;

  int _created = 0, _completed = 0, _openAtEnd = 0;
  int get created => _created;
  int get completed => _completed;
  int get openAtEnd => _openAtEnd;

  bool contains(DateTime instant) {
    final time = instant.microsecondsSinceEpoch;
    return time >= startAt && time < endAt;
  }

  /// Return this task's contribution for per-week and per-category breakdowns.
  ({bool created, bool completed, bool open}) add({
    required DateTime createdAt,
    required TodoStatus status,
    required DateTime? completedAt,
  }) {
    final created = contains(createdAt);
    final completed =
        status == TodoStatus.done &&
        completedAt != null &&
        contains(completedAt);
    final open =
        (status == TodoStatus.pending || status == TodoStatus.inProgress) &&
        createdAt.microsecondsSinceEpoch < endAt;
    if (created) _created++;
    if (completed) _completed++;
    if (open) _openAtEnd++;
    return (created: created, completed: completed, open: open);
  }

  ReportRate get rate => ReportRate(
    numerator: completed,
    denominator: completed + openAtEnd,
    label: '完成数 ÷（周期内完成 + 期末仍未完成且未取消）；重复待办按已生成实例计；取消不计完成',
  );
}
