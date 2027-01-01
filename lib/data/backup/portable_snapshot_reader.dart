import 'dart:convert';
import 'dart:io';

import '../../domain/ai/agent_run.dart';
import '../../domain/ai/model_gateway.dart';
import '../../domain/attachments/local_image.dart';
import '../local/app_database.dart';
import '../local/attachment_store.dart';
import 'package_manifest.dart';
import 'memory_review_backup.dart';
import 'package_schema.dart';

typedef PinnedAttachment = ({File file, BackupFileDigest digest});

/// The files are pinned only while the export callback holds the directory lock.
class PortableWorkspaceSnapshot {
  const PortableWorkspaceSnapshot({
    required this.schemaVersion,
    required this.userId,
    required this.tables,
    required this.counts,
    required this.attachmentFiles,
  });

  final int schemaVersion;
  final String userId;
  final Map<String, List<Map<String, Object?>>> tables;
  final Map<String, int> counts;
  final Map<String, PinnedAttachment> attachmentFiles;
}

/// Captures a single ACID database snapshot while pinning the attachment
/// directory lock so concurrent imports/deletions cannot skew binaries.
class PortableSnapshotReader {
  const PortableSnapshotReader(this._db, this._attachments);

  final AppDatabase _db;
  final Directory _attachments;

  Future<T> withSnapshot<T>({
    required Future<T> Function(PortableWorkspaceSnapshot) write,
    required bool conversations,
    required bool memories,
    bool captures = false,
    required DateTime capturedAt,
  }) async {
    if (await FileSystemEntity.type(_attachments.path, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const BackupFormatException(BackupFormatException.invalidPath);
    }
    final profile = await _db.loadOrCreateProfile();
    try {
      return await AttachmentStore.withExportLock(_attachments, () async {
        final snap = await _db.transaction(
          () => _readDatabase(
            conversations: conversations,
            memories: memories,
            captures: captures,
            capturedAt: capturedAt,
          ),
        );
        final files = _pinAttachmentFiles(snap.tables['local_attachments']!);
        return write(
          PortableWorkspaceSnapshot(
            schemaVersion: snap.schemaVersion,
            userId: snap.userId ?? profile.id,
            tables: snap.tables,
            counts: snap.counts,
            attachmentFiles: files,
          ),
        );
      });
    } on BackupFormatException {
      rethrow;
    } on AttachmentFailure {
      throw const BackupFormatException(BackupFormatException.invalidPath);
    }
  }

  Future<
    ({
      int schemaVersion,
      String? userId,
      Map<String, List<Map<String, Object?>>> tables,
      Map<String, int> counts,
    })
  >
  _readDatabase({
    required bool conversations,
    required bool memories,
    bool captures = false,
    required DateTime capturedAt,
  }) async {
    final vRow = await _db.customSelect('PRAGMA user_version').getSingle();
    final rawV = vRow.data.values.single as int;
    final schemaVersion = rawV == 0 ? _db.schemaVersion : rawV;
    if (!BackupSchema.supportedSchemaVersions.contains(schemaVersion)) {
      throw const BackupFormatException(
        BackupFormatException.unsupportedVersion,
      );
    }

    final tables = <String, List<Map<String, Object?>>>{};
    Future<List<Map<String, Object?>>> queryTable(
      String table, [
      String clause = '',
    ]) async {
      final cols = BackupSchema.columnsFor(table, schemaVersion);
      final sql =
          'SELECT ${cols.join(', ')} FROM $table${clause.isEmpty ? '' : ' $clause'}';
      final rows = await _db.customSelect(sql).get();
      return <Map<String, Object?>>[
        for (final r in rows)
          <String, Object?>{for (final col in cols) col: r.data[col]},
      ];
    }

    final profiles = await queryTable('local_profiles', 'WHERE singleton_id=1');
    tables['local_profiles'] = profiles;
    final userId = profiles.isEmpty
        ? null
        : profiles.single['local_user_id'] as String?;

    // Only singleton_id = 1 holds portable settings; slots 2..4 hold model/vault state.
    tables['app_preference_rows'] = await queryTable(
      'app_preference_rows',
      'WHERE singleton_id = 1',
    );
    for (final name in const <String>[
      'work_categories',
      'work_todo_series',
      'work_todos',
      'work_table_types',
      'work_data_tables',
      'work_data_rows',
    ]) {
      tables[name] = await queryTable(name, 'ORDER BY id ASC');
    }
    tables['workspace_operations'] = await queryTable(
      'workspace_operations',
      'ORDER BY rowid ASC',
    );
    tables['local_reports'] = await queryTable(
      'local_reports',
      'ORDER BY start_at ASC, id ASC',
    );
    if (schemaVersion >= 14) {
      tables['report_periods'] = await queryTable(
        'report_periods',
        'ORDER BY period_key ASC',
      );
      tables['report_revisions'] = await queryTable(
        'report_revisions',
        'ORDER BY report_id ASC, revision ASC',
      );
    }

    // Never export executable retry payloads or device-only metrics.
    if (schemaVersion >= 17 && captures) {
      tables['capture_log'] = await queryTable(
        'capture_log',
        "WHERE commit_state IN ('committed','undone') ORDER BY capture_id",
      );
      tables['capture_todo_links'] = await queryTable(
        'capture_todo_links',
        'ORDER BY capture_id,item_index,todo_id',
      );
    }

    final allTableIds = <String>{
      for (final r in tables['work_data_tables']!) r['id']! as String,
    };
    final activeTableIds = <String>{
      for (final r in tables['work_data_tables']!)
        if (r['deleted_at'] == null) r['id']! as String,
    };
    final activeRowIds = <String>{
      for (final r in tables['work_data_rows']!)
        if (r['deleted_at'] == null) r['id']! as String,
    };

    var activeSessions = const <String>{};
    var activeTurnSession = const <String, String>{};
    if (conversations) {
      final sessions = await queryTable(
        'chat_conversations',
        'WHERE deleted_at IS NULL ORDER BY created_at ASC, id ASC',
      );
      activeSessions = <String>{for (final r in sessions) r['id']! as String};
      final turns = <Map<String, Object?>>[
        for (final r in await queryTable(
          'chat_turns',
          'ORDER BY session_id ASC, position ASC',
        ))
          if (activeSessions.contains(r['session_id'])) r,
      ];
      activeTurnSession = <String, String>{
        for (final r in turns)
          r['input_id']! as String: r['session_id']! as String,
      };
      final runIds = <String>{for (final r in turns) r['run_id']! as String};
      final runs = <Map<String, Object?>>[
        for (final r in await queryTable('agent_run_rows', 'ORDER BY id ASC'))
          if (runIds.contains(r['id'])) r,
      ];
      final events = <Map<String, Object?>>[
        for (final r in await queryTable(
          'agent_run_events',
          'ORDER BY run_id ASC, sequence ASC',
        ))
          if (runIds.contains(r['run_id'])) r,
      ];
      final sanitized = _sanitizeRuns(runs, events, capturedAt);
      tables['chat_conversations'] = sessions;
      tables['agent_run_rows'] = sanitized.runs;
      tables['agent_run_events'] = sanitized.events;
      tables['chat_turns'] = turns;
    }

    tables['local_attachments'] = await _selectAttachments(
      queryTable: queryTable,
      conversations: conversations,
      allTableIds: allTableIds,
      activeTableIds: activeTableIds,
      activeTurnSession: activeTurnSession,
    );

    if (memories) {
      final rawMems = await queryTable(
        'local_memories',
        'WHERE deleted_at IS NULL ORDER BY created_at ASC, id ASC',
      );
      var maxEpoch = 0;
      final mems = <Map<String, Object?>>[];
      for (final r in rawMems) {
        if (r['superseded_by'] != null) continue;
        final epoch = r['epoch']! as int;
        if (epoch > maxEpoch) maxEpoch = epoch;
        final msgId = r['source_message_id'] as String?;
        final sessId = r['source_session_id'] as String?;
        final recId = r['source_record_id'] as String?;
        final keepMsg =
            conversations && msgId != null && activeTurnSession[msgId] != null;
        final keepSess =
            conversations &&
            sessId != null &&
            activeSessions.contains(sessId) &&
            (msgId == null || activeTurnSession[msgId] == sessId);
        mems.add(<String, Object?>{
          ...r,
          'source_message_id': keepMsg ? msgId : null,
          'source_session_id': keepSess ? sessId : null,
          'source_record_id': recId != null && activeRowIds.contains(recId)
              ? recId
              : null,
        });
      }
      final stateRows = await queryTable('local_memory_state', 'WHERE id = 1');
      tables['local_memories'] = mems;
      if (schemaVersion >= 18) await snapshotMemoryReviews(tables, queryTable);
      tables['local_memory_state'] = stateRows.isNotEmpty || mems.isEmpty
          ? stateRows
          : <Map<String, Object?>>[
              <String, Object?>{
                'id': 1,
                'epoch': maxEpoch,
                'paused': 0,
                'updated_at': capturedAt.toUtc().microsecondsSinceEpoch,
              },
            ];
    }

    final counts = <String, int>{
      for (final t in BackupSchema.whitelistedTables(schemaVersion))
        t: tables[t]?.length ?? 0,
    };
    return (
      schemaVersion: schemaVersion,
      userId: userId,
      tables: tables,
      counts: counts,
    );
  }

  Future<List<Map<String, Object?>>> _selectAttachments({
    required Future<List<Map<String, Object?>>> Function(String, [String])
    queryTable,
    required bool conversations,
    required Set<String> allTableIds,
    required Set<String> activeTableIds,
    required Map<String, String> activeTurnSession,
  }) async {
    final ready = await queryTable(
      'local_attachments',
      "WHERE state = 'ready' ORDER BY created_at ASC, id ASC",
    );
    final turnRows = await _db
        .customSelect(
          'SELECT t.input_id, c.deleted_at FROM chat_turns t '
          'LEFT JOIN chat_conversations c ON c.id = t.session_id',
        )
        .get();
    final turnDeleted = <String, bool>{
      for (final r in turnRows)
        r.read<String>('input_id'): r.data['deleted_at'] != null,
    };
    return <Map<String, Object?>>[
      for (final r in ready)
        if (_includeAttachment(
          row: r,
          conversations: conversations,
          allTableIds: allTableIds,
          activeTableIds: activeTableIds,
          turnDeleted: turnDeleted,
          activeTurnSession: activeTurnSession,
        ))
          r,
    ];
  }

  bool _includeAttachment({
    required Map<String, Object?> row,
    required bool conversations,
    required Set<String> allTableIds,
    required Set<String> activeTableIds,
    required Map<String, bool> turnDeleted,
    required Map<String, String> activeTurnSession,
  }) {
    final tableId = row['table_id']! as String;
    final inputId = row['input_id']! as String;
    final hasTurn = turnDeleted.containsKey(inputId);
    if (!conversations) {
      return tableId.isNotEmpty && activeTableIds.contains(tableId) && !hasTurn;
    }
    if (hasTurn) {
      if (turnDeleted[inputId] == true ||
          !activeTurnSession.containsKey(inputId)) {
        return false;
      }
      return tableId.isEmpty || allTableIds.contains(tableId);
    }
    return tableId.isEmpty || activeTableIds.contains(tableId);
  }

  ({List<Map<String, Object?>> runs, List<Map<String, Object?>> events})
  _sanitizeRuns(
    List<Map<String, Object?>> runs,
    List<Map<String, Object?>> events,
    DateTime recordedAt,
  ) {
    final outRuns = <Map<String, Object?>>[];
    final outEvents = <Map<String, Object?>>[];
    for (final event in events) {
      // Keep the audit timeline, but no links to proposals on the source device.
      final payload =
          jsonDecode(event['payload']! as String) as Map<String, dynamic>;
      payload.remove('proposal_id');
      payload.remove('proposal_digest');
      outEvents.add({...event, 'payload': jsonEncode(payload)});
    }
    final seqs = <String>{
      for (final e in events) '${e['run_id']}:${e['sequence']}',
    };
    final stamp = recordedAt.toUtc().toIso8601String();

    for (final row in runs) {
      final raw = jsonDecode(row['payload']! as String);
      if (raw is! Map<Object?, Object?>) {
        throw const BackupFormatException(BackupFormatException.invalidFormat);
      }
      var run = AgentRun.fromJson(raw.cast<String, Object?>());
      final nonTerminal =
          !run.isTerminal && run.status != AgentRunStatus.interrupted;
      if (!nonTerminal && run.proposal == null) {
        outRuns.add(row);
        continue;
      }
      final history = <JsonObject>[...run.history];
      if (run.proposal?['calls'] case final List<Object?> calls) {
        for (final call in calls) {
          if (call is Map<Object?, Object?>) {
            history.add(<String, Object?>{
              'role': 'tool',
              'tool_call_id': call['tool_call_id'],
              'content': jsonEncode(<String, Object?>{
                'status': 'not_executed',
                'reason': 'interrupted',
              }),
            });
          }
        }
      }
      final target = run.isTerminal ? run.status : AgentRunStatus.interrupted;
      run = run.next(
        target,
        history: history,
        clearProposal: true,
        failureCode: run.failureCode,
      );
      if (seqs.add('${run.id}:${run.revision}')) {
        outEvents.add(<String, Object?>{
          'run_id': run.id,
          'sequence': run.revision,
          'payload': jsonEncode(<String, Object?>{
            'recorded_at': stamp,
            'state': run.status.name,
            'round': run.round,
            'history_length': run.history.length,
            'context_omitted_turns': run.contextOmittedTurns,
            'estimated_input_tokens': run.estimatedInputTokens,
            'proposal_id': null,
            'proposal_digest': null,
            'receipts': run.receipts,
            'failure_code': run.failureCode,
          }),
        });
      }
      outRuns.add(<String, Object?>{
        ...row,
        'revision': run.revision,
        'status': run.status.name,
        'payload': jsonEncode(run.toJson()),
      });
    }
    outEvents.sort((a, b) {
      final cmp = (a['run_id']! as String).compareTo(b['run_id']! as String);
      return cmp != 0
          ? cmp
          : (a['sequence']! as int).compareTo(b['sequence']! as int);
    });
    return (runs: outRuns, events: outEvents);
  }

  Map<String, PinnedAttachment> _pinAttachmentFiles(
    List<Map<String, Object?>> rows,
  ) {
    final pinned = <String, PinnedAttachment>{};
    for (final row in rows) {
      final id = BackupSchema.requireIdentifier(row['id']);
      final mime = row['mime']! as String;
      final origEntry = BackupSchema.originalAttachmentEntryPath(id, mime);
      pinned[origEntry] = _pin(
        File(
          '${_attachments.path}/$id.${BackupSchema.originalAttachmentSuffix(mime)}',
        ),
        expectedSize: row['original_size']! as int,
        expectedHash: row['original_hash']! as String,
        maxBytes: BackupSchema.maxOriginalAttachmentBytes,
      );
      final modelEntry = BackupSchema.modelAttachmentEntryPath(id);
      pinned[modelEntry] = _pin(
        File('${_attachments.path}/$id.model.png'),
        expectedSize: row['model_size']! as int,
        expectedHash: row['model_hash']! as String,
        maxBytes: BackupSchema.maxModelAttachmentBytes,
      );
    }
    return pinned;
  }

  PinnedAttachment _pin(
    File file, {
    required int expectedSize,
    required String expectedHash,
    required int maxBytes,
  }) {
    if (expectedSize < 1 || expectedSize > maxBytes) {
      throw const BackupFormatException(BackupFormatException.sizeLimit);
    }
    return (
      file: file,
      digest: BackupFileDigest(size: expectedSize, sha256: expectedHash),
    );
  }
}
