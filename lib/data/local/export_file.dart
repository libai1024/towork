import 'dart:convert';
import 'dart:io';

import 'package:characters/characters.dart';

/// Keep the file, timestamp, extension and temporary suffix within the
/// filesystem's component limit, including CJK and joined emoji names.
String exportFileStem(String name, {required String fallback}) {
  final safe = name
      .replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001F\u007F]'), '_')
      .trim()
      .replaceFirst(RegExp(r'^[. ]+'), '');
  final stem = StringBuffer();
  var remaining = 180;
  for (final character in safe.characters) {
    remaining -= utf8.encode(character).length;
    if (remaining < 0) break;
    stem.write(character);
  }
  return stem.isEmpty ? fallback : stem.toString().trimRight();
}

/// Build and flush a private sibling before publishing. Only the writer that
/// created the temporary file can remove it. A timestamp collision must not
/// overwrite a previous export.
File writeAtomicExport(
  File file,
  void Function(RandomAccessFile) write, {
  void Function(File draft)? validate,
}) {
  final draft = File('${file.path}.part')..createSync(exclusive: true);
  try {
    if (file.existsSync()) {
      throw const FileSystemException('Export already exists');
    }
    final writer = draft.openSync(mode: FileMode.writeOnly);
    try {
      write(writer);
      writer.flushSync();
    } finally {
      writer.closeSync();
    }
    validate?.call(draft);
    return draft.renameSync(file.path);
  } finally {
    if (draft.existsSync()) draft.deleteSync();
  }
}
