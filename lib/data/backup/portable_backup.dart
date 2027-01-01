import 'dart:io';

import '../../domain/workspace/workspace_commands.dart';
import '../local/app_database.dart';
import 'package_archive_reader.dart';
import 'package_archive_writer.dart';
import 'package_manifest.dart';
import 'portable_snapshot_reader.dart';
import 'portable_stager.dart';

export 'package_manifest.dart'
    show BackupFileDigest, BackupFormatException, BackupManifest;

/// Creates, inspects and stages versioned, checksum-verified portable `.zip`
/// backups of a local ToWork workspace without mutating the active database.
class PortableBackup {
  PortableBackup(
    this.db,
    this.attachments, {
    required this.appVersion,
    DateTime Function()? clock,
    this.beforePublish,
  }) : _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final Directory attachments;
  final String appVersion;
  final DateTime Function() _clock;
  final void Function()? beforePublish;

  /// Captures a consistent snapshot of [db] and [attachments], builds and
  /// readback-verifies a sibling `.part` archive, then atomically renames it.
  Future<File> write(
    Directory directory, {
    required bool conversations,
    required bool memories,
    bool captures = false,
  }) async {
    final createdAt = _clock().toUtc();
    final backupId = newWorkspaceId('backup');
    return PortableSnapshotReader(db, attachments).withSnapshot(
      conversations: conversations,
      memories: memories,
      captures: captures,
      capturedAt: createdAt,
      write: (snapshot) => PackageArchiveWriter.writeAtomicZip(
        directory: directory,
        backupId: backupId,
        appVersion: appVersion,
        createdAt: createdAt,
        conversations: conversations,
        memories: memories,
        captures: captures,
        snapshot: snapshot,
        beforePublish: beforePublish,
      ),
    );
  }

  /// Performs full pre-flight validation of [file] (archive limits, inflation
  /// ratio, paths, symlinks, SHA-256 digests, schema version, allowlisted
  /// tables/columns, domain fields and cross-table references).
  static Future<BackupManifest> inspect(File file) =>
      PackageArchiveReader.inspect(file);

  /// Validates [file], restores into `emptyDestination/towork-free.sqlite` and
  /// `emptyDestination/attachments`, upgrades legacy schema 13 reports, and
  /// reconciles a reopened database connection before returning its manifest.
  static Future<BackupManifest> stage(File file, Directory emptyDestination) =>
      PortableStager.stage(file, emptyDestination);
}
