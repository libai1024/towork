import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart'
    show ArchiveFile, OutputFileStream, ZipEncoder;

import 'package_archive_reader.dart';
import 'package_manifest.dart';
import 'package_schema.dart';
import 'portable_snapshot_reader.dart';

/// Encodes a consistent workspace snapshot to a temporary `.part` ZIP file,
/// readback-verifies every entry, and atomically publishes the archive.
abstract final class PackageArchiveWriter {
  static Future<File> writeAtomicZip({
    required Directory directory,
    required String backupId,
    required String appVersion,
    required DateTime createdAt,
    required bool conversations,
    required bool memories,
    bool captures = false,
    required PortableWorkspaceSnapshot snapshot,
    void Function()? beforePublish,
  }) async {
    if (await FileSystemEntity.type(directory.path, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const BackupFormatException(BackupFormatException.invalidPath);
    }
    await directory.create(recursive: true);

    final stamp = createdAt.toUtc().microsecondsSinceEpoch;
    final shortId = backupId.length > 16 ? backupId.substring(0, 16) : backupId;
    final target = File(
      '${directory.path}/towork_backup_${stamp}_$shortId.zip',
    );
    final draft = File('${target.path}.part');

    final inScope = BackupSchema.inScopeTables(
      schemaVersion: snapshot.schemaVersion,
      conversations: conversations,
      memories: memories,
      captures: captures,
    );
    final encodedTables = <String, Uint8List>{};
    final digests = <String, BackupFileDigest>{};

    for (final table in inScope) {
      final path = BackupSchema.tableEntryPath(table);
      final payload = jsonEncode(<String, Object?>{
        'table': table,
        'schema_version': snapshot.schemaVersion,
        'rows': snapshot.tables[table] ?? const <Map<String, Object?>>[],
      });
      final bytes = Uint8List.fromList(utf8.encode(payload));
      if (bytes.length > BackupSchema.maxTableFileBytes) {
        throw const BackupFormatException(BackupFormatException.sizeLimit);
      }
      encodedTables[path] = bytes;
      digests[path] = BackupFileDigest(
        size: bytes.length,
        sha256: BackupSchema.sha256Bytes(bytes),
      );
    }

    final sortedAttachments = snapshot.attachmentFiles.keys.toList()..sort();
    for (final path in sortedAttachments) {
      digests[path] = snapshot.attachmentFiles[path]!.digest;
    }
    final totalBytes = digests.values.fold<int>(
      0,
      (sum, file) => sum + file.size,
    );
    if (digests.length + 1 > BackupSchema.maxArchiveEntries ||
        totalBytes > BackupSchema.maxTotalUncompressedBytes) {
      throw const BackupFormatException(BackupFormatException.sizeLimit);
    }

    final manifest = BackupManifest(
      id: backupId,
      userId: snapshot.userId,
      createdAt: createdAt,
      counts: snapshot.counts,
      conversations: conversations,
      memories: memories,
      captures: captures,
      schemaVersion: snapshot.schemaVersion,
      appVersion: BackupSchema.requireAppVersion(appVersion),
      files: digests,
    );
    final manifestBytes = Uint8List.fromList(
      utf8.encode(
        const JsonEncoder.withIndent('  ').convert(manifest.toJson()),
      ),
    );
    if (manifestBytes.length > BackupSchema.maxManifestBytes) {
      throw const BackupFormatException(BackupFormatException.sizeLimit);
    }

    try {
      draft.createSync(exclusive: true);
    } on FileSystemException {
      throw const BackupFormatException(BackupFormatException.writeFailed);
    }
    try {
      if (target.existsSync()) {
        throw const BackupFormatException(BackupFormatException.writeFailed);
      }
      final out = OutputFileStream(draft.path);
      try {
        final zip = ZipEncoder()..startEncode(out, modified: createdAt.toUtc());
        zip.add(ArchiveFile.bytes(BackupSchema.manifestPath, manifestBytes));
        for (final entry in encodedTables.entries) {
          zip.add(ArchiveFile.bytes(entry.key, entry.value));
        }
        // Read exactly one bounded image at a time under the attachment lock.
        for (final path in sortedAttachments) {
          final bytes = await _readImage(snapshot.attachmentFiles[path]!);
          zip.add(ArchiveFile.noCompress(path, bytes.length, bytes));
        }
        zip.endEncode();
      } finally {
        out.closeSync();
      }
      final syncHandle = draft.openSync(mode: FileMode.append);
      try {
        syncHandle.flushSync();
      } finally {
        syncHandle.closeSync();
      }

      beforePublish?.call();

      final verified = await PackageArchiveReader.inspect(draft);
      if (verified.id != manifest.id ||
          verified.userId != manifest.userId ||
          verified.schemaVersion != manifest.schemaVersion ||
          verified.conversations != manifest.conversations ||
          verified.memories != manifest.memories ||
          !_sameCounts(verified.counts, manifest.counts)) {
        throw const BackupFormatException(BackupFormatException.checksum);
      }
      if (target.existsSync()) {
        throw const BackupFormatException(BackupFormatException.writeFailed);
      }
      return await draft.rename(target.path);
    } on BackupFormatException {
      rethrow;
    } on FileSystemException {
      throw const BackupFormatException(BackupFormatException.writeFailed);
    } finally {
      if (draft.existsSync()) {
        try {
          draft.deleteSync();
        } on FileSystemException {
          // Best-effort temporary cleanup.
        }
      }
    }
  }

  static Future<Uint8List> _readImage(PinnedAttachment image) async {
    final file = image.file;
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.link) {
      throw const BackupFormatException(BackupFormatException.invalidPath);
    }
    if (type != FileSystemEntityType.file) {
      throw const BackupFormatException(
        BackupFormatException.missingAttachment,
      );
    }
    if (await file.length() != image.digest.size) {
      throw const BackupFormatException(BackupFormatException.checksum);
    }
    final bytes = await file.readAsBytes();
    if (bytes.length != image.digest.size ||
        BackupSchema.sha256Bytes(bytes) != image.digest.sha256) {
      throw const BackupFormatException(BackupFormatException.checksum);
    }
    return bytes;
  }

  static bool _sameCounts(Map<String, int> a, Map<String, int> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }
}
