import 'dart:io';

import '../../domain/reports/report_documents.dart';
import '../local/app_database.dart';
import '../local/activity_schema.dart';
import '../local/local_text_search.dart';
import '../local/memory_review_schema.dart';
import '../local/report_archive_migration.dart';
import '../local/workspace_snapshot_reader.dart';
import 'package_archive_reader.dart';
import 'package_manifest.dart';
import 'package_schema.dart';
import 'package_validator.dart';

/// Restores a verified portable backup into an isolated empty staging folder,
/// upgrades legacy schema 13 reports, and reconciles a reopened connection.
abstract final class PortableStager {
  static Future<BackupManifest> stage(
    File file,
    Directory emptyDestination,
  ) async {
    final destType = await FileSystemEntity.type(
      emptyDestination.path,
      followLinks: false,
    );
    if (destType == FileSystemEntityType.link ||
        destType == FileSystemEntityType.file) {
      throw const BackupFormatException(BackupFormatException.invalidPath);
    }
    final existedBefore = destType == FileSystemEntityType.directory;
    if (existedBefore &&
        emptyDestination.listSync(followLinks: false).isNotEmpty) {
      throw const BackupFormatException(BackupFormatException.invalidPath);
    }

    await emptyDestination.create(recursive: true);
    final sqliteFile = File(
      '${emptyDestination.path}/${BackupSchema.stagedDatabaseName}',
    );
    final attachmentsDir = Directory(
      '${emptyDestination.path}/${BackupSchema.stagedAttachmentsDirName}',
    );

    AppDatabase? stagedDb;
    AppDatabase? verifyDb;
    try {
      await attachmentsDir.create(recursive: true);
      final extracted = await PackageArchiveReader.readAndValidate(
        file,
        attachmentOutputDir: attachmentsDir,
      );
      final manifest = extracted.manifest;
      final data = extracted.data;

      stagedDb = AppDatabase.background(sqliteFile);
      final openedVersion =
          (await stagedDb.customSelect('PRAGMA user_version').getSingle())
                  .data
                  .values
                  .single
              as int;
      if (openedVersion != BackupSchema.currentSchemaVersion) {
        throw const BackupFormatException(
          BackupFormatException.unsupportedVersion,
        );
      }

      await stagedDb.transaction(() async {
        final inScope = BackupSchema.inScopeTables(
          schemaVersion: manifest.schemaVersion,
          conversations: manifest.conversations,
          memories: manifest.memories,
          captures: manifest.captures,
        );
        for (final table in inScope) {
          final rows = data.tables[table] ?? const <Map<String, Object?>>[];
          if (rows.isEmpty) continue;
          final cols = BackupSchema.columnsFor(table, manifest.schemaVersion);
          final placeholders = List<String>.filled(cols.length, '?').join(', ');
          final sql =
              'INSERT INTO $table (${cols.join(', ')}) VALUES ($placeholders)';
          for (final row in rows) {
            await stagedDb!.customStatement(sql, <Object?>[
              for (final col in cols) row[col],
            ]);
          }
        }
        if (manifest.schemaVersion < 18 && manifest.memories) {
          await installMemoryReviewSchema(stagedDb!);
        }
        if (manifest.schemaVersion == 13) {
          await rebuildReportPeriods(stagedDb!);
        }
      });

      await ActivityEventProjector(stagedDb).syncAll();
      final localSearch = LocalTextSearch(stagedDb);
      if (await localSearch.probe()) await localSearch.sync(batches: 5000);
      await stagedDb.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
      await stagedDb.close();
      stagedDb = null;

      verifyDb = AppDatabase.background(sqliteFile);
      await _reconcileReopened(
        db: verifyDb,
        manifest: manifest,
        data: data,
        attachmentsDir: attachmentsDir,
        destinationDir: emptyDestination,
      );
      await verifyDb.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
      await verifyDb.close();
      verifyDb = null;

      return manifest;
    } catch (_) {
      try {
        await stagedDb?.close();
      } on Object {
        // Ignore close error while rolling back failed stage.
      }
      try {
        await verifyDb?.close();
      } on Object {
        // Ignore close error while rolling back failed stage.
      }
      await _cleanFailedStage(emptyDestination, keepDir: existedBefore);
      rethrow;
    }
  }

  static Future<void> _reconcileReopened({
    required AppDatabase db,
    required BackupManifest manifest,
    required ValidatedBackupData data,
    required Directory attachmentsDir,
    required Directory destinationDir,
  }) async {
    final integrity = await db.customSelect('PRAGMA integrity_check').get();
    if (integrity.length != 1 || integrity.single.data.values.single != 'ok') {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    final userVersion =
        (await db.customSelect('PRAGMA user_version').getSingle())
                .data
                .values
                .single
            as int;
    if (userVersion != BackupSchema.currentSchemaVersion) {
      throw const BackupFormatException(
        BackupFormatException.unsupportedVersion,
      );
    }

    Future<int> tableCount(String table) async {
      final row = await db
          .customSelect('SELECT COUNT(*) AS total FROM $table')
          .getSingle();
      return row.read<int>('total');
    }

    for (final entry in manifest.counts.entries) {
      if (await tableCount(entry.key) != entry.value) {
        throw const BackupFormatException(BackupFormatException.checksum);
      }
    }

    for (final excluded in BackupSchema.excludedTables) {
      if (await tableCount(excluded) != 0) {
        throw const BackupFormatException(BackupFormatException.invalidFormat);
      }
    }

    final forbiddenPrefs = await db
        .customSelect(
          'SELECT COUNT(*) AS total FROM app_preference_rows WHERE singleton_id != 1',
        )
        .getSingle();
    if (forbiddenPrefs.read<int>('total') != 0) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }

    final config = await db.readConfiguration();
    if (config.credentialRef != null || config.version != 0) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }

    final unsafeRuns = await db
        .customSelect(
          "SELECT COUNT(*) AS total FROM agent_run_rows "
          "WHERE status NOT IN ('succeeded','failed','cancelled','interrupted') "
          "OR json_extract(payload, '\$.proposal') IS NOT NULL",
        )
        .getSingle();
    if (unsafeRuns.read<int>('total') != 0) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }

    if (manifest.schemaVersion == 13) {
      if (await tableCount('report_revisions') != 0) {
        throw const BackupFormatException(BackupFormatException.checksum);
      }
      final unhashed = await db
          .customSelect(
            "SELECT COUNT(*) AS total FROM local_reports WHERE metrics_hash = ''",
          )
          .getSingle();
      if (unhashed.read<int>('total') != 0) {
        throw const BackupFormatException(BackupFormatException.checksum);
      }
      final expectedPeriods = <String>{
        for (final row in data.tables['local_reports']!)
          if (row['kind'] != ReportPeriodKind.custom.name)
            reportPeriodKey(
              ReportPeriodKind.values.byName(row['kind']! as String),
              row['start_at']! as int,
              row['timezone']! as String,
            ),
      };
      if (await tableCount('report_periods') != expectedPeriods.length) {
        throw const BackupFormatException(BackupFormatException.checksum);
      }
    }

    final profile = await db.loadOrCreateProfile();
    if (profile.id != manifest.userId) {
      throw const BackupFormatException(BackupFormatException.checksum);
    }
    await WorkspaceSnapshotReader(db).load();

    if (Directory('${destinationDir.path}/local_error_logs').existsSync()) {
      throw const BackupFormatException(BackupFormatException.invalidPath);
    }

    final actualAttachmentFiles = <String>{};
    await for (final entity in attachmentsDir.list(followLinks: false)) {
      final type = await FileSystemEntity.type(entity.path, followLinks: false);
      if (type != FileSystemEntityType.file) {
        throw const BackupFormatException(BackupFormatException.invalidPath);
      }
      final name = entity.uri.pathSegments.last;
      actualAttachmentFiles.add('attachments/$name');
    }
    if (actualAttachmentFiles.length != data.expectedAttachments.length) {
      throw const BackupFormatException(
        BackupFormatException.missingAttachment,
      );
    }
    for (final entry in data.expectedAttachments.entries) {
      if (!actualAttachmentFiles.contains(entry.key)) {
        throw const BackupFormatException(
          BackupFormatException.missingAttachment,
        );
      }
      final diskFile = File(
        '${attachmentsDir.path}/${entry.key.substring('attachments/'.length)}',
      );
      final bytes = await diskFile.readAsBytes();
      if (bytes.length != entry.value.size ||
          BackupSchema.sha256Bytes(bytes) != entry.value.sha256) {
        throw const BackupFormatException(BackupFormatException.checksum);
      }
    }
  }

  static Future<void> _cleanFailedStage(
    Directory directory, {
    required bool keepDir,
  }) async {
    if (!await directory.exists()) return;
    if (!keepDir) {
      try {
        await directory.delete(recursive: true);
      } on FileSystemException {
        // Best-effort cleanup of newly created staging directory.
      }
      return;
    }
    await for (final child in directory.list(followLinks: false)) {
      try {
        await child.delete(recursive: true);
      } on FileSystemException {
        // Best-effort cleanup of partial staged artifacts.
      }
    }
  }
}
