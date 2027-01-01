import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

class WorkspaceBusy implements Exception {
  const WorkspaceBusy();
}

class WorkspaceChanged implements Exception {
  const WorkspaceChanged();
}

enum SwitchStep { locked, recoveryVerified, pointerWritten, committed }

/// Only generated directory names go into the selector. The original location
/// has no selector row and stays usable with its WAL and attachments intact.
class WorkspaceGeneration {
  const WorkspaceGeneration(
    this.root, {
    this.name,
    this.importId,
    this.digest,
    this.recovery,
  });

  final Directory root;
  final String? name, importId, digest, recovery;
  static final _safeName = RegExp(r'^gen_[a-zA-Z0-9_-]{1,64}$');

  Directory _directory(String value) {
    if (!_safeName.hasMatch(value)) {
      throw const FormatException('Invalid generation');
    }
    return Directory('${root.path}/workspaces/$value');
  }

  Directory get directory => name == null ? root : _directory(name!);
  File get database => File('${directory.path}/towork-free.sqlite');
  Directory get attachments => Directory('${directory.path}/attachments');
  File? get recoveryFile => recovery == null
      ? null
      : File('${_directory(recovery!).path}/rollback.zip');

  Future<WorkspaceGeneration> createStaging() async {
    final parent = await Directory('${root.path}/workspaces')
        .create(recursive: true);
    final dir = await parent.createTemp('gen_');
    return WorkspaceGeneration(
      root,
      name: dir.path.split(Platform.pathSeparator).last,
    );
  }

  bool alreadyImported(String id, String checksum) {
    if (id != importId) return false;
    if (digest != checksum) throw const WorkspaceChanged();
    return true;
  }
}

/// A read transaction lives as long as each engine's workspace connection.
/// All engines (including Workmanager) use the same rollback-journal selector.
/// Its exclusive transaction both fences new opens and atomically publishes
/// one directory, import identity and recovery point. Process death releases
/// locks and SQLite rolls back any uncommitted pointer.
class WorkspaceLease {
  WorkspaceLease._(this._control, this.active);
  final Database _control;
  final WorkspaceGeneration active;

  static WorkspaceLease open(Directory root, {bool exclusive = false}) {
    root.createSync(recursive: true);
    final control = sqlite3.open('${root.path}/workspace-selector.sqlite');
    try {
      control.execute('PRAGMA busy_timeout=${exclusive ? 0 : 200}');
      if (control.select('PRAGMA journal_mode').single.values.first !=
          'delete') {
        throw const FormatException('Unexpected workspace journal');
      }
      control.execute(
        'CREATE TABLE IF NOT EXISTS active (id INTEGER PRIMARY KEY CHECK(id=1), name TEXT NOT NULL, import_id TEXT NOT NULL, digest TEXT NOT NULL, recovery TEXT)',
      );
      control.execute(exclusive ? 'BEGIN EXCLUSIVE' : 'BEGIN');
      final rows = control.select('SELECT * FROM active');
      final row = rows.isEmpty ? null : rows.single;
      final generation = WorkspaceGeneration(
        root,
        name: row?['name'] as String?,
        importId: row?['import_id'] as String?,
        digest: row?['digest'] as String?,
        recovery: row?['recovery'] as String?,
      );
      if (generation.name != null &&
          (!generation.database.existsSync() ||
              !generation.attachments.existsSync())) {
        throw const FileSystemException('Incomplete active workspace');
      }
      return WorkspaceLease._(control, generation);
    } catch (e) {
      control.close();
      if (e is SqliteException && (e.resultCode == 5 || e.resultCode == 6)) {
        throw const WorkspaceBusy();
      }
      rethrow;
    }
  }

  void close() => _control.close();

  /// Called only after the local engine has disposed its entire workspace.
  /// The callback rechecks the preview and returns a verified private backup
  /// for a nonempty target. Never publish if another engine still has a lease.
  static Future<WorkspaceGeneration> publish({
    required WorkspaceGeneration expected,
    required WorkspaceGeneration staged,
    required String importId,
    required String digest,
    required Future<File?> Function() prepareRecovery,
    void Function(SwitchStep)? checkpoint,
  }) async {
    final lease = open(expected.root, exclusive: true);
    try {
      final current = lease.active;
      if (current.name != expected.name ||
          staged.name == null ||
          staged.name == current.name ||
          staged.root.absolute.path != expected.root.absolute.path ||
          !await staged.database.exists() ||
          !await staged.attachments.exists()) {
        throw const WorkspaceChanged();
      }
      if (current.alreadyImported(importId, digest)) return current;
      checkpoint?.call(SwitchStep.locked);
      final recovery = await prepareRecovery();
      final result = WorkspaceGeneration(
        expected.root,
        name: staged.name,
        importId: importId,
        digest: digest,
        recovery: recovery == null ? current.recovery : staged.name,
      );
      if (recovery != null) await recovery.rename(result.recoveryFile!.path);
      checkpoint?.call(SwitchStep.recoveryVerified);
      lease._control.execute(
        'INSERT OR REPLACE INTO active (id,name,import_id,digest,recovery) VALUES(1,?,?,?,?)',
        [result.name, importId, digest, result.recovery],
      );
      checkpoint?.call(SwitchStep.pointerWritten);
      lease._control.execute('COMMIT');
      checkpoint?.call(SwitchStep.committed);
      return result;
    } finally {
      lease.close();
    }
  }
}
