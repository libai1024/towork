import 'dart:convert';

import '../../domain/ai/agent_run.dart';
import '../../domain/chat/chat_input_limits.dart';
import '../../domain/workspace/workspace_commands.dart';
import 'package_manifest.dart';
import 'package_schema.dart';

/// Expected size, hash and image format of one attachment binary in an archive.
class ExpectedAttachmentFile {
  const ExpectedAttachmentFile({
    required this.size,
    required this.sha256,
    required this.mime,
  });

  final int size;
  final String sha256;
  final String mime;
}

/// Validates attachment metadata/binaries, conversations/Agent runs and memories.
abstract final class PackageScopeValidator {
  static const Set<String> _allowedRunStatuses = <String>{
    'succeeded',
    'failed',
    'cancelled',
    'interrupted',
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

  static Map<String, ExpectedAttachmentFile> validateAttachments({
    required BackupManifest manifest,
    required Map<String, List<Map<String, Object?>>> tables,
    required Set<String> archiveAttachmentPaths,
    required Map<String, WorkspaceEntity> entities,
  }) {
    final allTables = <String>{
      for (final e in entities.values)
        if (e.kind == WorkspaceEntityKind.dataTable) e.id,
    };
    final activeTables = <String>{
      for (final e in entities.values)
        if (e.kind == WorkspaceEntityKind.dataTable && !e.isDeleted) e.id,
    };
    final ids = <String>{};
    final inputIds = <String>{};
    final expected = <String, ExpectedAttachmentFile>{};

    for (final row in tables['local_attachments']!) {
      final id = BackupSchema.requireIdentifier(row['id']);
      final inputId = BackupSchema.requireIdentifier(row['input_id']);
      if (!ids.add(id) || !inputIds.add(inputId)) _badFormat();
      final tableId = _reqStr(row, 'table_id');
      if (tableId.isEmpty) {
        if (!manifest.conversations) _badFormat();
      } else {
        BackupSchema.requireIdentifier(tableId);
        final allowed = manifest.conversations ? allTables : activeTables;
        if (!allowed.contains(tableId)) _badRef();
      }
      final displayName = _reqStr(row, 'display_name');
      if (displayName.trim().isEmpty ||
          displayName.runes.length > 120 ||
          RegExp(r'[/\\\x00-\x1f\x7f]').hasMatch(displayName)) {
        _badFormat();
      }
      final mime = _reqStr(row, 'mime');
      if (mime != 'image/png' && mime != 'image/jpeg') _badFormat();
      final origHash = _reqStr(row, 'original_hash');
      final modelHash = _reqStr(row, 'model_hash');
      if (!BackupSchema.isSha256Hex(origHash) ||
          !BackupSchema.isSha256Hex(modelHash)) {
        _badFormat();
      }
      final origSize = _reqInt(row, 'original_size', min: 1);
      final modelSize = _reqInt(row, 'model_size', min: 1);
      if (origSize > BackupSchema.maxOriginalAttachmentBytes ||
          modelSize > BackupSchema.maxModelAttachmentBytes) {
        throw const BackupFormatException(BackupFormatException.sizeLimit);
      }
      final width = _reqInt(row, 'width', min: 1);
      final height = _reqInt(row, 'height', min: 1);
      if (width > 16000 || height > 16000 || width * height > 40000000) {
        _badFormat();
      }
      if (_reqStr(row, 'state') != 'ready') _badFormat();
      _reqInt(row, 'created_at');

      final origPath = BackupSchema.originalAttachmentEntryPath(id, mime);
      final modelPath = BackupSchema.modelAttachmentEntryPath(id);
      for (final (path, size, hash, fileMime)
          in <(String, int, String, String)>[
            (origPath, origSize, origHash, mime),
            (modelPath, modelSize, modelHash, 'image/png'),
          ]) {
        final digest = manifest.files[path];
        if (digest == null || !archiveAttachmentPaths.contains(path)) {
          throw const BackupFormatException(
            BackupFormatException.missingAttachment,
          );
        }
        if (digest.size != size || digest.sha256 != hash) {
          throw const BackupFormatException(BackupFormatException.checksum);
        }
        expected[path] = ExpectedAttachmentFile(
          size: size,
          sha256: hash,
          mime: fileMime,
        );
      }
    }

    for (final path in archiveAttachmentPaths) {
      if (!expected.containsKey(path)) _badRef();
    }
    for (final path in manifest.files.keys) {
      if (path.startsWith('attachments/') && !expected.containsKey(path)) {
        _badRef();
      }
    }
    return expected;
  }

  static void validateConversationsAndMemories({
    required BackupManifest manifest,
    required Map<String, List<Map<String, Object?>>> tables,
    required Set<String> operationIds,
    required Map<String, Map<String, Object?>> attachmentRowsById,
    required Map<String, WorkspaceEntity> entities,
  }) {
    final sessions = <String>{};
    final turnSessionByInput = <String, String>{};

    if (manifest.conversations) {
      for (final row in tables['chat_conversations']!) {
        final id = BackupSchema.requireIdentifier(row['id']);
        if (!sessions.add(id)) _badFormat();
        final title = _reqStr(row, 'title').trim();
        if (title.isEmpty || title.runes.length > 100) _badFormat();
        _reqInt(row, 'revision', min: 1);
        _reqInt(row, 'created_at');
        _reqInt(row, 'updated_at');
        if (row['deleted_at'] != null) _badFormat();
      }

      final runsById = <String, AgentRun>{};
      final runSessionInputs = <String>{};
      for (final row in tables['agent_run_rows']!) {
        final id = BackupSchema.requireIdentifier(row['id']);
        final sessionId = BackupSchema.requireIdentifier(row['session_id']);
        final inputId = BackupSchema.requireIdentifier(row['input_id']);
        if (runsById.containsKey(id) ||
            !runSessionInputs.add('$sessionId:$inputId')) {
          _badFormat();
        }
        if (!sessions.contains(sessionId)) _badRef();
        final revision = _reqInt(row, 'revision', min: 1);
        final status = _reqStr(row, 'status');
        if (!_allowedRunStatuses.contains(status)) _badFormat();
        if (!BackupSchema.isSha256Hex(_reqStr(row, 'initial_request'))) {
          _badFormat();
        }
        late final AgentRun run;
        try {
          run = AgentRun.fromJson(_decodeJson(_reqStr(row, 'payload')));
        } on Object {
          _badFormat();
        }
        if (run.id != id ||
            run.sessionId != sessionId ||
            run.inputId != inputId ||
            run.revision != revision ||
            run.status.name != status ||
            run.proposal != null) {
          _badFormat();
        }
        for (final receiptId in run.receipts) {
          if (!operationIds.contains(receiptId)) _badRef();
        }
        for (final msg in run.history) {
          final attId = msg['_towork_attachment_id'];
          if (attId != null) {
            if (attId is! String) _badFormat();
            if (!attachmentRowsById.containsKey(attId)) _badRef();
          }
        }
        runsById[id] = run;
      }

      final turnRunIds = <String>{};
      final turnPositions = <String>{};
      for (final row in tables['chat_turns']!) {
        final inputId = BackupSchema.requireIdentifier(row['input_id']);
        final sessionId = BackupSchema.requireIdentifier(row['session_id']);
        final runId = BackupSchema.requireIdentifier(row['run_id']);
        if (turnSessionByInput.containsKey(inputId) || !turnRunIds.add(runId)) {
          _badFormat();
        }
        if (!sessions.contains(sessionId)) _badRef();
        final run = runsById[runId];
        if (run == null) _badRef();
        if (run.sessionId != sessionId || run.inputId != inputId) _badFormat();
        final content = _reqStr(row, 'content');
        if (content.trim().isEmpty || content.length > chatInputLimit) {
          _badFormat();
        }
        final position = _reqInt(row, 'position', min: 0);
        if (!turnPositions.add('$sessionId:$position')) _badFormat();
        final historyStart = _reqInt(row, 'history_start', min: 0);
        if (historyStart >= run.history.length ||
            run.history[historyStart]['role'] != 'user' ||
            run.history[historyStart]['content'] != content) {
          _badFormat();
        }
        _reqInt(row, 'created_at');
        _reqBit(row, 'agent_enabled');
        _optInt(row, 'undone_at');
        turnSessionByInput[inputId] = sessionId;
      }
      if (turnRunIds.length != runsById.length) _badRef();

      final eventKeys = <String>{};
      for (final row in tables['agent_run_events']!) {
        final runId = BackupSchema.requireIdentifier(row['run_id']);
        final seq = _reqInt(row, 'sequence', min: 1);
        if (!eventKeys.add('$runId:$seq')) _badFormat();
        if (!runsById.containsKey(runId)) _badRef();
        final event = _decodeJson(_reqStr(row, 'payload'));
        if (event['proposal_id'] != null ||
            event['proposal_digest'] != null ||
            event['proposal'] != null) {
          _badFormat();
        }
      }
    }

    if (!manifest.conversations) {
      for (final row in tables['local_attachments']!) {
        final inputId = row['input_id']! as String;
        if (turnSessionByInput.containsKey(inputId)) _badFormat();
      }
    }

    if (manifest.memories) {
      final stateRows = tables['local_memory_state']!;
      if (stateRows.length > 1) _badFormat();
      int? maxAllowedEpoch;
      if (stateRows.isNotEmpty) {
        final state = stateRows.single;
        if (_reqInt(state, 'id') != 1) _badFormat();
        maxAllowedEpoch = _reqInt(state, 'epoch', min: 0);
        _reqBit(state, 'paused');
        _reqInt(state, 'updated_at');
      }
      final activeRows = <String>{
        for (final e in entities.values)
          if (e.kind == WorkspaceEntityKind.dataRow && !e.isDeleted) e.id,
      };
      final memIds = <String>{};
      for (final row in tables['local_memories']!) {
        final id = BackupSchema.requireIdentifier(row['id']);
        if (!memIds.add(id)) _badFormat();
        final epoch = _reqInt(row, 'epoch', min: 0);
        if (maxAllowedEpoch != null && epoch > maxAllowedEpoch) _badFormat();
        final kindId = _reqStr(row, 'kind_id');
        if (kindId.length > 80 ||
            !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(kindId)) {
          _badFormat();
        }
        final content = _reqStr(row, 'content');
        if (content.trim().isEmpty ||
            content.length > 10000 ||
            content.contains('\u0000')) {
          _badFormat();
        }
        final source = _reqStr(row, 'source');
        if (source != 'manual' && source != 'ai') _badFormat();
        final conf = row['confidence'];
        if (conf is! num || !conf.isFinite || conf < 0 || conf > 1) {
          _badFormat();
        }
        row['confidence'] = conf.toDouble();
        _optInt(row, 'expires_at');
        _reqInt(row, 'version', min: 1);
        _reqInt(row, 'created_at');
        _reqInt(row, 'updated_at');
        if (row['deleted_at'] != null) _badFormat();

        final msgId = _optStr(row, 'source_message_id');
        final sessId = _optStr(row, 'source_session_id');
        final recId = _optStr(row, 'source_record_id');
        if (recId != null) {
          BackupSchema.requireIdentifier(recId);
          if (!activeRows.contains(recId)) _badRef();
        }
        if (!manifest.conversations) {
          if (msgId != null || sessId != null) _badRef();
        } else {
          if (msgId != null) {
            BackupSchema.requireIdentifier(msgId);
            final turnSess = turnSessionByInput[msgId];
            if (turnSess == null || (sessId != null && sessId != turnSess)) {
              _badRef();
            }
          }
          if (sessId != null) {
            BackupSchema.requireIdentifier(sessId);
            if (!sessions.contains(sessId)) _badRef();
          }
        }
      }
    }
  }
}
