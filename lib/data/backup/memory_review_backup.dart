import 'dart:convert';

import '../../domain/models/memory.dart';
import '../../domain/memory/memory_retriever.dart';
import '../../domain/repositories/memory_persistence.dart'
    show MemoryPersistenceFailure;
import 'package_manifest.dart';
import 'package_schema.dart';

typedef ReviewBackupRow = Map<String, Object?>;
typedef ReviewBackupTables = Map<String, List<ReviewBackupRow>>;
typedef ReviewBackupQuery = Future<List<ReviewBackupRow>> Function(
  String table, [
  String order,
]);

/// Entity rows can contain user text. Apply the same scope and tombstone
/// filter as the parent rather than exporting the association table wholesale.
Future<void> snapshotMemoryReviews(
  ReviewBackupTables tables,
  ReviewBackupQuery read,
) async {
  final memories = {for (final m in tables['local_memories']!) m['id']: m};
  final captures = {
    for (final c in tables['capture_log'] ?? const <ReviewBackupRow>[])
      c['capture_id'],
  };
  final records = await read('memory_reviews', 'ORDER BY memory_id');
  final entities = await read(
    'memory_entities',
    'ORDER BY memory_id,entity_type,entity_id',
  );
  tables['memory_reviews'] = [
    for (final r in records)
      if (memories.containsKey(r['memory_id']))
        {
          ...r,
          // Excluding transcripts also excludes their foreign keys.
          if (!captures.contains(r['source_capture_id']))
            'source_capture_id': null,
        },
  ];
  tables['memory_entities'] = [
    for (final e in entities)
      if (memories.containsKey(e['memory_id'])) e,
  ];
}

void validateMemoryReviews(ReviewBackupTables tables) {
  Never bad() =>
      throw const BackupFormatException(BackupFormatException.invalidFormat);
  Never orphan() =>
      throw const BackupFormatException(BackupFormatException.invalidReference);
  final memories = {for (final m in tables['local_memories']!) m['id']};
  final todos = {for (final m in tables['work_todos']!) m['id']};
  final captures = {
    for (final c in tables['capture_log'] ?? const <ReviewBackupRow>[])
      c['capture_id'],
  };
  final checked = <String>{};
  final slots = <(String, String)>{};
  final entries = {for (final m in tables['local_memories']!) m['id']: m};
  for (final row in tables['memory_reviews']!) {
    final id = BackupSchema.requireIdentifier(row['memory_id']);
    if (!memories.contains(id) || !checked.add(id)) orphan();
    final m = entries[id]!;
    if (m.containsKey('topic_key')) {
      final topic = m['topic_key'], scope = m['scope'], aliases = m['aliases'];
      final count = m['use_count'], last = m['last_used_at'];
      final base = m['replaces_id'], version = m['replaces_version'];
      if ((topic != null && topic is! String) ||
          scope is! String ||
          aliases is! String ||
          !const {0, 1}.contains(m['pinned']) ||
          count is! int ||
          count < 0 ||
          (last != null &&
              (last is! int || last.abs() > 8640000000000000000)) ||
          m['superseded_by'] != null ||
          (base == null) != (version == null)) {
        bad();
      }
      if (base != null) {
        BackupSchema.requireIdentifier(base);
        if (base == id ||
            row['status'] != 'pending' ||
            version is! int ||
            version < 1) {
          bad();
        }
      }
      try {
        final list = jsonDecode(aliases);
        if (list is! List ||
            list.any((e) => e is! String) ||
            jsonEncode(MemoryHygiene.normalizeAliases(list.cast<String>())) !=
                aliases ||
            MemoryHygiene.normalizeScope(scope) != scope ||
            MemoryHygiene.normalizeTopicKey(topic as String?) != topic) {
          bad();
        }
      } on FormatException {
        bad();
      } on MemoryPersistenceFailure {
        bad();
      }
      if (row['status'] == 'confirmed' &&
          topic is String &&
          !slots.add((scope, topic))) {
        bad();
      }
    }
    if (!const {'pending', 'confirmed'}.contains(row['status']) ||
        row['updated_at'] is! int) {
      bad();
    }
    for (final field in ['occurred_at', 'reviewed_at']) {
      if (row[field] != null && row[field] is! int) bad();
    }
    if (row['source_todo_id'] != null &&
        !todos.contains(row['source_todo_id'])) {
      orphan();
    }
    if (row['source_capture_id'] != null &&
        !captures.contains(row['source_capture_id'])) {
      orphan();
    }
  }
  // Missing status must not turn an unreviewed import into a trusted fact.
  if (checked.length != memories.length) orphan();
  final identities = <(String, String, String)>{};
  for (final e in tables['memory_entities']!) {
    final id = BackupSchema.requireIdentifier(e['memory_id']);
    if (!checked.contains(id)) orphan();
    final type = e['entity_type'],
        key = e['entity_id'],
        label = e['entity_label'];
    if (type is! String ||
        !MemoryEntityRef.supportedTypes.contains(type) ||
        key is! String ||
        label is! String ||
        label.trim().isEmpty ||
        key.trim().isEmpty ||
        e['created_at'] is! int ||
        !identities.add((id, type, key))) {
      bad();
    }
  }
}
