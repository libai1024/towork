import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:towork/app/workspace_backup_contract.dart';
import 'package:towork/data/backup/workspace_generations.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

import 'package:towork/app/notification_coordinator.dart';
import 'package:towork/data/jobs/local_job_store.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/domain/notifications/notification_service.dart';

import '../support/free/fake_notifications.dart';
import '../support/free/backup_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BackupFixture f;
  setUp(() async {
    final old = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    addTearDown(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = old);
    SharedPreferences.setMockInitialValues({});
    f = BackupFixture(await Directory.systemTemp.createTemp('backup-runtime-'));
    await f.open('source');
    await f.add('original');
  });
  tearDown(() async {
    await f.close();
    await f.base.delete(recursive: true);
  });

  Future<void> prepare({bool empty = false}) async {
    await f.runtime.exportBackup();
    await f.close();
    await f.open('target');
    if (!empty) await f.add('current');
  }

  Matcher fails(WorkspaceBackupErrorCode code) => throwsA(
    isA<WorkspaceBackupException>().having((e) => e.code, 'code', code),
  );

  test('取消保存不更新时间，14 天提醒可关闭，设置在重开后保留', () async {
    f.acceptExport = false;
    expect(await f.runtime.exportBackup(), isNull);
    expect((await f.runtime.loadStatus()).lastBackupAt, isNull);
    expect(Directory('${f.base.path}/exports').listSync(), isEmpty);
    f.acceptExport = true;
    final receipt = await f.runtime.exportBackup();
    expect(receipt!.counts.todos, 1);
    expect((await f.runtime.loadStatus()).reminderDue, isFalse);
    f.clock = f.clock.add(const Duration(days: 14));
    expect((await f.runtime.loadStatus()).reminderDue, isTrue);
    expect(await f.runtime.reminderDue(), isTrue);
    expect((await f.runtime.setReminderEnabled(false)).reminderDue, isFalse);
    await f.close();
    await f.open('source');
    expect((await f.runtime.loadStatus()).reminderEnabled, isFalse);
    expect(await f.runtime.reminderDue(), isFalse);
  });

  test('只有偏好也需要替换确认，回退能恢复设置', () async {
    await prepare(empty: true);
    final prefs = SqliteAppPreferencesStore(f.connection.db);
    final initial = await prefs.loadOrCreate();
    final empty = (await f.runtime.selectAndValidateBackup())!;
    expect(empty.targetIsEmpty, isTrue);
    await prefs.update({'theme': 'dark'}, expectedVersion: initial.version);
    await expectLater(
      f.runtime.confirmRestore(empty, allowReplace: false),
      fails(WorkspaceBackupErrorCode.changed),
    );
    final p = (await f.runtime.selectAndValidateBackup())!;
    expect(p.targetCounts.total, 0);
    expect(p.targetIsEmpty, isFalse);
    await expectLater(
      f.runtime.confirmRestore(p, allowReplace: false),
      fails(WorkspaceBackupErrorCode.changed),
    );
    final done = await f.runtime.confirmRestore(p, allowReplace: true);
    await f.open('target');
    final rollback = await f.runtime.previewRecoveryPoint(
      done.createdRecoveryPoint!,
    );
    await f.runtime.confirmRestore(rollback, allowReplace: true);
    await f.open('target');
    final saved = await SqliteAppPreferencesStore(f.connection.db)
        .loadOrCreate();
    expect(saved.toJson()['theme'], 'dark');
  });

  test('空库恢复修订和身份，同一包重试不再重启、不覆盖导入后的修改', () async {
    final report = await f.report();
    await prepare(empty: true);
    final p = (await f.runtime.selectAndValidateBackup())!;
    expect(p.targetIsEmpty, isTrue);
    expect(p.sourceIdentity.userId, isNot(p.targetIdentity.userId));
    expect(p.counts.reports, 1);
    final receipt = await f.runtime.confirmRestore(p, allowReplace: false);
    expect(receipt.createdRecoveryPoint, isNull);
    await f.open('target');
    expect(
      (await f.connection.db.loadOrCreateProfile()).id,
      p.sourceIdentity.userId,
    );
    final store = SqliteReportStore(f.connection.db);
    expect((await store.read(report.id))!.metricsHash, report.metricsHash);
    expect((await store.revisions(report.id)).single.revision, 1);
    await f.add('after');
    final retry = (await f.runtime.selectAndValidateBackup())!;
    expect(
      (await f.runtime.confirmRestore(retry, allowReplace: true)).deduplicated,
      isTrue,
    );
    expect(f.restarts, 1);
    expect(await f.ids(), unorderedEquals(['original', 'after']));
  });

  test('预览、取消和未授权替换均零写入，同条数改名也要求重新预览', () async {
    await prepare();
    var p = (await f.runtime.selectAndValidateBackup())!;
    expect(p.targetIsEmpty, isFalse);
    await expectLater(
      f.runtime.confirmRestore(p, allowReplace: false),
      fails(WorkspaceBackupErrorCode.changed),
    );
    await f.runtime.discardPreview(p);
    expect(f.base.listSync().where((e) => e.path.contains('/pick_')), isEmpty);
    expect(await f.ids(), ['current']);
    p = (await f.runtime.selectAndValidateBackup())!;
    f.canRestart = false;
    await expectLater(
      f.runtime.confirmRestore(p, allowReplace: true),
      fails(WorkspaceBackupErrorCode.busy),
    );
    f.canRestart = true;
    await SqliteWorkspaceCommandStore(f.connection.db).execute(
      WorkspaceCommand(
        operationId: 'edit',
        actions: [
          WorkspaceMutation(
            actionId: 'edit',
            kind: WorkspaceEntityKind.todo,
            entityId: 'current',
            expectedVersion: 1,
            mutation: WorkspaceMutationKind.update,
            patch: const {'title': 'changed'},
          ),
        ],
      ),
    );
    await expectLater(
      f.runtime.confirmRestore(p, allowReplace: true),
      fails(WorkspaceBackupErrorCode.changed),
    );
    expect(f.restarts, 0);
    expect(await f.ids(), ['current']);
  });

  test('另一引擎未关闭则停止，重启仍读原库', () async {
    await prepare();
    final peer = WorkspaceLease.open(f.connection.lease.active.root);
    final p = (await f.runtime.selectAndValidateBackup())!;
    try {
      await expectLater(
        f.runtime.confirmRestore(p, allowReplace: true),
        fails(WorkspaceBackupErrorCode.busy),
      );
    } finally {
      peer.close();
    }
    await f.open('target');
    expect(await f.ids(), ['current']);
    expect((await f.runtime.loadStatus()).latestRecoveryPoint, isNull);
  });

  test('恢复后按目标设备权限重建提醒，取消旧登记且无凭据关联', () async {
    final preferences = SqliteAppPreferencesStore(f.connection.db);
    final prev = await preferences.loadOrCreate();
    await preferences.update({
      'notify_morning': false,
      'notify_report': false,
    }, expectedVersion: prev.version);
    final future = f.clock.add(const Duration(hours: 2));
    await SqliteWorkspaceCommandStore(f.connection.db).execute(
      WorkspaceCommand(
        operationId: 'reminder',
        actions: [
          WorkspaceMutation(
            actionId: 'set_due',
            kind: WorkspaceEntityKind.todo,
            entityId: 'original',
            expectedVersion: 1,
            mutation: WorkspaceMutationKind.update,
            patch: {
              'due_at': future.toIso8601String(),
              'remind_rules': [
                {'id': 'one', 'offset_minutes': 10},
              ],
            },
          ),
        ],
      ),
    );
    await prepare();
    await f.connection.db.customStatement(
      "INSERT INTO notification_attempts(id,job_id,lease_epoch,payload) VALUES(80,'obsolete',1,'old')",
    );
    final p = (await f.runtime.selectAndValidateBackup())!;
    await f.runtime.confirmRestore(p, allowReplace: true);
    await f.open('target');
    final db = f.connection.db;
    expect((await db.readConfiguration()).credentialRef, isNull);
    expect(await db.select(db.providerAccounts).get(), isEmpty);
    final native = FakeNotifications()
      ..access = const NotificationAccess(enabled: false, exact: false);
    final worker = NotificationCoordinator(
      LocalJobStore(db, clock: () => f.clock),
      native,
      onOpen: (_) {},
      clock: () => f.clock,
      automatic: false,
    );
    try {
      await worker.refresh();
      expect(native.cancelled, contains(80));
      expect(native.notices, isEmpty);
      native.access = const NotificationAccess(enabled: true, exact: false);
      await worker.refresh();
      await worker.refresh();
      expect(native.notices.keys.single, greaterThan(80));
      expect(
        native.notices.values.single.at,
        future.subtract(const Duration(minutes: 10)),
      );
      expect(native.schedules, 1);
      expect(native.permissionRequests, 0);
    } finally {
      worker.dispose();
    }
  });

  test('整体替换、重开、恢复点回退，双向不携带诊断文件和登记号', () async {
    Future<void> seedLog() async {
      final logs = await Directory(
        '${f.connection.lease.active.root.path}/local_error_logs',
      ).create();
      await File('${logs.path}/events.log').writeAsString('LOCAL_LOG_SENTINEL');
      await f.connection.db.customStatement(
        "INSERT INTO notification_attempts(id,job_id,lease_epoch,payload) VALUES(119,'retired-local',1,'LOCAL_NOTICE_SENTINEL')",
      );
    }

    Future<void> verify(File file) async {
      final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
      for (final entry in archive) {
        expect(entry.name, isNot(contains('local_error_logs')));
        final body = utf8.decode(entry.content, allowMalformed: true);
        expect(body, isNot(contains('LOCAL_LOG_SENTINEL')));
        expect(body, isNot(contains('LOCAL_NOTICE_SENTINEL')));
        expect(entry.name, isNot(contains('notification_attempts')));
      }
    }

    await seedLog();
    await prepare();
    await verify(f.bundle);
    await seedLog();
    final preview = (await f.runtime.selectAndValidateBackup())!;
    final receipt = await f.runtime.confirmRestore(preview, allowReplace: true);
    await f.open('target');
    final status = await f.runtime.loadStatus();
    expect(status.latestRecoveryPoint!.id, receipt.createdRecoveryPoint!.id);
    expect(await f.ids(), ['original']);
    await verify(f.connection.lease.active.recoveryFile!);
    final db = f.connection.db;
    expect(
      (await db.select(db.notificationAttempts).getSingle()).jobId,
      'retired/119',
    );
    final point = await f.runtime.previewRecoveryPoint(
      status.latestRecoveryPoint!,
    );
    await f.runtime.confirmRestore(point, allowReplace: true);
    await f.open('target');
    expect(await f.ids(), ['current']);
    expect(
      (await f.connection.db.loadOrCreateProfile()).id,
      preview.targetIdentity.userId,
    );
    await f.connection.lease.active.recoveryFile!.writeAsString('broken');
    expect((await f.runtime.loadStatus()).pointUnavailable, isTrue);
    expect(await f.runtime.exportBackup(), isNotNull);
  });
}
