import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/repositories/memory_persistence.dart';
import 'app_database.dart';

Future<void> replaceMemoryEntities(
  AppDatabase db,
  String memoryId,
  List<MemoryEntityRef> entities,
  int timestampUs,
) async {
  await db.customStatement('DELETE FROM memory_entities WHERE memory_id = ?', [
    memoryId,
  ]);
  for (final entity in entities) {
    await db.customStatement(
      'INSERT INTO memory_entities ('
      'memory_id, entity_type, entity_id, entity_label, created_at'
      ') VALUES (?, ?, ?, ?, ?)',
      [memoryId, entity.type, entity.id, entity.label, timestampUs],
    );
  }
}

Future<bool> hasCaptureLogTable(AppDatabase db) async =>
    (await db
            .customSelect(
              "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'capture_log'",
            )
            .get())
        .isNotEmpty;

/// Validates that every supplied source reference still points to a live,
/// non-deleted workspace record, and returns the resolved session ID when a
/// chat turn [messageId] is supplied without [sessionId].
Future<String?> validateMemorySources(
  AppDatabase db, {
  String? messageId,
  String? sessionId,
  String? recordId,
  String? todoId,
  String? captureId,
}) async {
  Never invalid() => throw const MemoryPersistenceFailure(
    MemoryPersistenceFailureCode.validation,
  );

  var resolvedSessionId = sessionId;
  if (messageId != null) {
    final rows = await db
        .customSelect(
          'SELECT t.session_id AS session_id '
          'FROM chat_turns t '
          'JOIN chat_conversations c ON c.id = t.session_id '
          'WHERE t.input_id = ? AND t.undone_at IS NULL AND c.deleted_at IS NULL',
          variables: [Variable.withString(messageId)],
        )
        .get();
    if (rows.isEmpty) invalid();
    final turnSession = rows.single.read<String>('session_id');
    if (sessionId != null && turnSession != sessionId) invalid();
    resolvedSessionId = turnSession;
  } else if (sessionId != null) {
    final rows = await db
        .customSelect(
          'SELECT 1 FROM chat_conversations WHERE id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(sessionId)],
        )
        .get();
    if (rows.isEmpty) invalid();
  }

  if (recordId != null) {
    final rows = await db
        .customSelect(
          'SELECT 1 FROM work_data_rows r '
          'LEFT JOIN work_data_tables t ON t.id = r.table_id '
          'WHERE r.id = ? AND r.deleted_at IS NULL '
          'AND (t.id IS NULL OR t.deleted_at IS NULL)',
          variables: [Variable.withString(recordId)],
        )
        .get();
    if (rows.isEmpty) invalid();
  }

  if (todoId != null) {
    final rows = await db
        .customSelect(
          'SELECT 1 FROM work_todos WHERE id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(todoId)],
        )
        .get();
    if (rows.isEmpty) invalid();
  }

  if (captureId != null) {
    if (!await hasCaptureLogTable(db)) invalid();
    final rows = await db
        .customSelect(
          'SELECT 1 FROM capture_log '
          'WHERE capture_id = ? AND deleted_at IS NULL '
          'AND raw_cleared_at IS NULL AND raw_text IS NOT NULL',
          variables: [Variable.withString(captureId)],
        )
        .get();
    if (rows.isEmpty) invalid();
  }

  return resolvedSessionId;
}

Future<void> purgeMemorySearchTokens(
  AppDatabase db, {
  Iterable<String>? memoryIds,
}) async {
  final tables = await db
      .customSelect(
        "SELECT COUNT(*) AS total FROM sqlite_master "
        "WHERE name IN ('search_refs', 'search_index')",
      )
      .getSingle();
  if (tables.read<int>('total') < 2) return;
  if (memoryIds == null) {
    await db.customStatement(
      "DELETE FROM search_index WHERE rowid IN ("
      "SELECT seq FROM search_refs WHERE kind = 'memory')",
    );
    await db.customStatement(
      "UPDATE search_refs SET dirty = 0 WHERE kind = 'memory'",
    );
    return;
  }
  final ids = memoryIds.toSet().toList();
  for (var i = 0; i < ids.length; i += 200) {
    final slice = ids.skip(i).take(200).toList();
    final placeholders = List.filled(slice.length, '?').join(', ');
    await db.customStatement(
      "DELETE FROM search_index WHERE rowid IN ("
      "SELECT seq FROM search_refs WHERE kind = 'memory' AND ref IN ($placeholders))",
      slice,
    );
    await db.customStatement(
      "UPDATE search_refs SET dirty = 0 "
      "WHERE kind = 'memory' AND ref IN ($placeholders)",
      slice,
    );
  }
}

typedef _ReviewMeta = ({
  MemoryReviewStatus status,
  DateTime? occurredAt,
  String? sourceTodoId,
  String? sourceCaptureId,
  DateTime? reviewedAt,
});

DateTime? _utcOrNull(int? micros) => micros == null
    ? null
    : DateTime.fromMicrosecondsSinceEpoch(micros, isUtc: true);

/// Batch-hydrates review metadata, entity associations, and live source targets
/// for [rows] without N+1 queries.
Future<List<PersistedMemory>> hydratePersistedMemories(
  AppDatabase db,
  List<LocalMemory> rows,
) async {
  if (rows.isEmpty) return const [];
  final ids = [for (final r in rows) r.id];
  final reviewMap = <String, _ReviewMeta>{};
  final entityMap = <String, List<MemoryEntityRef>>{};

  for (var i = 0; i < ids.length; i += 300) {
    final slice = ids.skip(i).take(300).toList();
    final vars = [for (final id in slice) Variable.withString(id)];
    final placeholders = List.filled(slice.length, '?').join(', ');

    final reviewRows = await db
        .customSelect(
          'SELECT memory_id, status, occurred_at, source_todo_id, '
          'source_capture_id, reviewed_at '
          'FROM memory_reviews WHERE memory_id IN ($placeholders)',
          variables: vars,
        )
        .get();
    for (final r in reviewRows) {
      reviewMap[r.read<String>('memory_id')] = (
        status: MemoryReviewStatus.fromWire(r.read<String>('status')),
        occurredAt: _utcOrNull(r.readNullable<int>('occurred_at')),
        sourceTodoId: r.readNullable<String>('source_todo_id'),
        sourceCaptureId: r.readNullable<String>('source_capture_id'),
        reviewedAt: _utcOrNull(r.readNullable<int>('reviewed_at')),
      );
    }

    final entityRows = await db
        .customSelect(
          'SELECT memory_id, entity_type, entity_id, entity_label '
          'FROM memory_entities WHERE memory_id IN ($placeholders) '
          'ORDER BY rowid ASC',
          variables: vars,
        )
        .get();
    for (final e in entityRows) {
      final list = entityMap.putIfAbsent(
        e.read<String>('memory_id'),
        () => <MemoryEntityRef>[],
      );
      list.add(
        MemoryEntityRef(
          type: e.read<String>('entity_type'),
          id: e.read<String>('entity_id'),
          label: e.read<String>('entity_label'),
        ),
      );
    }
  }

  final messageIds = <String>{
    for (final r in rows)
      if (r.sourceMessageId != null) r.sourceMessageId!,
  };
  final sessionIds = <String>{
    for (final r in rows)
      if (r.sourceSessionId != null) r.sourceSessionId!,
  };
  final recordIds = <String>{
    for (final r in rows)
      if (r.sourceRecordId != null) r.sourceRecordId!,
  };
  final todoIds = <String>{
    for (final meta in reviewMap.values)
      if (meta.sourceTodoId != null) meta.sourceTodoId!,
  };
  final captureIds = <String>{
    for (final meta in reviewMap.values)
      if (meta.sourceCaptureId != null) meta.sourceCaptureId!,
  };

  final turns =
      <
        String,
        ({String sessionId, String title, String content, DateTime createdAt})
      >{};
  if (messageIds.isNotEmpty) {
    final list = messageIds.toList();
    final ph = List.filled(list.length, '?').join(', ');
    final found = await db
        .customSelect(
          'SELECT t.input_id AS id, t.session_id AS sid, c.title AS title, '
          't.content AS content, t.created_at AS created_at '
          'FROM chat_turns t '
          'JOIN chat_conversations c ON c.id = t.session_id '
          'WHERE t.input_id IN ($ph) AND t.undone_at IS NULL AND c.deleted_at IS NULL',
          variables: [for (final id in list) Variable.withString(id)],
        )
        .get();
    for (final r in found) {
      turns[r.read<String>('id')] = (
        sessionId: r.read<String>('sid'),
        title: r.read<String>('title'),
        content: r.read<String>('content'),
        createdAt: DateTime.fromMicrosecondsSinceEpoch(
          r.read<int>('created_at'),
          isUtc: true,
        ),
      );
    }
  }

  final sessions = <String, String>{};
  if (sessionIds.isNotEmpty) {
    final list = sessionIds.toList();
    final ph = List.filled(list.length, '?').join(', ');
    final found = await db
        .customSelect(
          'SELECT id, title FROM chat_conversations '
          'WHERE id IN ($ph) AND deleted_at IS NULL',
          variables: [for (final id in list) Variable.withString(id)],
        )
        .get();
    for (final r in found) {
      sessions[r.read<String>('id')] = r.read<String>('title');
    }
  }

  final todos = <String, String>{};
  if (todoIds.isNotEmpty) {
    final list = todoIds.toList();
    final ph = List.filled(list.length, '?').join(', ');
    final found = await db
        .customSelect(
          'SELECT id, payload FROM work_todos '
          'WHERE id IN ($ph) AND deleted_at IS NULL',
          variables: [for (final id in list) Variable.withString(id)],
        )
        .get();
    for (final r in found) {
      var title = '';
      try {
        final decoded = jsonDecode(r.read<String>('payload'));
        if (decoded is Map && decoded['title'] is String) {
          title = decoded['title']! as String;
        }
      } on FormatException {
        title = '';
      }
      todos[r.read<String>('id')] = title;
    }
  }

  final records = <String, String>{};
  if (recordIds.isNotEmpty) {
    final list = recordIds.toList();
    final ph = List.filled(list.length, '?').join(', ');
    final found = await db
        .customSelect(
          'SELECT r.id AS id, r.table_id AS table_id '
          'FROM work_data_rows r '
          'JOIN work_data_tables t ON t.id = r.table_id '
          'WHERE r.id IN ($ph) AND r.deleted_at IS NULL '
          'AND t.deleted_at IS NULL AND t.archived = 0',
          variables: [for (final id in list) Variable.withString(id)],
        )
        .get();
    for (final r in found) {
      records[r.read<String>('id')] = r.read<String>('table_id');
    }
  }

  final captures =
      <String, ({String text, DateTime createdAt, String? todoId})>{};
  if (captureIds.isNotEmpty && await hasCaptureLogTable(db)) {
    final list = captureIds.toList();
    final ph = List.filled(list.length, '?').join(', ');
    final found = await db
        .customSelect(
          'SELECT c.capture_id AS id, c.raw_text AS raw_text, '
          'c.created_at AS created_at, '
          '('
          '  SELECT l.todo_id FROM capture_todo_links l '
          '  JOIN work_todos wt ON wt.id = l.todo_id '
          '  WHERE l.capture_id = c.capture_id '
          '    AND l.deleted_at IS NULL AND wt.deleted_at IS NULL '
          '  ORDER BY l.is_primary DESC, l.item_index ASC LIMIT 1'
          ') AS todo_id '
          'FROM capture_log c '
          'WHERE c.capture_id IN ($ph) AND c.deleted_at IS NULL '
          'AND c.raw_cleared_at IS NULL AND c.raw_text IS NOT NULL',
          variables: [for (final id in list) Variable.withString(id)],
        )
        .get();
    for (final r in found) {
      captures[r.read<String>('id')] = (
        text: r.read<String>('raw_text'),
        createdAt: DateTime.fromMicrosecondsSinceEpoch(
          r.read<int>('created_at'),
          isUtc: true,
        ),
        todoId: r.readNullable<String>('todo_id'),
      );
    }
  }

  MemorySourceTarget resolveTarget(LocalMemory row, _ReviewMeta? meta) {
    final msgId = row.sourceMessageId;
    final sessId = row.sourceSessionId;
    final recId = row.sourceRecordId;
    final todoId = meta?.sourceTodoId;
    final capId = meta?.sourceCaptureId;

    if (msgId == null &&
        sessId == null &&
        recId == null &&
        todoId == null &&
        capId == null) {
      return MemorySourceTarget.none;
    }

    final turn = msgId == null ? null : turns[msgId];
    final chatOk = msgId != null
        ? (turn != null && (sessId == null || turn.sessionId == sessId))
        : (sessId == null || sessions.containsKey(sessId));
    final recOk = recId == null || records.containsKey(recId);
    final todoOk = todoId == null || todos.containsKey(todoId);
    final cap = capId == null ? null : captures[capId];
    final capOk = capId == null || cap != null;
    final available = chatOk && recOk && todoOk && capOk;

    final kind = todoId != null
        ? MemorySourceKind.todo
        : capId != null
        ? MemorySourceKind.utterance
        : (recId != null && msgId == null && sessId == null)
        ? MemorySourceKind.dataRow
        : MemorySourceKind.chatMessage;

    if (!available) {
      return MemorySourceTarget(
        kind: kind,
        available: false,
        sessionId: sessId,
        messageId: msgId,
        todoId: todoId,
        recordId: recId,
        captureId: capId,
      );
    }

    return MemorySourceTarget(
      kind: kind,
      available: true,
      sessionId: turn?.sessionId ?? sessId,
      sessionTitle: turn?.title ?? (sessId == null ? null : sessions[sessId]),
      messageId: msgId,
      todoId: todoId ?? cap?.todoId,
      todoTitle: todoId == null ? null : todos[todoId],
      tableId: recId == null ? null : records[recId],
      recordId: recId,
      captureId: capId,
      utterance: cap?.text ?? turn?.content,
      recordedAt: cap?.createdAt ?? turn?.createdAt,
    );
  }

  return [
    for (final row in rows)
      () {
        final meta = reviewMap[row.id];
        final fallbackStatus = row.deletedAt == null
            ? MemoryReviewStatus.confirmed
            : MemoryReviewStatus.discarded;
        return PersistedMemory(
          id: row.id,
          epoch: row.epoch,
          kindId: row.kindId,
          content: row.content,
          source: row.source == 'ai'
              ? MemoryPersistSource.ai
              : MemoryPersistSource.manual,
          reviewStatus: meta?.status ?? fallbackStatus,
          occurredAt: meta?.occurredAt,
          entities: entityMap[row.id] ?? const [],
          sourceMessageId: row.sourceMessageId,
          sourceSessionId: row.sourceSessionId,
          sourceRecordId: row.sourceRecordId,
          sourceTodoId: meta?.sourceTodoId,
          sourceCaptureId: meta?.sourceCaptureId,
          sourceTarget: resolveTarget(row, meta),
          confidence: row.confidence,
          expiresAt: _utcOrNull(row.expiresAt),
          topicKey: row.topicKey,
          scope: row.scope,
          aliases: (jsonDecode(row.aliases) as List).cast<String>(),
          pinned: row.pinned,
          supersededBy: row.supersededBy,
          lastUsedAt: _utcOrNull(row.lastUsedAt),
          useCount: row.useCount,
          replaces: row.replacesId == null
              ? null
              : (id: row.replacesId!, expectedVersion: row.replacesVersion!),
          reviewedAt: meta?.reviewedAt,
          version: row.version,
          createdAt: DateTime.fromMicrosecondsSinceEpoch(
            row.createdAt,
            isUtc: true,
          ),
          updatedAt: DateTime.fromMicrosecondsSinceEpoch(
            row.updatedAt,
            isUtc: true,
          ),
          deletedAt: _utcOrNull(row.deletedAt),
        );
      }(),
  ];
}
