import 'dart:io';
import 'dart:isolate';

import '../../domain/models/data_table.dart';
import 'export_file.dart';

/// Export a committed row snapshot. Encoding, escaping, and writing large
/// text cells happen outside the UI isolate.
Future<File> exportDataTableCsv({
  required DataTableDef table,
  required Iterable<DataRow> rows,
  required Directory directory,
  DateTime Function()? clock,
}) async {
  final stamp = (clock ?? DateTime.now)().millisecondsSinceEpoch;
  final stem = exportFileStem(table.name, fallback: 'data_table');
  final file = File('${directory.path}/${stem}_$stamp.csv');
  final snapshot = rows.toList(growable: false);
  await directory.create(recursive: true);
  await Isolate.run(() => _write(file, table, snapshot));
  return file;
}

void _write(File file, DataTableDef table, List<DataRow> rows) {
  rows.sort((a, b) {
    final changed = a.updatedAt.compareTo(b.updatedAt);
    return changed != 0 ? changed : a.id.compareTo(b.id);
  });
  writeAtomicExport(file, (writer) {
    final buffer = StringBuffer('\uFEFF');
    buffer.writeAll(table.columns.map((c) => _cell(c.name)), ',');
    buffer.write('\r\n');
    for (final row in rows) {
      if (row.tableId != table.id) throw StateError('Row from another table');
      for (final (i, column) in table.columns.indexed) {
        if (i > 0) buffer.write(',');
        final value = row.values[column.name] ?? '';
        final numeric =
            column.fieldType == DataFieldType.number ||
            column.fieldType == DataFieldType.money;
        buffer.write(_cell(value, numeric: numeric));
        if (buffer.length >= 65536) {
          writer.writeStringSync(buffer.toString());
          buffer.clear();
        }
      }
      buffer.write('\r\n');
    }
    writer.writeStringSync(buffer.toString());
  });
}

final _decimal = RegExp(r'^-?(?:0|[1-9]\d*)(?:\.\d+)?$');
final _formula = RegExp(r'^[\s\u0000-\u0020\uFEFF]*[=+@\-＝＋＠－]|^[\t\r\n]');
final _needsQuotes = RegExp(r'[,"\n\r]');

String _cell(String value, {bool numeric = false}) {
  if (numeric && _decimal.hasMatch(value)) return value;
  // Quoting alone does not keep spreadsheet apps from evaluating text.
  final literal = _formula.hasMatch(value) ? "'$value" : value;
  if (!_needsQuotes.hasMatch(literal)) return literal;
  return '"${literal.replaceAll('"', '""')}"';
}
