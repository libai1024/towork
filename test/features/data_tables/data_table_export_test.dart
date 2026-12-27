import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:towork/domain/models/data_table.dart';
import 'package:towork/features/data_tables/data_table_export.dart';

void main() {
  test('CSV export escapes values and sanitizes filenames', () async {
    final directory = Directory.systemTemp.createTempSync('towork_csv');
    addTearDown(() => directory.deleteSync(recursive: true));
    final table = DataTableDef(
      id: 'table',
      name: '持仓/明细',
      columns: [
        DataColumnDef(name: '名称', type: 'text'),
        DataColumnDef(name: '备注', type: 'text'),
      ],
      createdAt: DateTime(2026, 10, 1),
    );
    final file = await exportDataTableCsv(
      table: table,
      rows: [
        DataRow(
          id: 'row',
          tableId: 'table',
          values: {'名称': '基金', '备注': '含,逗号和"引号"\n换行'},
          updatedAt: DateTime(2026, 10, 1),
        ),
      ],
      directory: directory,
      clock: () => DateTime.fromMillisecondsSinceEpoch(1234),
    );
    expect(file.path, endsWith('持仓_明细_1234.csv'));
    final bytes = await file.readAsBytes();
    expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
    final text = await file.readAsString();
    expect(text, contains('"含,逗号和""引号""\n换行"'));
  });
  Future<Directory> folder() async {
    final dir = await Directory.systemTemp.createTemp('towork_csv_');
    addTearDown(() => dir.delete(recursive: true));
    return dir;
  }

  DataTableDef table({String name = '库存'}) => DataTableDef(
    id: 't',
    name: name,
    columns: [
      DataColumnDef(name: '=标题', type: 'text'),
      DataColumnDef(name: '金额', type: 'money'),
      DataColumnDef(name: '余量', type: 'number'),
    ],
    createdAt: DateTime(2026),
  );
  DataRow row(
    String key,
    String text, {
    String amount = '-123.40',
    String count = '-2',
  }) => DataRow(
    id: key,
    tableId: 't',
    values: {'=标题': text, '金额': amount, '余量': count},
    updatedAt: DateTime(2026),
  );

  test(
    'text and headers stay literal while negative numeric cells remain numbers',
    () async {
      final file = await exportDataTableCsv(
        table: table(),
        directory: await folder(),
        rows: [
          row('a', '=1+1'),
          row('b', ' +100'),
          row('c', '@tag'),
          row('d', '-12'),
          row('e', '\t编号', amount: '-1+2', count: '=3'),
          row('f', ' =说明,"A"'),
          row('g', '普通文本'),
        ],
      );
      final text = await file.readAsString();
      expect(text.trimRight().split(RegExp(r'\r?\n')), [
        "'=标题,金额,余量",
        "'=1+1,-123.40,-2",
        "' +100,-123.40,-2",
        "'@tag,-123.40,-2",
        "'-12,-123.40,-2",
        "'\t编号,'-1+2,'=3",
        "\"' =说明,\"\"A\"\"\",-123.40,-2",
        '普通文本,-123.40,-2',
      ]);
    },
  );

  test(
    'long names are shortened as whole characters within a byte budget',
    () async {
      final dir = await folder();
      final source = '🔬研究组🧑🏽‍💻' * 22;
      final file = await exportDataTableCsv(
        table: table(name: source),
        directory: dir,
        rows: [],
        clock: () => DateTime.fromMillisecondsSinceEpoch(42),
      );
      final name = file.uri.pathSegments.last;
      expect(utf8.encode(name).length, lessThanOrEqualTo(255));
      expect(name, endsWith('_42.csv'));
      final stem = name.substring(0, name.length - '_42.csv'.length);
      expect(stem, isNotEmpty);
      expect(source, startsWith(stem));
      expect(stem, isNot(endsWith('\u200d')));
    },
  );

  test('failed reads and collisions do not publish partial or overwrite earlier exports', () async {
    final dir = await folder();
    DateTime clock() => DateTime.fromMillisecondsSinceEpoch(42);
    Iterable<DataRow> fail() sync* {
      yield row('a', '第一条');
      throw StateError('failed batch');
    }

    await expectLater(
      exportDataTableCsv(
        table: table(),
        rows: fail(),
        directory: dir,
        clock: clock,
      ),
      throwsStateError,
    );
    expect(dir.listSync(), isEmpty);
    final first = await exportDataTableCsv(
      table: table(),
      rows: [row('a', '第一条')],
      directory: dir,
      clock: clock,
    );
    await expectLater(
      exportDataTableCsv(
        table: table(),
        rows: [row('b', '第二条')],
        directory: dir,
        clock: clock,
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(await first.readAsString(), contains('第一条'));
    expect(dir.listSync().single.path, first.path);
  });
  test(
    'multi-chunk rows have a stable order and stay with their table',
    () async {
      final dir = await folder();
      final original = [row('b', '最后一行'), row('a', '首行${'很长' * 34000}')];
      final file = await exportDataTableCsv(
        table: table(),
        rows: original,
        directory: dir,
      );
      final text = await file.readAsString();
      expect(text.indexOf('首行'), lessThan(text.indexOf('最后一行')));
      expect(text, contains('首行${'很长' * 34000},-123.40,-2\r\n最后一行'));
      expect(original.first.id, 'b');
      final foreign = DataRow(
        id: 'x',
        tableId: 'other',
        values: {},
        updatedAt: DateTime(2026),
      );
      await expectLater(
        exportDataTableCsv(
          table: table(),
          rows: [...original, foreign],
          directory: dir,
          clock: () => DateTime.utc(2026),
        ),
        throwsStateError,
      );
      expect(dir.listSync().single.path, file.path);
    },
  );
}
