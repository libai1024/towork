import '../../../domain/models/data_table.dart';
import '../../../domain/repositories/data_table_store.dart';

enum RowOrder { recent, firstAsc, firstDesc }

/// [DataTableStore.rowsOf] sorts the whole table. Keep a single recent
/// projection while typing, and sort only filtered copies for field order.
class RecordProjection {
  List<DataRow>? _snapshot;
  String? _tableId;
  List<DataRow> _recent = const [];

  List<DataRow> read(DataTableStore store, String tableId) {
    final rows = store.snapshot.rows;
    if (!identical(_snapshot, rows) || _tableId != tableId) {
      _snapshot = rows;
      _tableId = tableId;
      _recent = List.unmodifiable(store.rowsOf(tableId));
    }
    return _recent;
  }

  static List<DataRow> visible(
    List<DataRow> recent,
    DataTableDef table, {
    required String query,
    required DataChangeSource? source,
    required RowOrder order,
  }) {
    final term = query.toLowerCase();
    if (term.isEmpty && source == null && order == RowOrder.recent) {
      return recent;
    }
    final rows = recent.where((row) {
      if (source != null && row.source != source) return false;
      return term.isEmpty ||
          row.values.values.any((v) => v.toLowerCase().contains(term));
    }).toList();
    if (order == RowOrder.recent || table.columns.isEmpty) return rows;
    final first = table.columns.first;
    final numeric =
        first.fieldType == DataFieldType.number ||
        first.fieldType == DataFieldType.money;
    final numbers = numeric
        ? {
            for (final row in rows)
              row.id: num.tryParse(row.values[first.name] ?? ''),
          }
        : null;
    rows.sort((a, b) {
      final left = a.values[first.name] ?? '';
      final right = b.values[first.name] ?? '';
      if (left.isEmpty && right.isEmpty) return a.id.compareTo(b.id);
      if (left.isEmpty) return 1;
      if (right.isEmpty) return -1;
      final x = numbers?[a.id], y = numbers?[b.id];
      final cmp = x != null && y != null
          ? x.compareTo(y)
          : left.compareTo(right);
      if (cmp == 0) return a.id.compareTo(b.id);
      return order == RowOrder.firstAsc ? cmp : -cmp;
    });
    return rows;
  }
}
