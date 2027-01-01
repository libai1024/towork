import 'dart:convert';

import '../../domain/data_tables/business_validation.dart';
import '../../domain/workspace/workspace_commands.dart';
import '../../domain/workspace/workspace_validation.dart';
import 'package_manifest.dart';
import 'package_schema.dart';

/// Validates the 6 workspace entity tables and their cross-entity references.
abstract final class PackageEntityValidator {
  static const Set<String> _dataTableKeys = <String>{
    'name',
    'description',
    'icon_key',
    'type_id',
    'archived',
    'schema_version',
    'fields',
    'retired_field_ids',
  };
  static const Set<String> _dataRowKeys = <String>{
    'table_id',
    'values',
    'source',
    'source_message_id',
  };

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

  static int _reqBit(Map<String, Object?> row, String key) {
    final v = row[key];
    if (v is! int || (v != 0 && v != 1)) _badFormat();
    return v;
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

  static Map<String, Object?> _decodeJson(String raw) {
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

  static Map<String, WorkspaceEntity> validateEntities(
    Map<String, List<Map<String, Object?>>> tables,
  ) {
    final entities = <String, WorkspaceEntity>{};

    WorkspaceEntity record(
      WorkspaceEntityKind kind,
      Map<String, Object?> row,
      Map<String, Object?> payload,
    ) {
      final id = BackupSchema.requireIdentifier(row['id']);
      final version = _reqInt(row, 'version', min: 1);
      final createdAt = _reqInt(row, 'created_at');
      final updatedAt = _reqInt(row, 'updated_at');
      final deletedAt = _optInt(row, 'deleted_at');
      final entity = WorkspaceEntity(
        kind: kind,
        id: id,
        version: version,
        data: payload,
        createdAt: DateTime.fromMicrosecondsSinceEpoch(createdAt, isUtc: true),
        updatedAt: DateTime.fromMicrosecondsSinceEpoch(updatedAt, isUtc: true),
        deletedAt: deletedAt == null
            ? null
            : DateTime.fromMicrosecondsSinceEpoch(deletedAt, isUtc: true),
      );
      if (entities.containsKey(entity.key)) _badFormat();
      entities[entity.key] = entity;
      return entity;
    }

    Map<String, Object?> checkPatch(
      WorkspaceEntityKind kind,
      Map<String, Object?> payload,
      Set<String> allowedKeys,
      int createdAt,
    ) {
      if (payload.keys.any((k) => !allowedKeys.contains(k))) _badFormat();
      try {
        return applyWorkspacePatch(
          kind,
          payload,
          const <String, Object?>{},
          DateTime.fromMicrosecondsSinceEpoch(createdAt, isUtc: true),
        );
      } on WorkspaceFailure {
        _badFormat();
      }
    }

    for (final row in tables['work_categories']!) {
      final payload = _decodeJson(_reqStr(row, 'payload'));
      final created = _reqInt(row, 'created_at');
      final data = checkPatch(
        WorkspaceEntityKind.category,
        payload,
        categoryDefaults.keys.toSet(),
        created,
      );
      final parentId = _optStr(row, 'parent_id');
      if (parentId != null) BackupSchema.requireIdentifier(parentId);
      final archived = _reqBit(row, 'archived');
      final sortOrder = _reqInt(row, 'sort_order', min: 0);
      if (data['parent_id'] != parentId ||
          data['archived'] != (archived == 1) ||
          data['sort_order'] != sortOrder) {
        _badFormat();
      }
      record(WorkspaceEntityKind.category, row, payload);
    }

    for (final row in tables['work_todo_series']!) {
      final payload = _decodeJson(_reqStr(row, 'payload'));
      checkPatch(
        WorkspaceEntityKind.series,
        payload,
        seriesDefaults.keys.toSet(),
        _reqInt(row, 'created_at'),
      );
      record(WorkspaceEntityKind.series, row, payload);
    }

    final slotKeys = <String>{};
    final slotIndices = <String>{};
    for (final row in tables['work_todos']!) {
      final payload = _decodeJson(_reqStr(row, 'payload'));
      final data = checkPatch(
        WorkspaceEntityKind.todo,
        payload,
        todoDefaults.keys.toSet(),
        _reqInt(row, 'created_at'),
      );
      final seriesId = _optStr(row, 'series_id');
      final occKey = _optStr(row, 'occurrence_key');
      final occIdx = _optInt(row, 'occurrence_index');
      final categoryId = _optStr(row, 'category_id');
      final status = _reqStr(row, 'status');
      final dueAt = _optInt(row, 'due_at');
      final sortOrder = _reqInt(row, 'sort_order', min: 0);
      final expectedDue = data['due_at'] == null
          ? null
          : DateTime.parse(data['due_at']! as String).millisecondsSinceEpoch ~/
                1000;
      if (data['series_id'] != seriesId ||
          data['occurrence_key'] != occKey ||
          data['occurrence_index'] != occIdx ||
          data['category_id'] != categoryId ||
          data['status'] != status ||
          data['sort_order'] != sortOrder ||
          dueAt != expectedDue) {
        _badFormat();
      }
      if (seriesId != null &&
          (!slotKeys.add('$seriesId/$occKey') ||
              !slotIndices.add('$seriesId/$occIdx'))) {
        _badFormat();
      }
      record(WorkspaceEntityKind.todo, row, payload);
    }

    for (final row in tables['work_table_types']!) {
      final payload = _decodeJson(_reqStr(row, 'payload'));
      checkPatch(WorkspaceEntityKind.tableType, payload, const <String>{
        'name',
      }, _reqInt(row, 'created_at'));
      record(WorkspaceEntityKind.tableType, row, payload);
    }

    for (final row in tables['work_data_tables']!) {
      final payload = _decodeJson(_reqStr(row, 'payload'));
      final schemaRev = _reqInt(row, 'schema_revision', min: 1);
      final archived = _reqBit(row, 'archived');
      final typeId = _optStr(row, 'type_id');
      if (typeId != null) BackupSchema.requireIdentifier(typeId);
      final retired = payload['retired_field_ids'];
      if (retired != null &&
          (retired is! List<Object?> ||
              retired.any((id) => !BackupSchema.isValidIdentifier(id)))) {
        _badFormat();
      }
      final data = checkPatch(
        WorkspaceEntityKind.dataTable,
        payload,
        _dataTableKeys,
        _reqInt(row, 'created_at'),
      );
      if (data['schema_version'] != schemaRev ||
          data['archived'] != (archived == 1) ||
          data['type_id'] != typeId) {
        _badFormat();
      }
      record(WorkspaceEntityKind.dataTable, row, payload);
    }

    for (final row in tables['work_data_rows']!) {
      final payload = _decodeJson(_reqStr(row, 'payload'));
      final tableId = BackupSchema.requireIdentifier(row['table_id']);
      final data = checkPatch(
        WorkspaceEntityKind.dataRow,
        payload,
        _dataRowKeys,
        _reqInt(row, 'created_at'),
      );
      if (data['table_id'] != tableId) _badFormat();
      record(WorkspaceEntityKind.dataRow, row, payload);
    }

    _checkEntityForeignKeys(entities);
    try {
      validateWorkspaceGraph(entities.values);
    } on WorkspaceFailure {
      _badFormat();
    }
    return entities;
  }

  static void _checkEntityForeignKeys(Map<String, WorkspaceEntity> entities) {
    final activeCategories = <String, WorkspaceEntity>{
      for (final e in entities.values)
        if (e.kind == WorkspaceEntityKind.category && !e.isDeleted) e.id: e,
    };
    final activeSeries = <String, WorkspaceEntity>{
      for (final e in entities.values)
        if (e.kind == WorkspaceEntityKind.series && !e.isDeleted) e.id: e,
    };
    final activeTypes = <String>{
      for (final e in entities.values)
        if (e.kind == WorkspaceEntityKind.tableType && !e.isDeleted) e.id,
    };
    final allTables = <String, WorkspaceEntity>{
      for (final e in entities.values)
        if (e.kind == WorkspaceEntityKind.dataTable) e.id: e,
    };
    final activeTables = <String, WorkspaceEntity>{
      for (final e in allTables.values)
        if (!e.isDeleted) e.id: e,
    };

    for (final cat in activeCategories.values) {
      final parentId = cat.data['parent_id'] as String?;
      if (parentId != null) {
        final parent = activeCategories[parentId];
        if (parent == null ||
            parent.id == cat.id ||
            parent.data['parent_id'] != null) {
          _badRef();
        }
      }
    }
    for (final s in activeSeries.values) {
      final seen = <String>{s.id};
      var parent = s.data['parent_id'] as String?;
      while (parent != null) {
        if (!seen.add(parent) || !activeSeries.containsKey(parent)) _badRef();
        parent = activeSeries[parent]!.data['parent_id'] as String?;
      }
      final catId =
          (s.data['template']! as Map<Object?, Object?>)['category_id'];
      if (s.data['stop_before'] != 0 &&
          catId != null &&
          !activeCategories.containsKey(catId)) {
        _badRef();
      }
    }
    for (final e in entities.values) {
      if (e.kind == WorkspaceEntityKind.todo && !e.isDeleted) {
        final catId = e.data['category_id'] as String?;
        if (catId != null && !activeCategories.containsKey(catId)) _badRef();
        final seriesId = e.data['series_id'] as String?;
        if (seriesId != null && !activeSeries.containsKey(seriesId)) _badRef();
      } else if (e.kind == WorkspaceEntityKind.dataTable && !e.isDeleted) {
        final typeId = e.data['type_id'] as String?;
        if (typeId != null && !activeTypes.contains(typeId)) _badRef();
      } else if (e.kind == WorkspaceEntityKind.dataRow) {
        final tableId = e.data['table_id']! as String;
        if (e.isDeleted) {
          if (!allTables.containsKey(tableId)) _badRef();
        } else {
          final table = activeTables[tableId];
          if (table == null) _badRef();
          final values = e.data['values']! as Map<String, Object?>;
          try {
            if (canonicalWorkspaceJson(
                  normalizeBusinessValues(table.data, values),
                ) !=
                canonicalWorkspaceJson(values)) {
              _badFormat();
            }
          } on WorkspaceFailure {
            _badFormat();
          }
        }
      }
    }
  }
}
