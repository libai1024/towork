import 'dart:io';

import 'package:flutter/services.dart';

/// Both hosts resolve the same dedicated cache folder. Only location-free
/// names cross the channel, never a data payload or an arbitrary source path.
class MobileDocumentExport {
  const MobileDocumentExport();

  static const directoryName = 'towork-exports';
  static const _channel = MethodChannel('towork/document-export');
  static final _batchName = RegExp(r'^item_[A-Za-z0-9_-]{1,64}$');

  static Future<void> clearInterrupted(
    Directory cache,
    DateTime started,
  ) async {
    final root = Directory('${cache.path}/$directoryName');
    if (await FileSystemEntity.type(root.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return;
    }
    await for (final entry in root.list(followLinks: false)) {
      if (entry is! Directory ||
          !_batchName.hasMatch(entry.uri.pathSegments.reversed.elementAt(1))) {
        continue;
      }
      try {
        if ((await entry.stat()).modified.isBefore(started)) {
          await entry.delete(recursive: true);
        }
      } on FileSystemException {
        // Another cleanup or the OS may already have removed this batch.
      }
    }
  }

  Future<bool> save(File source) async {
    final name = source.uri.pathSegments.last;
    final batch = source.uri.pathSegments.reversed.elementAt(1);
    final accepted = await _channel.invokeMethod<bool>('save', {
      'batch': batch,
      'name': name,
    });
    if (accepted == null) throw const FormatException('Missing export result');
    return accepted;
  }
}
