import 'dart:convert';
import 'dart:typed_data';

import '../../domain/recurrence/recurrence_schedule.dart';
import '../../domain/reports/report_documents.dart';
import '../../domain/settings/app_preferences.dart';
import '../../domain/settings/local_profile.dart';
import '../../domain/workspace/workspace_commands.dart';
import '../local/report_archive_migration.dart';
import 'package_entity_validator.dart';
import 'package_manifest.dart';
import 'package_schema.dart';
import 'capture_backup.dart';
import 'memory_review_backup.dart';
import 'package_scope_validator.dart';

export 'package_scope_validator.dart' show ExpectedAttachmentFile;

/// Validated, normalized table rows and expected attachment binaries.
class ValidatedBackupData {
  const ValidatedBackupData({
    required this.tables,
    required this.expectedAttachments,
  });

  final Map<String, List<Map<String, Object?>>> tables;
  final Map<String, ExpectedAttachmentFile> expectedAttachments;
}

/// Validates logical table allowlists, column schemas, domain invariants,
/// scope exclusions and cross-table foreign keys without executing external SQL.
abstract final class PackageValidator {
  static Never _badFormat() =>
      throw const BackupFormatException(BackupFormatException.invalidFormat);

  static Never _badRef() =>
      throw const BackupFormatException(BackupFormatException.invalidReference);

  static int _reqInt(Map<String, Object?> row, String key, {int? min}) {
    final v = row[key];
    if (v is! int || (min != null && v < min)) _badFormat();
    return v;
  }

  static int? _optInt(Map<String, Object?> row, String key) {
    final v = row[key];
    if (v != null && v is! int) _badFormat();
    return v as int?;
  }

  static String _reqStr(Map<String, Object?> row, String key) {
    final v = row[key];
    if (v is! String) _badFormat();
    return v;
  }

  static String? _optStr(Map<String, Object?> row, String key) {
    final v = row[key];
    if (v != null && v is! String) _badFormat();
    return v as String?;
  }

  static Map<String, Object?> _decodeJsonObject(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<Object?, Object?>) _badFormat();
      return <String, Object?>{
        for (final e in decoded.entries)
          (e.key is String ? e.key! as String : _badFormat()): e.value,
      };
    } on FormatException {
      _badFormat();
    }
  }

  static String _decodeUtf8(Uint8List bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      _badFormat();
    }
  }

  static ValidatedBackupData validate({
    required BackupManifest manifest,
    required Map<String, Uint8List> tableFileBytes,
    required Set<String> archiveAttachmentPaths,
  }) {
    final inScope = BackupSchema.inScopeTables(
      schemaVersion: manifest.schemaVersion,
      conversations: manifest.conversations,
      memories: manifest.memories,
      captures: manifest.captures,
    );
    final inScopeSet = inScope.toSet();
    final tables = <String, List<Map<String, Object?>>>{};

    for (final entry in tableFileBytes.entries) {
      if (!entry.key.startsWith('tables/') || !entry.key.endsWith('.json')) {
        _badFormat();
      }
      final name = entry.key.substring(7, entry.key.length - 5);
      if (!inScopeSet.contains(name)) _badFormat();
      final doc = _decodeJsonObject(_decodeUtf8(entry.value));
      if (doc.length != 3 ||
          doc['table'] != name ||
          doc['schema_version'] != manifest.schemaVersion ||
          doc['rows'] is! List<Object?>) {
        _badFormat();
      }
      final rawRows = doc['rows']! as List<Object?>;
      if (rawRows.length != manifest.counts[name]) _badFormat();
      final columns = BackupSchema.columnsFor(name, manifest.schemaVersion);
      final colSet = columns.toSet();
      final parsedRows = <Map<String, Object?>>[];
      for (final item in rawRows) {
        if (item is! Map<Object?, Object?> ||
            item.length != columns.length ||
            item.keys.any((k) => k is! String || !colSet.contains(k))) {
          _badFormat();
        }
        parsedRows.add(<String, Object?>{
          for (final col in columns) col: item[col],
        });
      }
      tables[name] = parsedRows;
    }

    for (final table in BackupSchema.whitelistedTables(
      manifest.schemaVersion,
    )) {
      final expectedCount = manifest.counts[table] ?? 0;
      if (!inScopeSet.contains(table)) {
        if (expectedCount != 0) _badFormat();
        continue;
      }
      final rows = tables[table];
      if (rows == null) {
        if (expectedCount != 0) _badFormat();
        tables[table] = const <Map<String, Object?>>[];
      } else if (rows.length != expectedCount) {
        _badFormat();
      }
    }

    _validateProfileAndPreferences(manifest, tables);
    final entities = PackageEntityValidator.validateEntities(tables);
    final operationIds = _validateOperations(tables, entities);
    validateCaptureBackup(tables);
    if (manifest.schemaVersion >= 18 && manifest.memories) {
      validateMemoryReviews(tables);
    }
    _validateReports(manifest.schemaVersion, tables);
    final expectedAttachments = PackageScopeValidator.validateAttachments(
      manifest: manifest,
      tables: tables,
      archiveAttachmentPaths: archiveAttachmentPaths,
      entities: entities,
    );
    PackageScopeValidator.validateConversationsAndMemories(
      manifest: manifest,
      tables: tables,
      operationIds: operationIds,
      attachmentRowsById: <String, Map<String, Object?>>{
        for (final r in tables['local_attachments']!) r['id']! as String: r,
      },
      entities: entities,
    );
    return ValidatedBackupData(
      tables: tables,
      expectedAttachments: expectedAttachments,
    );
  }

  static void _validateProfileAndPreferences(
    BackupManifest manifest,
    Map<String, List<Map<String, Object?>>> tables,
  ) {
    final profiles = tables['local_profiles']!;
    if (profiles.length != 1) _badFormat();
    final profile = profiles.single;
    if (_reqInt(profile, 'singleton_id') != 1 ||
        BackupSchema.requireIdentifier(profile['local_user_id']) !=
            manifest.userId) {
      _badFormat();
    }
    _reqInt(profile, 'version', min: 1);
    _reqInt(profile, 'created_at', min: 0);
    final nickname = _reqStr(profile, 'nickname');
    try {
      if (normalizeNickname(nickname) != nickname) _badFormat();
    } on ProfileFailure {
      _badFormat();
    }

    final prefs = tables['app_preference_rows']!;
    if (prefs.length > 1) _badFormat();
    if (prefs.isNotEmpty) {
      final row = prefs.single;
      if (_reqInt(row, 'singleton_id') != 1) _badFormat();
      final version = _reqInt(row, 'version', min: 1);
      final payload = _decodeJsonObject(_reqStr(row, 'payload'));
      try {
        AppPreferences.fromJson(payload, version: version);
      } on PreferenceFailure {
        _badFormat();
      }
    }
  }

  static Set<String> _validateOperations(
    Map<String, List<Map<String, Object?>>> tables,
    Map<String, WorkspaceEntity> entities,
  ) {
    final ids = <String>{};
    final undoRefs = <String>[];
    final knownTables = <String>{
      for (final e in entities.values)
        if (e.kind == WorkspaceEntityKind.dataTable) e.id,
    };
    final seenHistoryTables = <String>{};

    for (final row in tables['workspace_operations']!) {
      final opId = BackupSchema.requireIdentifier(row['operation_id']);
      if (!ids.add(opId)) _badFormat();
      if (!BackupSchema.isSha256Hex(_reqStr(row, 'request_digest'))) {
        _badFormat();
      }
      final source = _reqStr(row, 'source');
      if (!const <String>{'manual', 'agent', 'system'}.contains(source)) {
        _badFormat();
      }
      final undoOf = _optStr(row, 'undo_of');
      if (undoOf != null) {
        BackupSchema.requireIdentifier(undoOf);
        undoRefs.add(undoOf);
      }
      _reqInt(row, 'committed_at');
      late final WorkspaceReceipt receipt;
      try {
        receipt = WorkspaceReceipt.fromJson(
          _decodeJsonObject(_reqStr(row, 'receipt')),
        );
      } on Object {
        _badFormat();
      }
      if (receipt.operationId != opId) _badFormat();
      for (final ref in receipt.undoOf) {
        BackupSchema.requireIdentifier(ref);
        undoRefs.add(ref);
      }
      late final List<Object?> rawChanges;
      try {
        final decoded = jsonDecode(_reqStr(row, 'changes'));
        if (decoded is! List<Object?>) _badFormat();
        rawChanges = decoded;
      } on FormatException {
        _badFormat();
      }
      if (rawChanges.length != receipt.affected.length) _badFormat();
      for (final item in rawChanges) {
        if (item is! Map<Object?, Object?> ||
            !item.containsKey('before') ||
            !item.containsKey('after')) {
          _badFormat();
        }
        try {
          if (item['before'] != null) {
            WorkspaceEntity.fromJson(
              (item['before']! as Map<Object?, Object?>)
                  .cast<String, Object?>(),
            );
          }
          final after = WorkspaceEntity.fromJson(
            (item['after']! as Map<Object?, Object?>).cast<String, Object?>(),
          );
          if (after.kind == WorkspaceEntityKind.dataTable) {
            seenHistoryTables.add(after.id);
          } else if (after.kind == WorkspaceEntityKind.dataRow) {
            final tableId = after.data['table_id'];
            if (tableId is! String ||
                (!seenHistoryTables.contains(tableId) &&
                    !knownTables.contains(tableId))) {
              _badRef();
            }
          }
        } on BackupFormatException {
          rethrow;
        } on Object {
          _badFormat();
        }
      }
    }
    for (final ref in undoRefs) {
      if (!ids.contains(ref)) _badRef();
    }
    return ids;
  }

  static void _validateReports(
    int schemaVersion,
    Map<String, List<Map<String, Object?>>> tables,
  ) {
    final reportsById = <String, ReportDocument>{};
    for (final row in tables['local_reports']!) {
      final id = BackupSchema.requireIdentifier(row['id']);
      if (reportsById.containsKey(id)) _badFormat();
      final startAt = _reqInt(row, 'start_at');
      final endAt = _reqInt(row, 'end_at');
      if (startAt >= endAt) _badFormat();
      _reqInt(row, 'created_at');
      _reqInt(row, 'updated_at');
      final tz = _reqStr(row, 'timezone');
      try {
        RecurrenceTimeZones.location(tz);
      } on FormatException {
        _badFormat();
      }
      _optStr(row, 'summary');
      _optStr(row, 'template_id');
      if (schemaVersion >= 14) {
        final periodState = _reqStr(row, 'period_state');
        if (periodState != 'draft' && periodState != 'finalized') _badFormat();
        final revision = _reqInt(row, 'revision', min: 1);
        _reqInt(row, 'metrics_version', min: 1);
        final metricsHash = _reqStr(row, 'metrics_hash');
        if (metricsHash.isNotEmpty && !BackupSchema.isSha256Hex(metricsHash)) {
          _badFormat();
        }
        final summaryHash = _optStr(row, 'summary_hash');
        if (summaryHash != null && !BackupSchema.isSha256Hex(summaryHash)) {
          _badFormat();
        }
        final summaryRev = _optInt(row, 'summary_revision');
        if (summaryRev != null && (summaryRev < 1 || summaryRev > revision)) {
          _badFormat();
        }
      }
      try {
        reportsById[id] = ReportDocument.fromJson(row);
      } on Object {
        _badFormat();
      }
    }

    if (schemaVersion >= 14) {
      final periodKeys = <String>{};
      final periodReportIds = <String>{};
      for (final row in tables['report_periods']!) {
        final key = _reqStr(row, 'period_key');
        final reportId = BackupSchema.requireIdentifier(row['report_id']);
        if (!periodKeys.add(key) || !periodReportIds.add(reportId)) {
          _badFormat();
        }
        final doc = reportsById[reportId];
        if (doc == null) _badRef();
        if (doc.kind == ReportPeriodKind.custom ||
            reportPeriodKey(doc.kind, doc.startAt, doc.timezone) != key) {
          _badFormat();
        }
      }

      // Several v13 report IDs may share one period. Each natural period
      // must still have a current version, or reopening creates a duplicate.
      for (final doc in reportsById.values) {
        if (doc.kind != ReportPeriodKind.custom &&
            !periodKeys.contains(
              reportPeriodKey(doc.kind, doc.startAt, doc.timezone),
            )) {
          _badRef();
        }
      }
      final archivedCounts = <String, int>{};
      final revKeys = <String>{};
      final revOps = <String>{};
      for (final row in tables['report_revisions']!) {
        final reportId = BackupSchema.requireIdentifier(row['report_id']);
        final revision = _reqInt(row, 'revision', min: 1);
        final opId = _reqStr(row, 'operation_id').trim();
        if (opId.isEmpty ||
            opId.length > 128 ||
            !revKeys.add('$reportId:$revision') ||
            !revOps.add(opId)) {
          _badFormat();
        }
        final parent = reportsById[reportId];
        if (parent == null) _badRef();
        if (revision >= parent.revision || parent.isDraft) _badFormat();
        archivedCounts.update(
          reportId,
          (count) => count + 1,
          ifAbsent: () => 1,
        );
        try {
          final payload = _decodeJsonObject(_reqStr(row, 'document'));
          final doc = ReportDocument.fromJson(payload);
          if (doc.id != reportId ||
              payload['revision'] != revision ||
              payload['period_state'] != 'finalized' ||
              doc.kind != parent.kind ||
              doc.startAt != parent.startAt ||
              doc.endAt != parent.endAt ||
              doc.timezone != parent.timezone) {
            _badFormat();
          }
        } on Object {
          _badFormat();
        }
      }
      // Unique revision numbers in [1, current) must form a complete chain.
      for (final doc in reportsById.values) {
        if ((archivedCounts[doc.id] ?? 0) != doc.revision - 1) _badRef();
      }
    }
  }
}
