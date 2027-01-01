// Run with dart run tool/probe_workspace_switch.dart. Each worker exits inside
// the real SQLite transaction without running finally blocks or closing files.
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';
import 'package:towork/data/backup/workspace_generations.dart';

Future<void> _write(WorkspaceGeneration g, String name) async {
  await g.attachments.create(recursive: true);
  final db = sqlite3.open(g.database.path);
  db.execute('CREATE TABLE proof (name TEXT)');
  db.execute('INSERT INTO proof VALUES (?)', [name]);
  db.close();
  await File('${g.attachments.path}/proof').writeAsString(name, flush: true);
}

Future<void> main(List<String> args) async {
  if (args.isNotEmpty) {
    final old = WorkspaceGeneration(Directory(args.first));
    final staged = await old.createStaging();
    await _write(staged, 'after');
    await WorkspaceLease.publish(
      expected: old,
      staged: staged,
      importId: 'probe',
      digest: 'test',
      prepareRecovery: () =>
          File('${staged.directory.path}/point')
              .writeAsString('before', flush: true),
      checkpoint: (s) {
        if (s.name == args.last) exit(77);
      },
    );
    throw StateError('Did not stop at the requested checkpoint');
  }
  for (final stop in SwitchStep.values) {
    final root = await Directory.systemTemp.createTemp('towork-crash_');
    try {
      await _write(WorkspaceGeneration(root), 'before');
      final process = await Process.run(Platform.resolvedExecutable, [
        'run',
        Platform.script.toFilePath(),
        root.path,
        stop.name,
      ]);
      if (process.exitCode != 77) {
        throw StateError('${process.exitCode} ${process.stderr}');
      }
      final lease = WorkspaceLease.open(root);
      final g = lease.active;
      final db = sqlite3.open(g.database.path, mode: OpenMode.readOnly);
      final expected = stop == SwitchStep.committed ? 'after' : 'before';
      try {
        if (db.select('SELECT name FROM proof').single['name'] != expected ||
            File('${g.attachments.path}/proof').readAsStringSync() !=
                expected ||
            g.alreadyImported('probe', 'test') != (expected == 'after') ||
            (expected == 'after' &&
                g.recoveryFile!.readAsStringSync() != 'before')) {
          throw StateError('Inconsistent state after $stop');
        }
        stdout.writeln('${stop.name}: $expected');
      } finally {
        db.close();
        lease.close();
      }
    } finally {
      await root.delete(recursive: true);
    }
  }
}
