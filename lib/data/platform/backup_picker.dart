import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';

import '../backup/package_schema.dart';
import 'mobile_document_export.dart';

/// Use the same app-private cache as the export picker. On the next cold
/// start its cleanup also covers copies abandoned after a process exit.
Future<Directory> createBackupPickerBatch(Directory cache) async {
  final root = Directory('${cache.path}/${MobileDocumentExport.directoryName}');
  await root.create(recursive: true);
  if (await FileSystemEntity.type(root.path, followLinks: false) !=
      FileSystemEntityType.directory) {
    throw const FileSystemException('Invalid document cache');
  }
  return root.createTemp('item_');
}

/// Stream the selected document into an app-private, size-bounded copy.
/// Document providers may return a content URI, not a filesystem path.
Future<({File file, String name})?> pickBackupFile() async {
  final source = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'ZIP',
        extensions: ['zip'],
        mimeTypes: ['application/zip', 'application/x-zip-compressed'],
        uniformTypeIdentifiers: ['public.zip-archive'],
      ),
    ],
  );
  if (source == null) return null;
  const limit = BackupSchema.maxArchiveBytes;
  if (await source.length() > limit) throw const BackupPickTooLarge();
  final folder = await createBackupPickerBatch(
    await getApplicationCacheDirectory(),
  );
  final file = File('${folder.path}/source.zip');
  try {
    var bytes = 0;
    await source
        .openRead()
        .map<List<int>>((chunk) {
          bytes += chunk.length;
          if (bytes > limit) throw const BackupPickTooLarge();
          return chunk;
        })
        .pipe(file.openWrite());
    return (file: file, name: source.name);
  } catch (_) {
    await folder.delete(recursive: true);
    rethrow;
  }
}

class BackupPickTooLarge implements Exception {
  const BackupPickTooLarge();
}
