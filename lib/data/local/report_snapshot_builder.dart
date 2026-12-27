import '../../domain/models/todo.dart';
import '../../domain/reports/todo_period.dart';
import '../../domain/reports/report_documents.dart';
import '../../domain/workspace/workspace_commands.dart';

/// Builds the frozen metrics of one report period from a committed workspace
/// snapshot. Window checks are UTC instant comparisons on [startAt, endAt).
///
/// 口径 (frozen, FC5):
/// - created: todo created_at falls in the window (all statuses, instances
///   of recurring series count as todos).
/// - completed: status done AND completed_at in window. Cancelled never counts.
/// - completion denominator: completed_in_window + still-open at end (pending
///   or inProgress, created before end). The rate always stores its own
///   numerator/denominator/label so no later view re-derives it.
/// - overdue at end: open at end with due_at before endAt.
/// - previous window metrics are computed identically for deltas.
class ReportSnapshotBuilder {
  const ReportSnapshotBuilder._();

  static DateTime? _parse(Object? value) =>
      value == null ? null : DateTime.parse(value as String);

  static ReportMetrics build({
    required WorkspaceSnapshot snapshot,
    required String nickname,
    required int startAt,
    required int endAt,
    required int previousStartAt,
    required Iterable<String> categoryIds,
    int dataRowsTotal = 0,
    int dataRowsCreated = 0,
  }) {
    final core = TodoPeriod(startAt: startAt, endAt: endAt);
    final previous = TodoPeriod(startAt: previousStartAt, endAt: startAt);
    final byCategoryRaw = <String, (int created, int completed)>{};
    var cancelledInWindow = 0, overdueAtEnd = 0;
    for (final todo in snapshot.todos) {
      final status = TodoStatus.values.byName(todo.data['status']! as String);
      final completedAt = status == TodoStatus.done
          ? _parse(todo.data['completed_at'])
          : null;
      final item = core.add(
        createdAt: todo.createdAt,
        status: status,
        completedAt: completedAt,
      );
      previous.add(
        createdAt: todo.createdAt,
        status: status,
        completedAt: completedAt,
      );
      if (status == TodoStatus.cancelled && core.contains(todo.updatedAt)) {
        cancelledInWindow++;
      }
      if (item.open) {
        final due = _parse(todo.data['due_at']);
        if (due != null && due.microsecondsSinceEpoch < endAt) overdueAtEnd++;
      }
      if (item.created || item.completed) {
        final key = todo.data['category_id'] as String? ?? '';
        final entry = byCategoryRaw[key] ?? (0, 0);
        byCategoryRaw[key] = (
          entry.$1 + (item.created ? 1 : 0),
          entry.$2 + (item.completed ? 1 : 0),
        );
      }
    }

    final categories = {
      for (final entity in snapshot.categories)
        entity.id: (
          entity.data['name']! as String,
          entity.data['color_value']! as int,
        ),
    };
    final byCategory = <ReportCategoryMetric>[
      for (final id in categoryIds)
        if (categories.containsKey(id))
          ReportCategoryMetric(
            id: id,
            name: categories[id]!.$1,
            colorValue: categories[id]!.$2,
            created: byCategoryRaw[id]?.$1 ?? 0,
            completed: byCategoryRaw[id]?.$2 ?? 0,
          ),
      if (categoryIds.contains('') || byCategoryRaw.containsKey(''))
        ReportCategoryMetric(
          id: '',
          name: '未分类',
          colorValue: 0xff808080,
          created: byCategoryRaw['']?.$1 ?? 0,
          completed: byCategoryRaw['']?.$2 ?? 0,
        ),
    ]..sort((a, b) => b.completed.compareTo(a.completed));

    return ReportMetrics(
      created: core.created,
      completed: core.completed,
      cancelledInWindow: cancelledInWindow,
      openAtEnd: core.openAtEnd,
      overdueAtEnd: overdueAtEnd,
      completion: core.rate,
      byCategory: byCategory,
      previousCompleted: previous.completed,
      previousCompletion: previous.rate,
      dataRowsTotal: dataRowsTotal,
      dataRowsCreated: dataRowsCreated,
      nickname: nickname,
    );
  }
}
