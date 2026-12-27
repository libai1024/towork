import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../../domain/workspace/export_section.dart';
import 'app_database.dart';

typedef _Records = Map<String, List<Map<String, Object?>>>;

/// A readable local data export. Only selected business tables are read.
/// Credentials, receipts, pending runs, attachments and logs have no path to
/// the serializer. No file I/O runs inside the SQLite transaction.
class WorkspaceDataExport {
  const WorkspaceDataExport(this._db);

  final AppDatabase _db;

  Future<File> write(
    Directory directory, {
    required Set<ExportSection> sections,
    DateTime? at,
  }) async {
    if (sections.isEmpty) throw ArgumentError('Empty export');
    final selected = Set.of(sections);
    final time = (at ?? DateTime.now()).toUtc();
    final rows = await _db.transaction(() => _read(selected));
    return _writeInBackground(directory.path, time, rows);
  }

  Future<_Records> _read(Set<ExportSection> sections) async {
    final records = <String, List<Map<String, Object?>>>{};

    Future<void> read(String key, String sql) async {
      final rows = await _db.customSelect(sql).get();
      records[key] = [for (final row in rows) row.data];
    }

    // These six tables use the same validated, versioned workspace envelope.
    for (final entry in {
      if (sections.contains(ExportSection.tasks)) ...{
        'todos': 'work_todos',
        'categories': 'work_categories',
        'todo_series': 'work_todo_series',
      },
      if (sections.contains(ExportSection.tables)) ...{
        'table_types': 'work_table_types',
        'data_tables': 'work_data_tables',
        'data_rows': 'work_data_rows',
      },
    }.entries) {
      await read(
        entry.key,
        'SELECT id, version, payload, created_at, updated_at '
        'FROM ${entry.value} WHERE deleted_at IS NULL ORDER BY id',
      );
    }
    if (sections.contains(ExportSection.reports)) {
      await read(
        'reports',
        'SELECT id, kind, start_at, end_at, timezone, snapshot, status, '
            'summary, created_at, updated_at FROM local_reports ORDER BY start_at, id',
      );
    }
    if (sections.contains(ExportSection.chatTitles)) {
      await read(
        'chat_sessions',
        'SELECT id, title, created_at, updated_at FROM chat_conversations '
            'WHERE deleted_at IS NULL ORDER BY created_at, id',
      );
    }
    if (sections.contains(ExportSection.memories)) {
      await read(
        'memories',
        'SELECT id, kind_id, content, expires_at, created_at, updated_at '
            'FROM local_memories WHERE deleted_at IS NULL ORDER BY created_at, id',
      );
    }
    return records;
  }
}

Future<File> _writeInBackground(
  String directory,
  DateTime time,
  _Records rows,
) async {
  final path = await Isolate.run(() => _write(directory, time, rows));
  return File(path);
}

Map<String, Object?> _record(Map<String, Object?> row) => {
  for (final MapEntry(:key, :value) in row.entries)
    if (key == 'payload' || key == 'snapshot')
      key: jsonDecode(value! as String) as Map<String, Object?>
    else if (key.endsWith('_at') && value is int)
      key: DateTime.fromMicrosecondsSinceEpoch(
        value,
        isUtc: true,
      ).toIso8601String()
    else
      key: value,
};

String _write(String directory, DateTime time, _Records rows) {
  final path = '$directory/towork_data_${time.microsecondsSinceEpoch}.json';
  final file = File(path);
  if (file.existsSync()) {
    throw const FileSystemException('Export already exists');
  }
  final draft = File('$path.part')..createSync(exclusive: true);
  try {
    final writer = draft.openSync(mode: FileMode.writeOnly);
    try {
      final header = <String, Object?>{
        'app': 'ToWork',
        'format': 'towork_data_export',
        'schema': 2,
        'exported_at': time.toIso8601String(),
        'counts': {for (final e in rows.entries) e.key: e.value.length},
      };
      final buffer = StringBuffer('{');
      for (final item in header.entries) {
        if (buffer.length > 1) buffer.write(',');
        buffer.write('\n  ${jsonEncode(item.key)}: ${jsonEncode(item.value)}');
      }
      // Keep memory bounded when serializing long tables: encode and flush
      // whole records instead of building and parsing a second giant JSON tree.
      for (final group in rows.entries) {
        buffer.write(',\n  ${jsonEncode(group.key)}: [');
        for (final (index, row) in group.value.indexed) {
          if (index > 0) buffer.write(',');
          buffer.write('\n    ${jsonEncode(_record(row))}');
          if (buffer.length >= 65536) {
            writer.writeStringSync(buffer.toString());
            buffer.clear();
          }
        }
        buffer.write('\n  ]');
      }
      buffer.writeln('\n}');
      writer.writeStringSync(buffer.toString());
      writer.flushSync();
    } finally {
      writer.closeSync();
    }
    return draft.renameSync(path).path;
  } finally {
    if (draft.existsSync()) draft.deleteSync();
  }
}
