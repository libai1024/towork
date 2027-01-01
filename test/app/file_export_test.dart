import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/exports.dart';
import 'package:towork/data/platform/backup_picker.dart';
import 'package:towork/data/platform/mobile_document_export.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory cache;
  late Directory root;
  setUp(() {
    cache = Directory.systemTemp.createTempSync('towork_picker_test_');
    root = Directory('${cache.path}/${MobileDocumentExport.directoryName}')
      ..createSync();
  });
  tearDown(() => cache.deleteSync(recursive: true));

  File prepare(Directory directory) =>
      File('${directory.path}/周报 #%.md')..writeAsStringSync('sample');

  FileExport service([ExportDestination? destination]) =>
      FileExport(directory: () async => root, destination: destination);

  test('native contract sends names only and waits for a real reply', () async {
    const channel = MethodChannel('towork/document-export');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final file = prepare(root.createTempSync('item_'));
    final batch = file.uri.pathSegments.reversed.elementAt(1);
    const picker = MobileDocumentExport();
    for (final accepted in [true, false, null]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'save');
        expect(call.arguments, {'batch': batch, 'name': '周报 #%.md'});
        return accepted;
      });
      if (accepted == null) {
        await expectLater(picker.save(file), throwsFormatException);
      } else {
        expect(await picker.save(file), accepted);
      }
    }
  });

  test(
    'only one picker opens and each batch is removed after the reply',
    () async {
      final entered = Completer<File>();
      final pending = Completer<bool>();
      final files = service((file) {
        entered.complete(file);
        return pending.future;
      });
      final first = files.save(prepare, active: () => true);
      final source = await entered.future;
      expect(source.readAsStringSync(), 'sample');
      expect(source.parent.parent.path, root.path);
      expect(
        await files.save((_) => fail('duplicate export'), active: () => true),
        isNull,
      );
      pending.complete(true);
      final receipt = await first;
      expect(receipt!.name, '周报 #%.md');
      expect(receipt.picked, isTrue);
      expect(receipt.desktopPath, isNull);
      expect(source.parent.existsSync(), isFalse);
      expect(root.listSync(), isEmpty);
    },
  );

  test(
    'cancel, error, cache eviction and retry leave siblings untouched',
    () async {
      final sentinel = root.createTempSync('item_other');
      var attempts = 0;
      final files = service((file) async {
        if (++attempts == 1) return false;
        if (attempts == 2) throw PlatformException(code: 'export_destination');
        return true;
      });
      expect(await files.save(prepare, active: () => true), isNull);
      expect(root.listSync().single.path, sentinel.path);
      await expectLater(
        files.save(prepare, active: () => true),
        throwsA(isA<PlatformException>()),
      );
      expect(root.listSync().single.path, sentinel.path);
      root.deleteSync(recursive: true);
      expect((await files.save(prepare, active: () => true))?.picked, isTrue);
      expect(root.listSync(), isEmpty);
    },
  );

  test(
    'leaving while preparing cancels before opening a system dialog',
    () async {
      final files = service((_) => fail('screen is closed'));
      var active = false;
      expect(
        await files.save(
          (_) => fail('already offscreen'),
          active: () => active,
        ),
        isNull,
      );
      active = true;
      expect(
        await files.save((directory) {
          active = false;
          return prepare(directory);
        }, active: () => active),
        isNull,
      );
      expect(root.listSync(), isEmpty);
    },
  );

  test(
    'failed writers cannot send or remove files outside their batch',
    () async {
      final external = prepare(cache);
      final files = service((_) => fail('unexpected picker'));
      await expectLater(
        files.save((_) => external, active: () => true),
        throwsStateError,
      );
      expect(external.readAsStringSync(), 'sample');
      await expectLater(
        files.save((directory) {
          prepare(directory);
          throw const FileSystemException('interrupted');
        }, active: () => true),
        throwsA(isA<FileSystemException>()),
      );
      expect(root.listSync(), isEmpty);
    },
  );

  test('a desktop export keeps its file and reports the real path', () async {
    final receipt = await service().save(prepare, active: () => true);
    expect(receipt!.picked, isFalse);
    expect(File(receipt.desktopPath!).readAsStringSync(), 'sample');
    expect(receipt.name, '周报 #%.md');
  });

  test('中断后只清理已选备份的私有副本，保留原件和本次临时目录', () async {
    final original = File('${cache.path}/user.zip')
      ..writeAsStringSync('content');
    final batch = await createBackupPickerBatch(cache);
    final copy = await original.copy('${batch.path}/source.zip');
    await MobileDocumentExport.clearInterrupted(cache, DateTime(2000));
    expect(copy.existsSync(), isTrue);
    await MobileDocumentExport.clearInterrupted(cache, DateTime(3000));
    expect(batch.existsSync(), isFalse);
    expect(original.readAsStringSync(), 'content');
    root.deleteSync();
    Link(root.path).createSync(cache.path);
    await expectLater(
      createBackupPickerBatch(cache),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('a cold start removes abandoned batches only and skips links', () async {
    final batch = root.createTempSync('item_');
    prepare(batch);
    final other = root.createTempSync('other_');
    final link = Link('${root.path}/item_link')..createSync(other.path);
    final sibling = prepare(root);
    await MobileDocumentExport.clearInterrupted(cache, DateTime(2000));
    expect(batch.existsSync(), isTrue);
    await MobileDocumentExport.clearInterrupted(
      cache,
      DateTime.now().add(const Duration(seconds: 1)),
    );
    expect(batch.existsSync(), isFalse);
    expect(other.existsSync(), isTrue);
    expect(link.existsSync(), isTrue);
    expect(sibling.readAsStringSync(), 'sample');
    root.deleteSync(recursive: true);
    final unrelated = cache.createTempSync('item_');
    Link(root.path).createSync(cache.path);
    await MobileDocumentExport.clearInterrupted(cache, DateTime(3000));
    expect(unrelated.existsSync(), isTrue);
  });
}
