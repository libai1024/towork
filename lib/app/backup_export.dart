import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local/workspace_data_export.dart';
import '../data/local/workspace_model_codec.dart';
import '../domain/models/models.dart';
import '../domain/workspace/export_section.dart';
import 'local_database_provider.dart';
import 'local_workspace_session.dart';

typedef WorkspaceExportWriter = Future<File> Function(
  Directory directory,
  Set<ExportSection> sections,
);

/// A real workspace must never fall back to the demonstration repositories.
final workspaceExportWriterProvider = Provider<WorkspaceExportWriter?>((ref) {
  if (ref.watch(localWorkspaceSessionProvider) == null) return null;
  final database = ref.watch(localDatabaseProvider.future);
  return (directory, sections) async =>
      WorkspaceDataExport(await database).write(directory, sections: sections);
});

File writeDemoExport(Directory directory, Map<String, Object?> payload) {
  final name = 'towork_backup_${DateTime.now().millisecondsSinceEpoch}.json';
  final file = File('${directory.path}/$name');
  final draft = File('${file.path}.part')..createSync(exclusive: true);
  try {
    draft.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(payload),
      flush: true,
    );
    final decoded = jsonDecode(draft.readAsStringSync());
    if (decoded is! Map<String, Object?> || decoded['app'] != 'ToWork') {
      throw const FormatException('invalid export payload');
    }
    return draft.renameSync(file.path);
  } finally {
    if (draft.existsSync()) draft.deleteSync();
  }
}

/// Demo-only fixture for the settings preview without a local database.
Map<String, Object?> buildDemoExport({
  required List<Todo> todos,
  required List<Category> categories,
  required List<ChatSession> sessions,
  required List<MemoryEntry> memories,
  required List<Report> reports,
  required List<DataTableDef> tables,
  required int dataRows,
}) {
  return {
    'app': 'ToWork',
    'schema': 1,
    'exported_at': DateTime.now().toIso8601String(),
    'todos': [for (final todo in todos) todoWorkspaceData(todo)],
    'categories': [
      for (final category in categories) categoryWorkspaceData(category),
    ],
    'chat_sessions': [
      for (final session in sessions)
        {
          'id': session.id,
          'title': session.title,
          'updated_at': session.updatedAt.toIso8601String(),
        },
    ],
    'memories': [
      for (final memory in memories)
        {'id': memory.id, 'content': memory.content},
    ],
    'reports': [
      for (final report in reports)
        {'id': report.id, 'title': report.title, 'status': report.status.name},
    ],
    'data_tables': [
      for (final table in tables) {'id': table.id, 'name': table.name},
    ],
    'counts': {
      'todos': todos.length,
      'categories': categories.length,
      'chat_sessions': sessions.length,
      'memories': memories.length,
      'reports': reports.length,
      'data_rows': dataRows,
    },
  };
}
