import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/backup/portable_backup.dart';
import '../data/backup/restore_target.dart';
import '../data/backup/workspace_generations.dart';
import '../data/local/app_database.dart';
import '../data/platform/backup_picker.dart';
import 'chat/chat_view_model.dart';
import 'exports.dart';
import 'local_database_provider.dart';
import 'local_workspace_session.dart';
import 'update/update_provider.dart';
import 'update/restart_readiness.dart';
import 'workspace_backup_contract.dart';
import 'workspace_host.dart';

WorkspaceBackupActions? createWorkspaceBackupActions(Ref ref) {
  if (ref.watch(localWorkspaceSessionProvider) == null) return null;
  final restart = ref.watch(workspaceRestartProvider);
  if (restart == null) return null;
  final connection = ref.watch(workspaceConnectionProvider).valueOrNull;
  if (connection == null) return null;
  final runtime = WorkspaceBackupRuntime(
    connection,
    ref.watch(fileExportProvider),
    appVersion: () async => (await ref.read(installedAppProvider.future)).label,
    restart: restart,
    ready: () =>
        !ref.read(chatViewModelProvider).isGenerating &&
        !(ref.read(localWorkspaceSessionProvider)?.automaticWorkHeld ?? true) &&
        ref.read(updateRestartGuardsProvider).every((check) => check()),
  );
  ref.onDispose(runtime.dispose);
  return runtime;
}

BackupCounts _counts(Map<String, int> counts) => BackupCounts(
  todos: counts['work_todos'] ?? 0,
  categories: counts['work_categories'] ?? 0,
  series: counts['work_todo_series'] ?? 0,
  tables: counts['work_data_tables'] ?? 0,
  tableRows: counts['work_data_rows'] ?? 0,
  reports: counts['local_reports'] ?? 0,
  chatSessions: counts['chat_conversations'] ?? 0,
  memories: counts['local_memories'] ?? 0,
  attachments: counts['local_attachments'] ?? 0,
);

BackupScope _scope(BackupManifest m) => BackupScope(
  includeChats: m.conversations,
  includeMemories: m.memories,
  includeCaptures: m.captures,
);

BackupRecoveryPoint _point(BackupManifest m) => BackupRecoveryPoint(
  id: m.id,
  createdAt: m.createdAt,
  identity: BackupIdentity(userId: m.userId),
  counts: _counts(m.counts),
  scope: _scope(m),
  schemaVersion: m.schemaVersion,
  appVersion: m.appVersion,
);

Future<T> _guard<T>(Future<T> Function() operation) async {
  try {
    return await operation();
  } on WorkspaceBackupException {
    rethrow;
  } on WorkspaceBusy {
    throw const WorkspaceBackupException(WorkspaceBackupErrorCode.busy);
  } on WorkspaceChanged {
    throw const WorkspaceBackupException(WorkspaceBackupErrorCode.changed);
  } on BackupPickTooLarge {
    throw const WorkspaceBackupException(WorkspaceBackupErrorCode.sizeLimit);
  } on BackupFormatException catch (e) {
    if (e.code == BackupFormatException.writeFailed) {
      throw const WorkspaceBackupException(WorkspaceBackupErrorCode.storage);
    }
    throw WorkspaceBackupException(
      WorkspaceBackupErrorCode.tryParse(e.code) ??
          WorkspaceBackupErrorCode.invalidFormat,
    );
  } on FormatException {
    throw const WorkspaceBackupException(
      WorkspaceBackupErrorCode.invalidFormat,
    );
  } on Object {
    throw const WorkspaceBackupException(WorkspaceBackupErrorCode.storage);
  }
}

typedef _Source = ({File file, String digest, String target});
Future<String> _digest(File file) async =>
    (await sha256.bind(file.openRead()).first).toString();

class WorkspaceBackupRuntime implements WorkspaceBackupActions {
  WorkspaceBackupRuntime(
    this.connection,
    this.exporter, {
    required this.appVersion,
    required this.restart,
    required this.ready,
    this.pick = pickBackupFile,
    this.now = DateTime.now,
  });
  final WorkspaceConnection connection;
  final FileExport exporter;
  final FutureOr<String> Function() appVersion;
  final RestartWorkspace restart;
  final bool Function() ready;
  final Future<({File file, String name})?> Function() pick;
  final DateTime Function() now;
  WorkspaceGeneration get _current => connection.lease.active;
  final _pending = <BackupPreview, _Source>{};
  bool _disposed = false, _committing = false;
  static const _reminders = 'backup.reminders';
  String get _last => 'backup.last.${_current.name ?? 'initial'}';

  void dispose() {
    _disposed = true;
    for (final preview in _pending.keys.toList()) {
      unawaited(discardPreview(preview));
    }
  }

  static const _interval = 14;
  Future<BackupStatus> _reminderStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_reminders) ?? true;
    final timestamp = prefs.getInt(_last);
    final last = timestamp == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(timestamp);
    return BackupStatus(
      lastBackupAt: last,
      reminderEnabled: enabled,
      reminderIntervalDays: _interval,
      reminderDue:
          enabled &&
          (last == null || now().difference(last).inDays >= _interval),
    );
  }

  @override
  Future<bool> reminderDue() async => (await _reminderStatus()).reminderDue;

  @override
  Future<BackupStatus> loadStatus() => _guard(() async {
    final status = await _reminderStatus();
    final row = await connection.db
        .select(connection.db.localProfiles)
        .getSingle();
    final file = _current.recoveryFile;
    BackupRecoveryPoint? point;
    if (file != null) {
      try {
        point = _point(await PortableBackup.inspect(file));
      } on Object {
        // A damaged local copy must not disable independent export or import.
      }
    }
    return BackupStatus(
      lastBackupAt: status.lastBackupAt,
      reminderEnabled: status.reminderEnabled,
      reminderIntervalDays: status.reminderIntervalDays,
      currentIdentity: BackupIdentity(
        userId: row.localUserId,
        nickname: row.nickname,
      ),
      reminderDue: status.reminderDue,
      latestRecoveryPoint: point,
      pointUnavailable: file != null && point == null,
    );
  });

  @override
  Future<BackupStatus> setReminderEnabled(bool enabled) => _guard(() async {
    if (!await (await SharedPreferences.getInstance()).setBool(
      _reminders,
      enabled,
    )) {
      throw const FileSystemException();
    }
    return loadStatus();
  });

  @override
  Future<BackupExportReceipt?> exportBackup({
    BackupScope scope = const BackupScope(),
    BackupProgressCallback? onProgress,
    bool Function()? active,
  }) => _guard(() async {
    bool live() => !_disposed && (active?.call() ?? true);
    if (_committing) throw const WorkspaceBusy();
    late BackupManifest manifest;
    final saved = await exporter.save((directory) async {
      onProgress?.call(const BackupProgress(BackupStage.preparingExport));
      final backup = PortableBackup(
        connection.db,
        _current.attachments,
        appVersion: await appVersion(),
      );
      final file = await backup.write(
        directory,
        conversations: scope.includeChats,
        memories: scope.includeMemories,
        captures: scope.includeCaptures,
      );
      onProgress?.call(const BackupProgress(BackupStage.verifyingExport));
      manifest = await PortableBackup.inspect(file);
      onProgress?.call(const BackupProgress(BackupStage.savingExport));
      return file;
    }, active: live);
    if (saved == null) return null;
    await (await SharedPreferences.getInstance()).setInt(
      _last,
      now().millisecondsSinceEpoch,
    );
    return BackupExportReceipt(
      backupId: manifest.id,
      suggestedName: saved.name,
      createdAt: manifest.createdAt,
      counts: _counts(manifest.counts),
      scope: scope,
      picked: saved.picked,
    );
  });

  @override
  Future<BackupPreview?> selectAndValidateBackup({
    BackupProgressCallback? onProgress,
    bool Function()? active,
  }) => _guard(() async {
    if (_disposed || active?.call() == false) return null;
    final source = await pick();
    if (source == null) return null;
    try {
      final preview = await _preview(
        source.file,
        source.name,
        null,
        onProgress,
      );
      if (!_disposed && active?.call() != false) return preview;
      await discardPreview(preview);
      return null;
    } catch (_) {
      await _discardFile(source.file);
      rethrow;
    }
  });

  @override
  Future<BackupPreview> previewRecoveryPoint(
    BackupRecoveryPoint point, {
    BackupProgressCallback? onProgress,
  }) => _guard(() async {
    final file = _current.recoveryFile;
    if (file == null) throw const WorkspaceChanged();
    return _preview(file, 'rollback.zip', point, onProgress);
  });

  Future<BackupPreview> _preview(
    File file,
    String name,
    BackupRecoveryPoint? recovery,
    BackupProgressCallback? progress,
  ) async {
    progress?.call(const BackupProgress(BackupStage.selected));
    progress?.call(const BackupProgress(BackupStage.validating));
    final digest = await _digest(file);
    final m = await PortableBackup.inspect(file);
    if (recovery != null && m.id != recovery.id) throw const WorkspaceChanged();
    final target = await RestoreTarget.read(connection.db);
    if (_disposed || digest != await _digest(file)) {
      throw const WorkspaceChanged();
    }
    final p = BackupPreview(
      backupId: m.id,
      displayName: name,
      createdAt: m.createdAt,
      appVersion: m.appVersion,
      schemaVersion: m.schemaVersion,
      sourceIdentity: BackupIdentity(userId: m.userId),
      targetIdentity: BackupIdentity(
        userId: target.userId,
        nickname: target.nickname,
      ),
      counts: _counts(m.counts),
      targetCounts: _counts(target.counts),
      scope: _scope(m),
      source: recovery == null
          ? BackupSourceKind.file
          : BackupSourceKind.recoveryPoint,
      targetIsEmpty: target.empty,
    );
    _pending[p] = (file: file, digest: digest, target: target.digest);
    progress?.call(const BackupProgress(BackupStage.preview));
    return p;
  }

  @override
  Future<void> discardPreview(BackupPreview preview) async {
    final source = _pending.remove(preview);
    if (source != null && preview.source == BackupSourceKind.file) {
      await _discardFile(source.file);
    }
  }

  @override
  Future<BackupRestoreReceipt> confirmRestore(
    BackupPreview preview, {
    required bool allowReplace,
    BackupProgressCallback? onProgress,
  }) => _guard(() async {
    final source = _pending[preview];
    if (source == null || (!allowReplace && !preview.targetIsEmpty)) {
      throw const WorkspaceChanged();
    }
    if (_disposed || _committing || !ready()) throw const WorkspaceBusy();
    _committing = true;
    try {
      if (!await source.file.exists() ||
          source.digest != await _digest(source.file)) {
        throw const WorkspaceChanged();
      }
      if (_current.alreadyImported(preview.backupId, source.digest)) {
        await discardPreview(preview);
        return _receipt(preview, duplicate: true);
      }
      onProgress?.call(const BackupProgress(BackupStage.userConfirmed));
      final staged = await _current.createStaging();
      var published = false;
      try {
        onProgress?.call(const BackupProgress(BackupStage.staging));
        final manifest = await PortableBackup.stage(
          source.file,
          staged.directory,
        );
        if (manifest.id != preview.backupId ||
            source.digest != await _digest(source.file) ||
            (await RestoreTarget.read(connection.db)).digest != source.target) {
          throw const WorkspaceChanged();
        }
        if (_disposed || !ready() || !_pending.containsKey(preview)) {
          throw const WorkspaceBusy();
        }
        final version = await appVersion();
        if (_disposed || !ready() || !_pending.containsKey(preview)) {
          throw const WorkspaceBusy();
        }
        onProgress?.call(const BackupProgress(BackupStage.committing));
        return await restart(
          () => _guard(() async {
            await connection.close();
            BackupRecoveryPoint? recovery;
            await WorkspaceLease.publish(
              expected: _current,
              staged: staged,
              importId: preview.backupId,
              digest: source.digest,
              prepareRecovery: () async {
                final old = AppDatabase.background(_current.database);
                try {
                  final actual = await RestoreTarget.read(old);
                  if (actual.digest != source.target) {
                    throw const WorkspaceChanged();
                  }
                  final pending = await old
                      .customSelect(
                        "SELECT 1 FROM capture_log WHERE commit_state='staged' LIMIT 1",
                      )
                      .get();
                  if (pending.isNotEmpty) throw const WorkspaceBusy();
                  final next = AppDatabase.background(staged.database);
                  try {
                    await retireReplacedNotifications(old, next);
                  } finally {
                    await next.close();
                  }
                  if (actual.empty) return null;
                  final file =
                      await PortableBackup(
                        old,
                        _current.attachments,
                        appVersion: version,
                      ).write(
                        staged.directory,
                        conversations: true,
                        memories: true,
                        captures: true,
                      );
                  final point = await PortableBackup.inspect(file);
                  if (point.userId != actual.userId ||
                      !point.conversations ||
                      !point.captures ||
                      !point.memories) {
                    throw const WorkspaceChanged();
                  }
                  recovery = _point(point);
                  return file;
                } finally {
                  await old.close();
                }
              },
            );
            published = true;
            await discardPreview(preview);
            return _receipt(preview, point: recovery);
          }),
        );
      } finally {
        if (!published) await _clean(staged.directory);
      }
    } finally {
      _committing = false;
    }
  });

  BackupRestoreReceipt _receipt(
    BackupPreview p, {
    BackupRecoveryPoint? point,
    bool duplicate = false,
  }) => BackupRestoreReceipt(
    backupId: p.backupId,
    restoredAt: now(),
    restoredIdentity: p.sourceIdentity,
    counts: p.counts,
    createdRecoveryPoint: point,
    deduplicated: duplicate,
  );

  Future<void> _discardFile(File file) async {
    try {
      await file.delete();
      await file.parent.delete();
    } on FileSystemException {
      // Never recursively remove a picker's parent directory.
    }
  }

  Future<void> _clean(Directory directory) async {
    try {
      await directory.delete(recursive: true);
    } on FileSystemException {
      // Cache eviction or a prior cleanup must not turn success into failure.
    }
  }
}
