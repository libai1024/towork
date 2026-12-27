import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../data/local/export_file.dart';
import '../data/platform/mobile_document_export.dart';

export '../data/local/csv_export.dart' show exportDataTableCsv;

typedef ExportDestination = Future<bool> Function(File source);

/// A system kill can skip the per-request finally block. Only the main app
/// opens document pickers. Run this once when that engine starts, never when
/// opening a quick panel alongside an ongoing export.
Future<void> clearInterruptedMobileExports() async {
  if (!Platform.isAndroid && !Platform.isIOS) return;
  final started = DateTime.now();
  try {
    final cache = await getApplicationCacheDirectory();
    await MobileDocumentExport.clearInterrupted(cache, started);
  } on Object {
    // An unavailable cache must never prevent startup.
  }
}

final exportDestinationProvider = Provider<ExportDestination?>((ref) {
  if (Platform.isAndroid || Platform.isIOS) {
    return const MobileDocumentExport().save;
  }
  return null;
});

/// Mobile uses a short-lived private file until the system picker responds.
/// Keep the existing desktop export location when no picker is installed.
final exportsDirectoryProvider = FutureProvider<Directory>((ref) async {
  final mobile = ref.watch(exportDestinationProvider) != null;
  final root = mobile
      ? await getApplicationCacheDirectory()
      : await getApplicationSupportDirectory();
  final name = mobile ? MobileDocumentExport.directoryName : 'exports';
  return Directory('${root.path}/$name').create(recursive: true);
});

final fileExportProvider = Provider<FileExport>((ref) {
  return FileExport(
    directory: () => ref.read(exportsDirectoryProvider.future),
    destination: ref.watch(exportDestinationProvider),
  );
});

class ExportReceipt {
  const ExportReceipt(this.name, {this.desktopPath});

  /// Suggested name only. The system picker may rename the actual file.
  final String name;
  final String? desktopPath;
  bool get picked => desktopPath == null;
}

/// Only one document picker can own a host at a time. Closing a screen while
/// preparing a file must not open a native dialog over an unrelated page.
class FileExport {
  FileExport({required this.directory, this.destination});

  final Future<Directory> Function() directory;
  final ExportDestination? destination;
  bool _busy = false;

  Future<ExportReceipt?> save(
    FutureOr<File> Function(Directory) prepare, {
    required bool Function() active,
  }) async {
    if (_busy || !active()) return null;
    _busy = true;
    Directory? batch;
    try {
      final root = await directory();
      if (!active()) return null;
      final pick = destination;
      if (pick != null) {
        // The OS may have evicted the cache after a previous request.
        await root.create(recursive: true);
        batch = await root.createTemp('item_');
      }
      if (!active()) return null;
      final file = await prepare(batch ?? root);
      if (pick != null) {
        if (!active()) return null;
        if (file.parent.absolute.path != batch!.absolute.path) {
          throw StateError('Export writer returned a different directory');
        }
        if (!await pick(file)) return null;
      }
      return ExportReceipt(
        file.uri.pathSegments.last,
        desktopPath: pick == null ? file.path : null,
      );
    } finally {
      if (batch != null) {
        try {
          await batch.delete(recursive: true);
        } on FileSystemException {
          // The host may have already evicted a temporary file.
        }
      }
      _busy = false;
    }
  }
}

Future<File> writeReportMarkdown(
  Directory directory,
  String id,
  String content,
) async {
  final file = _reportExportFile(directory, id, 'md');
  return Isolate.run(
    () => writeAtomicExport(file, (writer) => writer.writeStringSync(content)),
  );
}

Future<File> writeReportPng(Directory directory, String id, Uint8List bytes) {
  final file = _reportExportFile(directory, id, 'png');
  return Isolate.run(
    () => writeAtomicExport(file, (writer) => writer.writeFromSync(bytes)),
  );
}

File _reportExportFile(Directory directory, String id, String extension) {
  final stem = exportFileStem(id, fallback: 'snapshot');
  return File(
    '${directory.path}/report_${stem}_${DateTime.now().microsecondsSinceEpoch}.$extension',
  );
}
