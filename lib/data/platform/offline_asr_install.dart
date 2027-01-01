import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:sqlite3/sqlite3.dart';

/// A private, empty SQLite file provides an advisory lock per model. POSIX
/// file locks alone cannot serialize two Flutter engines in the same process.
/// The workspace database remains free while copying or hashing large files.
Future<void> withAsrInstallLock(
  Directory directory,
  Future<void> Function() action, {
  CancelToken? cancelToken,
}) async {
  await directory.parent.create(recursive: true);
  final lock = sqlite3.open('${directory.path}.install.sqlite');
  try {
    lock.execute('PRAGMA busy_timeout = 0');
    final waited = Stopwatch()..start();
    while (true) {
      if (cancelToken?.cancelError case final error?) throw error;
      try {
        lock.execute('BEGIN IMMEDIATE');
        break;
      } on SqliteException catch (error) {
        if ((error.resultCode & 255) != 5 ||
            waited.elapsed >= const Duration(minutes: 2)) {
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
    }
    await action();
  } finally {
    // Closing the empty transaction releases the reservation on every exit.
    lock.close();
  }
}

/// Only run while holding the model lock. Native asset copy can outlive the
/// originating engine, so a new owner must never reuse its staging path.
Future<void> withAsrStaging(
  Directory dir,
  Iterable<String> names,
  Future<void> Function(Directory staging) stage,
) async {
  await dir.create(recursive: true);
  await for (final item in dir.list(followLinks: false)) {
    if (item is Directory && item.path.startsWith('${dir.path}/.install-')) {
      await item.delete(recursive: true);
    }
  }
  for (final name in names) {
    final legacy = File('${dir.path}/$name.part');
    if (await legacy.exists()) await legacy.delete();
  }
  final staging = await dir.createTemp('.install-');
  try {
    await stage(staging);
  } finally {
    if (await staging.exists()) await staging.delete(recursive: true);
  }
}

// A verified, unchanged file is ready without re-reading 228 MB at every
// startup. Older installs get a single streaming check on a worker isolate.
String _stamp(FileStat stat, String hash) =>
    '$hash:${stat.size}:'
    '${stat.modified.microsecondsSinceEpoch}:${stat.changed.microsecondsSinceEpoch}';

File _receipt(File file) => File('${file.path}.verified');

bool asrFileReady(File file, int size, String? hash) {
  final stat = file.statSync();
  if (stat.type != FileSystemEntityType.file || stat.size != size) return false;
  if (hash == null) return true;
  try {
    final receipt = _receipt(file);
    return receipt.existsSync() &&
        receipt.lengthSync() < 256 &&
        receipt.readAsStringSync() == _stamp(stat, hash);
  } on FileSystemException {
    return false;
  } on FormatException {
    return false;
  }
}

Future<String> _hashFile(String path) => Isolate.run(() async {
  final digest = await sha256.bind(File(path).openRead()).first;
  return digest.toString();
});

Future<bool> adoptAsrFile(File file, int size, String? hash) async {
  if (asrFileReady(file, size, hash)) return true;
  final stat = await file.stat();
  if (hash == null ||
      stat.type != FileSystemEntityType.file ||
      stat.size != size ||
      await _hashFile(file.path) != hash) {
    return false;
  }
  await _receipt(file).writeAsString(_stamp(stat, hash), flush: true);
  return true;
}

/// Only after a negative integrity check and while holding the model lock.
/// A failed read throws in adoptAsrFile and therefore never enters here.
Future<void> discardRejectedAsrFile(File file) async {
  for (final rejected in [file, _receipt(file)]) {
    if (await FileSystemEntity.type(rejected.path, followLinks: false) ==
        FileSystemEntityType.file) {
      await rejected.delete();
    }
  }
}

Future<void> publishAsrFile(
  File part,
  File target,
  int size,
  String? hash, {
  CancelToken? cancelToken,
}) async {
  if (!await part.exists() ||
      await part.length() != size ||
      (hash != null && await _hashFile(part.path) != hash)) {
    throw StateError('Invalid offline model file');
  }
  if (cancelToken?.cancelError case final error?) throw error;
  await part.rename(target.path);
  if (hash != null) {
    await _receipt(target)
        .writeAsString(_stamp(await target.stat(), hash), flush: true);
  }
}
