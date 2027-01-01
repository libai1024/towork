import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:towork/data/backup/workspace_generations.dart';

Future<void> _fill(WorkspaceGeneration g, String marker) async {
  await g.attachments.create(recursive: true);
  await File('${g.attachments.path}/file').writeAsString(marker);
  final db = sqlite3.open(g.database.path);
  try {
    db.execute('CREATE TABLE label (value TEXT)');
    db.execute('INSERT INTO label VALUES (?)', [marker]);
  } finally {
    db.close();
  }
}

void _check(Directory root, String marker) {
  final lease = WorkspaceLease.open(root);
  try {
    final db = sqlite3.open(
      lease.active.database.path,
      mode: OpenMode.readOnly,
    );
    try {
      expect(db.select('SELECT * FROM label').single['value'], marker);
      expect(
        File('${lease.active.attachments.path}/file').readAsStringSync(),
        marker,
      );
    } finally {
      db.close();
    }
  } finally {
    lease.close();
  }
}

void main() {
  late Directory root;
  late WorkspaceGeneration original, staged;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('switch-test');
    original = WorkspaceGeneration(root);
    await _fill(original, 'old');
    staged = await original.createStaging();
    await _fill(staged, 'new');
  });
  tearDown(() => root.delete(recursive: true));
  Future<WorkspaceGeneration> replace({
    void Function(SwitchStep)? checkpoint,
    Future<File?> Function()? backup,
  }) => WorkspaceLease.publish(
    expected: original,
    staged: staged,
    importId: 'b1',
    digest: 'sha1',
    checkpoint: checkpoint,
    prepareRecovery:
        backup ?? () => File('${root.path}/point').writeAsString('verified'),
  );

  test('主窗口关闭后，快问或后台仍持有连接就不能提交', () async {
    final main = WorkspaceLease.open(root),
        assist = WorkspaceLease.open(root),
        background = WorkspaceLease.open(root);
    main.close();
    for (final client in [assist, background]) {
      await expectLater(
        replace(backup: () async => fail('必须先排他')),
        throwsA(isA<WorkspaceBusy>()),
      );
      _check(root, 'old');
      client.close();
    }
    final result = await replace(
      backup: () async {
        expect(() => WorkspaceLease.open(root), throwsA(isA<WorkspaceBusy>()));
        return null;
      },
    );
    _check(root, 'new');
    expect(result.alreadyImported('b1', 'sha1'), isTrue);
    expect(
      () => result.alreadyImported('b1', 'different'),
      throwsA(isA<WorkspaceChanged>()),
    );
    await expectLater(replace(), throwsA(isA<WorkspaceChanged>()));
  });

  test('恢复点写满磁盘时不切换', () async {
    await expectLater(
      replace(backup: () async => throw const FileSystemException('full')),
      throwsA(isA<FileSystemException>()),
    );
    _check(root, 'old');
  });

  for (final stop in SwitchStep.values) {
    test('在 $stop 中断后重开，不混用新旧附件', () async {
      await expectLater(
        replace(
          checkpoint: (step) {
            if (step == stop) throw StateError('stop');
          },
        ),
        throwsStateError,
      );
      final committed = stop == SwitchStep.committed;
      _check(root, committed ? 'new' : 'old');
      final next = WorkspaceLease.open(root);
      try {
        expect(next.active.alreadyImported('b1', 'sha1'), committed);
        expect(
          next.active.recoveryFile?.readAsStringSync(),
          committed ? 'verified' : null,
        );
      } finally {
        next.close();
      }
    });
  }
}
