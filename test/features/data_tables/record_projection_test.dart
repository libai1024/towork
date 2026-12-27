import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/repositories/data_table_repository.dart';
import 'package:towork/domain/models/data_table.dart';
import 'package:towork/domain/repositories/data_table_bundle.dart';
import 'package:towork/features/data_tables/application/record_projection.dart';

class _CountingStore extends DataTableRepository {
  _CountingStore(DataTableBundle bundle) : super(initial: bundle);
  var reads = 0;

  @override
  List<DataRow> rowsOf(String tableId) {
    reads++;
    return super.rowsOf(tableId);
  }
}

void main() {
  final now = DateTime(2026, 12, 28);
  DataTableDef table(String id, String type) => DataTableDef(
    id: id,
    name: id,
    createdAt: now,
    columns: [DataColumnDef(name: '值', type: type)],
  );

  DataRow row(String id, String? value, int hours) => DataRow(
    id: id,
    tableId: 'a',
    updatedAt: now.add(Duration(hours: hours)),
    source: hours.isOdd ? DataChangeSource.ai : DataChangeSource.manual,
    values: {'值': ?value},
  );

  test('searching reuses the recent order until the table or rows change', () {
    final store = _CountingStore(
      DataTableBundle(
        tables: [table('a', 'text'), table('b', 'text')],
        rows: [row('x', 'Welcome', 1), row('y', 'welCOMe!', 2)],
        logs: [],
      ),
    );
    addTearDown(store.dispose);
    final projection = RecordProjection();
    final recent = projection.read(store, 'a');
    expect(recent.map((r) => r.id), ['y', 'x']);
    for (final word in ['W', 'WE', 'WEL', 'welcome']) {
      final rows = RecordProjection.visible(
        projection.read(store, 'a'),
        store.tableById('a')!,
        query: word,
        source: DataChangeSource.ai,
        order: RowOrder.firstAsc,
      );
      expect(rows.single.id, 'x');
    }
    expect(store.reads, 1);
    store.updateCell('x', '值', '修改');
    expect(projection.read(store, 'a').first.values['值'], '修改');
    expect(projection.read(store, 'b'), isEmpty);
    expect(store.reads, 3);
  });

  for (final type in ['number', 'money']) {
    test(
      '$type sorts by value, keeps blanks last and preserves recent order',
      () {
        final initial = [
          row('a', '10.50', 5),
          row('b', null, 4),
          row('c', '-2', 3),
          row('e', '3.00', 2),
          row('d', '3', 1),
        ];
        Iterable<String> sorted(RowOrder order) => RecordProjection.visible(
          initial,
          table('a', type),
          query: '',
          source: null,
          order: order,
        ).map((r) => r.id);
        expect(sorted(RowOrder.firstAsc), ['c', 'd', 'e', 'a', 'b']);
        expect(sorted(RowOrder.firstDesc), ['a', 'd', 'e', 'c', 'b']);
        expect(sorted(RowOrder.recent), ['a', 'b', 'c', 'e', 'd']);
      },
    );
  }
}
