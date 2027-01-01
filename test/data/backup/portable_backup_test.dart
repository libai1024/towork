import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart'
    show Archive, ArchiveFile, ZipDecoder, ZipEncoder;
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/backup/portable_backup.dart';
import 'package:towork/data/backup/restore_target.dart';
import 'package:towork/data/diagnostics/local_error_log_store.dart';
import 'package:towork/data/jobs/local_job_store.dart';
import 'package:towork/data/local/agent_run_store.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/attachment_store.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/data/local/memory_persistence.dart';
import 'package:towork/data/local/model_account_store.dart';
import 'package:towork/data/local/model_display_store.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/platform/local_image_adapter.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/attachments/local_image.dart';
import 'package:towork/domain/diagnostics/local_error_log.dart';
import 'package:towork/domain/recurrence/recurrence_plans.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/domain/repositories/memory_persistence.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

import '../../support/free/fake_model_gateway.dart';
import '../../support/free/image_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final previousMultipleDbWarning =
      driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(
    () => driftRuntimeOptions.dontWarnAboutMultipleDatabases =
        previousMultipleDbWarning,
  );

  late Directory rootDir;
  late Directory sourceWorkspaceDir;
  late Directory sourceAttachmentsDir;
  late Directory exportDir;
  late AppDatabase sourceDb;
  late AttachmentStore sourceAttachments;
  late Uint8List pngBytes;
  final fixedNow = DateTime.utc(2026, 12, 29, 3, 30);

  setUp(() async {
    rootDir = await Directory.systemTemp.createTemp('portable_backup_test_');
    sourceWorkspaceDir = Directory('${rootDir.path}/source')
      ..createSync(recursive: true);
    sourceAttachmentsDir = Directory('${sourceWorkspaceDir.path}/attachments');
    exportDir = Directory('${rootDir.path}/exports')
      ..createSync(recursive: true);
    sourceDb = AppDatabase.background(
      File('${sourceWorkspaceDir.path}/towork-free.sqlite'),
    );
    sourceAttachments = AttachmentStore(
      sourceDb,
      sourceAttachmentsDir,
      FlutterImagePreparer(),
    );
    pngBytes = await syntheticImage();
  });

  tearDown(() async {
    await sourceDb.close();
    await rootDir.delete(recursive: true);
  });

  ReportDocument buildReport({
    required String id,
    required ReportPeriodKind kind,
    required int startAt,
    required int endAt,
    int created = 4,
    int completed = 3,
    int revision = 1,
    bool isDraft = false,
    String? summary,
  }) {
    final metrics = ReportMetrics(
      metricsVersion: 2,
      previousMetricsVersion: 2,
      created: created,
      completed: completed,
      cancelledInWindow: 0,
      openAtEnd: 1,
      overdueAtEnd: 0,
      completion: ReportRate(
        numerator: completed,
        denominator: created,
        label: '到期完成率',
      ),
      byCategory: const <ReportCategoryMetric>[
        ReportCategoryMetric(
          id: 'cat_work',
          name: '工作',
          colorValue: 0xff2266aa,
          created: 4,
          completed: 3,
        ),
      ],
      dataRowsTotal: 2,
      dataRowsCreated: 2,
      nickname: '合成测试用户',
    );
    final temp = ReportDocument(
      id: id,
      kind: kind,
      startAt: startAt,
      endAt: endAt,
      timezone: 'Asia/Shanghai',
      metrics: metrics,
      status: summary == null
          ? ReportDocumentStatus.snapshotReady
          : ReportDocumentStatus.summaryReady,
      summary: summary,
      templateId: 'weekly-simple',
      snapshotId: '',
      isDraft: isDraft,
      revision: revision,
      createdAt: fixedNow.microsecondsSinceEpoch,
      updatedAt: fixedNow.microsecondsSinceEpoch,
    );
    final hash = reportSnapshotId(temp.snapshotJson());
    return ReportDocument(
      id: id,
      kind: kind,
      startAt: startAt,
      endAt: endAt,
      timezone: 'Asia/Shanghai',
      metrics: metrics,
      status: temp.status,
      summary: summary,
      templateId: 'weekly-simple',
      snapshotId: hash,
      isDraft: isDraft,
      revision: revision,
      summaryHash: summary == null ? null : hash,
      summaryRevision: summary == null ? null : revision,
      createdAt: fixedNow.microsecondsSinceEpoch,
      updatedAt: fixedNow.microsecondsSinceEpoch,
    );
  }

  Future<
    ({
      String userId,
      String credentialRef,
      ImageAttachment tableDraftImage,
      ImageAttachment tableImportImage,
      ImageAttachment chatImage,
      String activeSessionId,
      String pendingRunId,
      String generatingRunId,
      String undoableReceiptId,
    })
  >
  populateRichWorkspace() async {
    final initialProfile = await sourceDb.loadOrCreateProfile();
    final profile = await sourceDb.renameProfile(
      '合成测试用户',
      expectedVersion: initialProfile.version,
    );

    final prefsStore = SqliteAppPreferencesStore(sourceDb);
    final prefs0 = await prefsStore.loadOrCreate();
    await prefsStore.update(<String, Object?>{
      'theme': 'dark',
      'language': 'zh',
      'custom_instructions': '回答保持精炼',
      'speech_vocabulary': <String>['ToWork', 'Riverpod'],
    }, expectedVersion: prefs0.version);

    // Populate model credentials, custom endpoint slot 2, display slot 3 and
    // reservation slot 4 so we can prove none of them enter the backup.
    final vault = FakeKeyVault();
    final gateway = FakeKimiGateway();
    final settings = ModelSettingsService(sourceDb, vault, gateway);
    final savedModel = await settings.save(
      profile: ModelProfile(
        model: 'private-secret-model',
        product: ProviderKind.custom,
        baseUrl: 'https://private-gateway.example.com/v1',
      ),
      expectedVersion: 0,
      newKey: 'sk-synthetic-secret-key-9999',
    );
    await ModelDisplayStore(sourceDb).put(
      'acct_custom',
      ModelDisplay(
        name: '私密内网网关',
        icons: <String, String>{'private-secret-model': 'openai'},
      ),
    );
    await sourceDb.stageCredential(
      'towork.kimi.staged_secret_ref',
      protection: const Duration(minutes: 2),
    );

    // Populate scheduled jobs, notification attempts and rotating local error logs.
    final jobStore = LocalJobStore(sourceDb, clock: () => fixedNow);
    await jobStore.enqueue(
      key: 'due:todo_main',
      type: 'notification',
      dueAt: fixedNow,
      payload: const <String, Object?>{'todo_id': 'todo_main'},
    );
    final claimed = await jobStore.claim(
      owner: 'worker_fixture',
      type: 'notification',
    );
    await jobStore.allocateNotification(claimed!);

    final logStore = LocalErrorLogStore(
      directory: Directory(
        '${sourceWorkspaceDir.path}/${LocalErrorLogStore.directoryName}',
      ),
    );
    await logStore.append(
      ErrorLogRecord(
        recordedAt: fixedNow,
        entrypoint: ErrorLogEntrypoint.main,
        source: ErrorLogSource.startup,
        appVersion: '1.3.2+28',
        errorType: 'DiagnosticCanaryError',
        stackFrames: const <String>['#0 main (app:lib/main.dart:10:3)'],
      ),
    );
    File(
      '${sourceWorkspaceDir.path}/${LocalErrorLogStore.directoryName}/error_log_main.1.ndjson',
    ).writeAsStringSync('{"rotated_log_marker":true}\n');

    // Categories (2 levels), recurring series, todos, table types, tables & rows.
    final commands = SqliteWorkspaceCommandStore(
      sourceDb,
      clock: () => fixedNow,
    );
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_seed_structure',
        actions: <WorkspaceMutation>[
          WorkspaceMutation(
            actionId: 'cat_root',
            kind: WorkspaceEntityKind.category,
            entityId: 'cat_work',
            mutation: WorkspaceMutationKind.create,
            patch: const <String, Object?>{
              'name': '工作',
              'color_value': 0xff2266aa,
              'icon_key': 'briefcase',
              'sort_order': 0,
            },
          ),
          WorkspaceMutation(
            actionId: 'cat_child',
            kind: WorkspaceEntityKind.category,
            entityId: 'cat_release',
            mutation: WorkspaceMutationKind.create,
            patch: const <String, Object?>{
              'name': '发版',
              'parent_id': 'cat_work',
              'color_value': 0xff3388cc,
              'icon_key': 'rocket',
              'sort_order': 1,
            },
          ),
          WorkspaceMutation(
            actionId: 'tt_fin',
            kind: WorkspaceEntityKind.tableType,
            entityId: 'type_finance',
            mutation: WorkspaceMutationKind.create,
            patch: const <String, Object?>{'name': '财务台账'},
          ),
          WorkspaceMutation(
            actionId: 'tbl_ledger',
            kind: WorkspaceEntityKind.dataTable,
            entityId: 'ledger',
            mutation: WorkspaceMutationKind.create,
            patch: const <String, Object?>{
              'name': '费用记录',
              'type_id': 'type_finance',
              'fields': <Map<String, Object?>>[
                <String, Object?>{
                  'id': 'f_item',
                  'name': '事项',
                  'type': 'text',
                  'required': true,
                },
                <String, Object?>{
                  'id': 'f_amount',
                  'name': '金额',
                  'type': 'money',
                  'scale': 2,
                },
                <String, Object?>{
                  'id': 'f_paid',
                  'name': '已报销',
                  'type': 'boolean',
                },
              ],
            },
          ),
          WorkspaceMutation(
            actionId: 'todo_main',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_main',
            mutation: WorkspaceMutationKind.create,
            patch: const <String, Object?>{
              'title': '核对可移植备份清单',
              'note': '确保附件与版本对账一致',
              'category_id': 'cat_release',
              'priority': 'high',
              'due_at': '2026-12-30T10:00:00.000Z',
              'tags': <String>['P2', 'backup'],
            },
          ),
          WorkspaceMutation(
            actionId: 'todo_tombstone',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_deleted_item',
            mutation: WorkspaceMutationKind.create,
            patch: const <String, Object?>{'title': '稍后删除的旧事项'},
          ),
          WorkspaceMutation(
            actionId: 'todo_standup_seed',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_standup_anchor',
            mutation: WorkspaceMutationKind.create,
            patch: const <String, Object?>{
              'title': '晨会同步',
              'category_id': 'cat_work',
              'due_at': '2026-12-29T01:30:00.000Z',
            },
          ),
        ],
      ),
    );
    await commands.execute(
      WorkspaceCommand(
        operationId: 'op_delete_tombstone',
        actions: <WorkspaceMutation>[
          WorkspaceMutation(
            actionId: 'del_old',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_deleted_item',
            expectedVersion: 1,
            mutation: WorkspaceMutationKind.delete,
          ),
        ],
      ),
    );

    final startSeriesCmd = RecurrencePlans(await commands.load(), now: fixedNow)
        .start(
          'todo_standup_anchor',
          operationId: 'op_start_series',
          rule: 'FREQ=DAILY;COUNT=3',
          timezone: 'Asia/Shanghai',
          through: DateTime.utc(2026, 12, 31, 23, 59),
        );
    await commands.execute(startSeriesCmd);

    // Attachments: 1 unsent table draft, 1 table import in chat, 1 chat direct image,
    // plus 1 failed attachment row that must never be exported.
    final tableDraftImage = await sourceAttachments.import(
      SelectedImage('待导入票据.png', pngBytes),
      'ledger',
    );
    final tableImportImage = await sourceAttachments.import(
      SelectedImage('已入表发票.png', pngBytes),
      'ledger',
    );
    final chatImage = await sourceAttachments.importForChat(
      SelectedImage('私密聊天截图.png', pngBytes),
    );
    await sourceDb.customStatement(
      "INSERT INTO local_attachments VALUES "
      "('image_failed_skip','input_failed_skip','ledger','损坏草稿.png','image/png',"
      "'${'a' * 64}',10,'${'b' * 64}',10,10,10,'failed',1700000000)",
    );

    // Conversations & Agent runs:
    final chat = ChatPersistence(sourceDb, clock: () => fixedNow);
    final chatProfile = ModelProfile(model: 'kimi-k2', revision: 1);

    // Turn 1: table image import conversation that committed data rows.
    final importTurn = await chat.prepare(
      inputId: tableImportImage.inputId,
      content: '识别发票并入账',
      profile: chatProfile,
      agentEnabled: true,
      attachmentId: tableImportImage.id,
    );
    final rowReceipt = await commands.execute(
      WorkspaceCommand(
        operationId: 'op_import_rows',
        source: 'agent',
        actions: <WorkspaceMutation>[
          WorkspaceMutation(
            actionId: 'add_row_1',
            kind: WorkspaceEntityKind.dataRow,
            entityId: 'row_flight',
            mutation: WorkspaceMutationKind.create,
            patch: <String, Object?>{
              'table_id': 'ledger',
              'source': 'ai',
              'source_message_id': importTurn.inputId,
              'values': const <String, Object?>{
                'f_item': '差旅机票',
                'f_amount': '1280.50',
                'f_paid': true,
              },
            },
          ),
        ],
      ),
    );
    final runStore = SqliteAgentRunStore(sourceDb);
    final runningImport = await runStore.save(
      importTurn.run.next(AgentRunStatus.generating),
      expectedRevision: importTurn.run.revision,
    );
    await runStore.save(
      runningImport.next(
        AgentRunStatus.succeeded,
        round: 1,
        receipts: <String>[rowReceipt.operationId],
        history: <JsonObject>[
          ...runningImport.history,
          const <String, Object?>{'role': 'assistant', 'content': '已为您入账差旅机票。'},
        ],
      ),
      expectedRevision: runningImport.revision,
    );

    // Turn 2 in same session: direct chat image with a pending awaitingConfirmation
    // proposal that MUST be interrupted and stripped of its executable proposal!
    final pendingTurn = await chat.prepare(
      inputId: chatImage.inputId,
      sessionId: importTurn.sessionId,
      content: '看看这张聊天截图并删除待办',
      profile: chatProfile,
      agentEnabled: true,
      attachmentId: chatImage.id,
    );
    final genPending = await runStore.save(
      pendingTurn.run.next(
        AgentRunStatus.generating,
        round: 1,
        history: <JsonObject>[
          ...pendingTurn.run.history,
          const <String, Object?>{
            'role': 'assistant',
            'content': '',
            'tool_calls': <Map<String, Object?>>[
              <String, Object?>{
                'id': 'call_danger_delete',
                'type': 'function',
                'function': <String, Object?>{
                  'name': 'todo_delete',
                  'arguments': '{"id":"todo_main","expected_version":1}',
                },
              },
            ],
          },
        ],
      ),
      expectedRevision: pendingTurn.run.revision,
    );
    final readyPending = await runStore.save(
      genPending.next(
        AgentRunStatus.ready,
        proposal: const <String, Object?>{
          'id': 'ap_replay_hazard',
          'run_id': 'placeholder',
          'round': 1,
          'digest': 'deadbeef',
          'calls': <Map<String, Object?>>[
            <String, Object?>{
              'tool_call_id': 'call_danger_delete',
              'tool': 'todo_delete',
            },
          ],
        },
      ),
      expectedRevision: genPending.revision,
    );
    await runStore.save(
      readyPending.next(AgentRunStatus.awaitingConfirmation),
      expectedRevision: readyPending.revision,
    );

    // Second active session currently mid-generation (`generating` -> `interrupted`).
    final generatingTurn = await chat.prepare(
      inputId: 'input_live_generating',
      content: '帮我规划下周重点',
      profile: chatProfile,
      agentEnabled: true,
    );
    await runStore.save(
      generatingTurn.run.next(AgentRunStatus.generating),
      expectedRevision: generatingTurn.run.revision,
    );

    // Third conversation soft-deleted by user: must NOT leak into backup.
    final deletedTurn = await chat.prepare(
      inputId: 'input_deleted_secret',
      content: '已删除会话里的私密正文_绝不外泄',
      profile: chatProfile,
      agentEnabled: false,
    );
    final delGen = await runStore.save(
      deletedTurn.run.next(AgentRunStatus.generating),
      expectedRevision: deletedTurn.run.revision,
    );
    await runStore.save(
      delGen.next(AgentRunStatus.cancelled),
      expectedRevision: delGen.revision,
    );
    final loadedBeforeDelete = await chat.load();
    final delConv = loadedBeforeDelete.conversations.singleWhere(
      (c) => c.id == deletedTurn.sessionId,
    );
    await chat.delete(delConv.id, expectedRevision: delConv.revision);

    // Manual edit operation on `todo_main` so we can test `undo` after staging!
    final undoableReceipt = await commands.execute(
      WorkspaceCommand(
        operationId: 'op_edit_todo_note',
        actions: <WorkspaceMutation>[
          WorkspaceMutation(
            actionId: 'edit_note',
            kind: WorkspaceEntityKind.todo,
            entityId: 'todo_main',
            expectedVersion: 1,
            mutation: WorkspaceMutationKind.update,
            patch: const <String, Object?>{'note': '更新后的备注'},
          ),
        ],
      ),
    );

    // Reports: finalized weekly report upgraded to revision 2 (creating a
    // `report_revisions` archive row and `report_periods` row) + custom report.
    final reportStore = SqliteReportStore(sourceDb);
    final weekStart = DateTime.utc(2026, 12, 20, 16).microsecondsSinceEpoch;
    final weekEnd = DateTime.utc(2026, 12, 27, 16).microsecondsSinceEpoch;
    final v1Report = await reportStore.publish(
      buildReport(
        id: 'report_week_52',
        kind: ReportPeriodKind.weekly,
        startAt: weekStart,
        endAt: weekEnd,
        created: 3,
        completed: 2,
        revision: 1,
        summary: '第一版周报小结',
      ),
    );
    await reportStore.publish(
      buildReport(
        id: 'report_week_52',
        kind: ReportPeriodKind.weekly,
        startAt: weekStart,
        endAt: weekEnd,
        created: 4,
        completed: 3,
        revision: 2,
        summary: '修订后的第二版周报小结',
      ),
      expected: v1Report,
      operationId: 'op_report_rev2',
    );
    await reportStore.create(
      buildReport(
        id: 'report_custom_q4',
        kind: ReportPeriodKind.custom,
        startAt: DateTime.utc(2026, 10, 1).microsecondsSinceEpoch,
        endAt: DateTime.utc(2026, 12, 28).microsecondsSinceEpoch,
        summary: '季度自定义盘点',
      ),
    );

    // Memories: 1 manual, 1 AI linked to turn + row, 1 deleted secret memory.
    final memoryStore = SqliteMemoryPersistence(
      sourceDb,
      clock: () => fixedNow,
    );
    await memoryStore.remember(content: '每周五下午整理发版台账', kindId: 'preference');
    await memoryStore.remember(
      content: '差旅机票默认走财务台账',
      kindId: 'fact',
      source: MemoryPersistSource.ai,
      sourceMessageId: importTurn.inputId,
      sourceSessionId: importTurn.sessionId,
      sourceRecordId: 'row_flight',
      confidence: 0.9,
    );
    final deletedMem = await memoryStore.remember(
      content: '已删除的敏感记忆_绝不外泄',
      kindId: 'fact',
    );
    await memoryStore.delete(deletedMem.memoryId);

    return (
      userId: profile.id,
      credentialRef: savedModel.configuration.credentialRef!,
      tableDraftImage: tableDraftImage,
      tableImportImage: tableImportImage,
      chatImage: chatImage,
      activeSessionId: importTurn.sessionId,
      pendingRunId: pendingTurn.run.id,
      generatingRunId: generatingTurn.run.id,
      undoableReceiptId: undoableReceipt.operationId,
    );
  }

  String allArchiveTextStrings(File zipFile) {
    final archive = ZipDecoder().decodeBytes(zipFile.readAsBytesSync());
    final buffer = StringBuffer();
    for (final entry in archive.files) {
      buffer.writeln(entry.name);
      if (entry.name.endsWith('.json')) {
        buffer.writeln(utf8.decode(entry.content));
      }
    }
    return buffer.toString();
  }

  test('full round-trip stages verified workspace, interrupts live runs/proposals and excludes secrets/logs', () async {
    final seeded = await populateRichWorkspace();
    final backup = PortableBackup(
      sourceDb,
      sourceAttachmentsDir,
      appVersion: '1.3.2+28',
      clock: () => fixedNow,
    );

    final zipFile = await backup.write(
      exportDir,
      conversations: true,
      memories: true,
    );
    expect(zipFile.existsSync(), isTrue);
    expect(zipFile.path, endsWith('.zip'));
    expect(
      exportDir.listSync().where((f) => f.path.endsWith('.part')),
      isEmpty,
    );

    final manifest = await PortableBackup.inspect(zipFile);
    expect(manifest.userId, seeded.userId);
    expect(manifest.createdAt, fixedNow);
    expect(manifest.schemaVersion, sourceDb.schemaVersion);
    expect(manifest.conversations, isTrue);
    expect(manifest.memories, isTrue);
    expect(manifest.counts['local_profiles'], 1);
    expect(manifest.counts['app_preference_rows'], 1);
    expect(manifest.counts['work_categories'], 2);
    expect(manifest.counts['work_todo_series'], 1);
    expect(manifest.counts['work_todos'], 5);
    expect(manifest.counts['work_table_types'], 1);
    expect(manifest.counts['work_data_tables'], 1);
    expect(manifest.counts['work_data_rows'], 1);
    expect(manifest.counts['local_reports'], 2);
    expect(manifest.counts['report_periods'], 1);
    expect(manifest.counts['report_revisions'], 1);
    expect(manifest.counts['local_attachments'], 3);
    expect(manifest.counts['chat_conversations'], 2);
    expect(manifest.counts['chat_turns'], 3);
    expect(manifest.counts['agent_run_rows'], 3);
    expect(manifest.counts['local_memories'], 2);
    expect(manifest.counts['local_memory_state'], 1);

    // Verify every archive payload SHA-256 matches manifest.files and no
    // credentials, error logs, deleted records or proposals exist in the ZIP.
    final archive = ZipDecoder().decodeBytes(await zipFile.readAsBytes());
    for (final entry in manifest.files.entries) {
      final found = archive.find(entry.key);
      expect(found, isNotNull, reason: 'Missing ${entry.key}');
      final bytes = found!.content;
      expect(bytes.length, entry.value.size);
      expect(sha256.convert(bytes).toString(), entry.value.sha256);
    }
    final dump = allArchiveTextStrings(zipFile);
    for (final forbidden in <String>[
      'sk-synthetic-secret-key-9999',
      seeded.credentialRef,
      'towork.kimi.staged_secret_ref',
      'private-gateway.example.com',
      '私密内网网关',
      'DiagnosticCanaryError',
      'rotated_log_marker',
      'local_error_logs',
      'worker_fixture',
      'ap_replay_hazard',
      'deadbeef',
      'image_failed_skip',
      '已删除会话里的私密正文_绝不外泄',
      '已删除的敏感记忆_绝不外泄',
    ]) {
      expect(dump, isNot(contains(forbidden)));
    }

    // Only emit the synthetic fixture when a reviewer explicitly requests it.
    const reviewPath = String.fromEnvironment('BACKUP_REVIEW_DIRECTORY');
    if (reviewPath.isNotEmpty) {
      await Directory(reviewPath).create(recursive: true);
      await zipFile.copy('$reviewPath/towork-synthetic-v14.zip');
    }

    // Stage into an isolated empty directory without touching sourceDb.
    final stagingDir = Directory('${rootDir.path}/staged_full');
    final stagedManifest = await PortableBackup.stage(zipFile, stagingDir);
    expect(stagedManifest.id, manifest.id);
    expect(stagedManifest.counts, manifest.counts);
    expect(File('${stagingDir.path}/towork-free.sqlite').existsSync(), isTrue);
    expect(Directory('${stagingDir.path}/attachments').existsSync(), isTrue);
    expect(
      Directory('${stagingDir.path}/local_error_logs').existsSync(),
      isFalse,
    );

    final reopened = AppDatabase.background(
      File('${stagingDir.path}/towork-free.sqlite'),
    );
    addTearDown(reopened.close);

    // Credentials & accounts are unconfigured after restore (zero auto-send).
    final restoredConfig = await reopened.readConfiguration();
    expect(restoredConfig.credentialRef, isNull);
    expect(restoredConfig.version, 0);
    expect(
      (await SqliteModelAccountStore(reopened).readAccounts()).accounts,
      isEmpty,
    );
    expect(await reopened.pendingCleanup(), isEmpty);

    // Profile, preferences, workspace entities and causal undo history survive.
    expect((await reopened.loadOrCreateProfile()).nickname, '合成测试用户');
    final restoredPrefs = await SqliteAppPreferencesStore(reopened)
        .loadOrCreate();
    expect(restoredPrefs.theme, 'dark');
    expect(restoredPrefs.customInstructions, '回答保持精炼');

    final restoredStore = SqliteWorkspaceCommandStore(
      reopened,
      clock: () => fixedNow,
    );
    final snap = await restoredStore.load();
    expect(snap.categories, hasLength(2));
    expect(snap.series, hasLength(1));
    expect(snap.todos, hasLength(4));
    expect(
      snap.find(WorkspaceEntityKind.todo, 'todo_main')!.data['note'],
      '更新后的备注',
    );
    await restoredStore.undo(
      seeded.undoableReceiptId,
      operationId: 'op_undo_after_restore',
    );
    final afterUndo = await restoredStore.load();
    expect(
      afterUndo.find(WorkspaceEntityKind.todo, 'todo_main')!.data['note'],
      '确保附件与版本对账一致',
    );

    // Reports, period index and archived revision 1 survive intact.
    final restoredReports = SqliteReportStore(reopened);
    expect(await restoredReports.list(), hasLength(2));
    final currentWeek = await restoredReports.current('weekly:2026-12-21');
    expect(currentWeek, isNotNull);
    expect(currentWeek!.revision, 2);
    expect(currentWeek.summary, '修订后的第二版周报小结');
    final rev1 = await restoredReports.revision('report_week_52', 1);
    expect(rev1, isNotNull);
    expect(rev1!.summary, '第一版周报小结');

    // Attachments and row-to-image provenance survive intact.
    final restoredAttachments = AttachmentStore(
      reopened,
      Directory('${stagingDir.path}/attachments'),
      FlutterImagePreparer(),
    );
    for (final img in <ImageAttachment>[
      seeded.tableDraftImage,
      seeded.tableImportImage,
      seeded.chatImage,
    ]) {
      expect(
        await restoredAttachments.bytes(img.id, original: true),
        await sourceAttachments.bytes(img.id, original: true),
      );
      expect(
        await restoredAttachments.bytes(img.id),
        await sourceAttachments.bytes(img.id),
      );
    }
    final rowSources = await restoredAttachments.sourcesForRow('row_flight');
    expect(rowSources.map((a) => a.id), <String>[seeded.tableImportImage.id]);

    // Non-terminal runs and pending proposals are interrupted & non-replayable,
    // and follow-up turns remain pair-valid.
    final restoredRunStore = SqliteAgentRunStore(reopened);
    final pendingRun = await restoredRunStore.read(seeded.pendingRunId);
    expect(pendingRun.status, AgentRunStatus.interrupted);
    expect(pendingRun.proposal, isNull);
    expect(
      pendingRun.history.last['role'],
      'tool',
      reason: 'Dropped proposal tool call is paired with not_executed result',
    );
    final generatingRun = await restoredRunStore.read(seeded.generatingRunId);
    expect(generatingRun.status, AgentRunStatus.interrupted);
    expect(generatingRun.proposal, isNull);

    final restoredChat = ChatPersistence(reopened, clock: () => fixedNow);
    final chatSnap = await restoredChat.load();
    expect(chatSnap.conversations, hasLength(2));
    final followUp = await restoredChat.prepare(
      inputId: 'input_after_restore',
      sessionId: seeded.activeSessionId,
      content: '恢复后继续提问',
      profile: ModelProfile(model: 'kimi-k2', revision: 1),
      agentEnabled: true,
    );
    expect(followUp.position, 2);

    // Memories survive without deleted entries, and RestoreTarget can read it.
    final restoredMemories = await SqliteMemoryPersistence(reopened).list();
    expect(restoredMemories, hasLength(2));
    final target = await RestoreTarget.read(reopened);
    expect(target.userId, seeded.userId);
    expect(target.empty, isFalse);
  });

  test('disabling conversations and memories eliminates side-channel leaks via attachments or back-references', () async {
    final seeded = await populateRichWorkspace();
    final backup = PortableBackup(
      sourceDb,
      sourceAttachmentsDir,
      appVersion: '1.3.2+28',
      clock: () => fixedNow,
    );

    final coreOnlyZip = await backup.write(
      exportDir,
      conversations: false,
      memories: false,
    );
    final coreManifest = await PortableBackup.inspect(coreOnlyZip);
    expect(coreManifest.conversations, isFalse);
    expect(coreManifest.memories, isFalse);
    expect(coreManifest.counts['chat_conversations'], 0);
    expect(coreManifest.counts['chat_turns'], 0);
    expect(coreManifest.counts['agent_run_rows'], 0);
    expect(coreManifest.counts['agent_run_events'], 0);
    expect(coreManifest.counts['local_memories'], 0);
    expect(coreManifest.counts['local_memory_state'], 0);
    // Only the unsent standalone table draft attachment remains; both the
    // chat-only image and conversation-submitted import image are excluded.
    expect(coreManifest.counts['local_attachments'], 1);

    final archive = ZipDecoder().decodeBytes(await coreOnlyZip.readAsBytes());
    final entryNames = archive.files.map((f) => f.name).toSet();
    expect(
      entryNames.where(
        (n) =>
            n.contains('chat_') ||
            n.contains('agent_run_') ||
            n.contains('local_memor'),
      ),
      isEmpty,
    );
    expect(
      entryNames.any((n) => n.contains(seeded.tableDraftImage.id)),
      isTrue,
    );
    expect(entryNames.any((n) => n.contains(seeded.chatImage.id)), isFalse);
    expect(
      entryNames.any((n) => n.contains(seeded.tableImportImage.id)),
      isFalse,
    );

    final dump = allArchiveTextStrings(coreOnlyZip);
    for (final secret in <String>[
      '识别发票并入账',
      '已为您入账差旅机票',
      '看看这张聊天截图并删除待办',
      '私密聊天截图.png',
      '已入表发票.png',
      '帮我规划下周重点',
      '每周五下午整理发版台账',
      '差旅机票默认走财务台账',
    ]) {
      expect(dump, isNot(contains(secret)));
    }

    final stagedCoreDir = Directory('${rootDir.path}/staged_core');
    await PortableBackup.stage(coreOnlyZip, stagedCoreDir);
    final reopenedCore = AppDatabase.background(
      File('${stagedCoreDir.path}/towork-free.sqlite'),
    );
    addTearDown(reopenedCore.close);
    expect((await ChatPersistence(reopenedCore).load()).turns, isEmpty);
    expect(await SqliteMemoryPersistence(reopenedCore).list(), isEmpty);
    expect(
      (await SqliteWorkspaceCommandStore(reopenedCore).load()).dataRows,
      hasLength(1),
    );

    // Now test conversations: false, memories: true -> memories survive with
    // conversation back-references scrubbed to null while keeping row refs.
    final memWithoutChatZip = await backup.write(
      exportDir,
      conversations: false,
      memories: true,
    );
    final stagedMemDir = Directory('${rootDir.path}/staged_mem_only');
    await PortableBackup.stage(memWithoutChatZip, stagedMemDir);
    final reopenedMem = AppDatabase.background(
      File('${stagedMemDir.path}/towork-free.sqlite'),
    );
    addTearDown(reopenedMem.close);
    final memList = await SqliteMemoryPersistence(reopenedMem).list();
    expect(memList, hasLength(2));
    final aiMem = memList.singleWhere((m) => m.sourceRecordId == 'row_flight');
    expect(aiMem.sourceMessageId, isNull);
    expect(aiMem.sourceSessionId, isNull);
  });

  test('concurrent attachment writes serialize cleanly; missing/corrupt files or publish failures leave no partial package', () async {
    await populateRichWorkspace();

    // Run a concurrent import alongside PortableBackup.write on the same
    // attachment directory to exercise AttachmentStore.withExportLock.
    final concurrentBackup = PortableBackup(
      sourceDb,
      sourceAttachmentsDir,
      appVersion: '1.3.2+28',
    );
    final results = await Future.wait<Object>(<Future<Object>>[
      sourceAttachments.import(SelectedImage('并发票据.png', pngBytes), 'ledger'),
      concurrentBackup.write(exportDir, conversations: true, memories: true),
    ]);
    final concurrentZip = results[1] as File;
    final inspected = await PortableBackup.inspect(concurrentZip);
    expect(inspected.counts['local_attachments'], anyOf(3, 4));
    await concurrentZip.delete();

    // Simulate disk-full / I/O error before publish -> no .zip or .part left.
    final diskFullBackup = PortableBackup(
      sourceDb,
      sourceAttachmentsDir,
      appVersion: '1.3.2+28',
      beforePublish: () =>
          throw const FileSystemException('No space left on device'),
    );
    await expectLater(
      diskFullBackup.write(exportDir, conversations: true, memories: true),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.code,
          'code',
          BackupFormatException.writeFailed,
        ),
      ),
    );
    expect(exportDir.listSync(), isEmpty);

    // Corrupt an attachment binary on disk -> throws checksum, publishes nothing.
    final added = results[0] as ImageAttachment;
    final modelFile = File(
      '${sourceAttachmentsDir.path}/${added.id}.model.png',
    );
    final origModelBytes = await modelFile.readAsBytes();
    await modelFile.writeAsBytes(
      Uint8List.fromList(<int>[
        origModelBytes.first ^ 0xff,
        ...origModelBytes.skip(1),
      ]),
    );
    await expectLater(
      concurrentBackup.write(exportDir, conversations: true, memories: true),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.code,
          'code',
          BackupFormatException.checksum,
        ),
      ),
    );
    expect(exportDir.listSync(), isEmpty);

    // Delete the attachment binary on disk -> throws missing_attachment, publishes nothing.
    await modelFile.delete();
    await expectLater(
      concurrentBackup.write(exportDir, conversations: true, memories: true),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.code,
          'code',
          BackupFormatException.missingAttachment,
        ),
      ),
    );
    expect(exportDir.listSync(), isEmpty);
  });

  test('报告缺失周期入口、修订断档或旧版串期时拒绝发布，原库保留', () async {
    await populateRichWorkspace();
    final backup = PortableBackup(
      sourceDb,
      sourceAttachmentsDir,
      appVersion: '1.3.2+28',
    );
    Future<void> reject(String code) async {
      await expectLater(
        backup.write(exportDir, conversations: true, memories: true),
        throwsA(
          isA<BackupFormatException>().having((e) => e.code, 'code', code),
        ),
      );
      expect(exportDir.listSync(), isEmpty);
      expect(
        (await SqliteReportStore(sourceDb).read('report_week_52'))?.revision,
        2,
      );
    }

    final original = await sourceDb
        .customSelect('SELECT document FROM report_revisions')
        .getSingle();
    final payload =
        jsonDecode(original.read<String>('document')) as Map<String, dynamic>;
    payload['end_at'] = (payload['end_at'] as int) - 1;
    await sourceDb.customStatement('UPDATE report_revisions SET document = ?', [
      jsonEncode(payload),
    ]);
    await reject(BackupFormatException.invalidFormat);
    await sourceDb.customStatement('DELETE FROM report_revisions');
    await reject(BackupFormatException.invalidReference);
    await sourceDb.customStatement(
      'UPDATE local_reports SET revision=1, summary_revision=1',
    );
    await sourceDb.customStatement('DELETE FROM report_periods');
    await expectLater(
      backup.write(exportDir, conversations: true, memories: true),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.code,
          'code',
          BackupFormatException.invalidReference,
        ),
      ),
    );
    expect(exportDir.listSync(), isEmpty);
    expect(
      (await SqliteReportStore(sourceDb).read('report_week_52'))?.revision,
      1,
    );
  });

  test('schema 13 backup migrates to latest schema during stage and rebuilds report_periods index', () async {
    final weekStart = DateTime.utc(2026, 12, 20, 16).microsecondsSinceEpoch;
    final weekEnd = DateTime.utc(2026, 12, 27, 16).microsecondsSinceEpoch;
    final monthStart = DateTime.utc(2026, 11, 30, 16).microsecondsSinceEpoch;
    final monthEnd = DateTime.utc(2026, 12, 31, 16).microsecondsSinceEpoch;

    Map<String, Object?> v13ReportRow({
      required String id,
      required ReportPeriodKind kind,
      required int startAt,
      required int endAt,
      required int updatedAt,
      String? summary,
    }) {
      final doc = buildReport(
        id: id,
        kind: kind,
        startAt: startAt,
        endAt: endAt,
        summary: summary,
      );
      return <String, Object?>{
        'id': id,
        'kind': kind.name,
        'start_at': startAt,
        'end_at': endAt,
        'timezone': 'Asia/Shanghai',
        'snapshot': jsonEncode(doc.snapshotJson()),
        'status': summary == null
            ? ReportDocumentStatus.snapshotReady.name
            : ReportDocumentStatus.summaryReady.name,
        'summary': summary,
        'template_id': 'weekly-simple',
        'created_at': startAt,
        'updated_at': updatedAt,
      };
    }

    final tablePayloads = <String, List<Map<String, Object?>>>{
      'local_profiles': <Map<String, Object?>>[
        <String, Object?>{
          'singleton_id': 1,
          'local_user_id': 'local_v13_user',
          'nickname': '旧版用户',
          'version': 1,
          'created_at': 1700000000,
        },
      ],
      'local_reports': <Map<String, Object?>>[
        v13ReportRow(
          id: 'rep_week_older',
          kind: ReportPeriodKind.weekly,
          startAt: weekStart,
          endAt: weekEnd,
          updatedAt: 100,
          summary: '旧重复周报',
        ),
        v13ReportRow(
          id: 'rep_week_newer',
          kind: ReportPeriodKind.weekly,
          startAt: weekStart,
          endAt: weekEnd,
          updatedAt: 200,
          summary: '最新周报小结',
        ),
        v13ReportRow(
          id: 'rep_month_12',
          kind: ReportPeriodKind.monthly,
          startAt: monthStart,
          endAt: monthEnd,
          updatedAt: 300,
        ),
        v13ReportRow(
          id: 'rep_custom_legacy',
          kind: ReportPeriodKind.custom,
          startAt: weekStart,
          endAt: monthEnd,
          updatedAt: 400,
        ),
      ],
    };

    final archive = Archive();
    final files = <String, Map<String, Object?>>{};
    final counts = <String, int>{};
    for (final entry in tablePayloads.entries) {
      final path = 'tables/${entry.key}.json';
      final bytes = utf8.encode(
        jsonEncode(<String, Object?>{
          'table': entry.key,
          'schema_version': 13,
          'rows': entry.value,
        }),
      );
      archive.add(ArchiveFile.bytes(path, bytes));
      files[path] = <String, Object?>{
        'size': bytes.length,
        'sha256': sha256.convert(bytes).toString(),
      };
      counts[entry.key] = entry.value.length;
    }
    final manifestBytes = utf8.encode(
      jsonEncode(<String, Object?>{
        'app': 'ToWork',
        'format': 'towork_portable_backup',
        'format_version': 1,
        'backup_id': 'backup_v13_fixture',
        'schema_version': 13,
        'app_version': '1.3.0+20',
        'created_at': '2026-12-28T00:00:00.000Z',
        'local_user_id': 'local_v13_user',
        'encrypted': false,
        'credentials_included': false,
        'scope': <String, Object?>{'conversations': false, 'memories': false},
        'counts': counts,
        'files': files,
      }),
    );
    archive.add(ArchiveFile.bytes('manifest.json', manifestBytes));

    final v13Zip = File('${exportDir.path}/legacy_v13.zip')
      ..writeAsBytesSync(ZipEncoder().encodeBytes(archive));

    final inspected = await PortableBackup.inspect(v13Zip);
    expect(inspected.schemaVersion, 13);
    expect(inspected.counts['local_reports'], 4);

    final stagedDir = Directory('${rootDir.path}/staged_v13');
    final stagedManifest = await PortableBackup.stage(v13Zip, stagedDir);
    expect(stagedManifest.schemaVersion, 13);

    final reopened = AppDatabase.background(
      File('${stagedDir.path}/towork-free.sqlite'),
    );
    addTearDown(reopened.close);

    final versionRow = await reopened
        .customSelect('PRAGMA user_version')
        .getSingle();
    expect(versionRow.data.values.single, sourceDb.schemaVersion);

    final store = SqliteReportStore(reopened);
    expect(await store.list(), hasLength(4));
    final winnerWeek = await store.current('weekly:2026-12-21');
    expect(winnerWeek, isNotNull);
    expect(winnerWeek!.id, 'rep_week_newer');
    expect(winnerWeek.summaryHash, winnerWeek.metricsHash);
    expect(winnerWeek.summaryRevision, 1);

    final mappedMonth = await store.current('monthly:2026-12');
    expect(mappedMonth, isNotNull);
    expect(mappedMonth!.id, 'rep_month_12');
    expect(mappedMonth.summaryHash, isNull);
  });
}
