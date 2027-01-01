import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/report_generation.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/memory_persistence.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/local/workspace_data_export.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/domain/workspace/export_section.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

import '../../support/free/fake_model_gateway.dart';

void main() {
  late AppDatabase db;
  late Directory dir;
  late WorkspaceDataExport service;
  final now = DateTime.utc(2026, 12, 28);
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('towork_export_');
    db = AppDatabase(NativeDatabase.memory());
    service = WorkspaceDataExport(db);
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<Map<String, dynamic>> read(Set<ExportSection> areas) async {
    final file = await service.write(dir, sections: areas, at: now);
    final decoded =
        jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    await file.delete();
    return decoded;
  }

  test(
    'only selected live data is exported, never demo or configuration',
    () async {
      final gateway = FakeKimiGateway();
      final settings = ModelSettingsService(db, FakeKeyVault(), gateway);
      final saved = await settings.save(
        profile: ModelProfile(model: 'not-in-export'),
        expectedVersion: 0,
        newKey: 'fixture-export-credential',
      );
      final store = SqliteWorkspaceCommandStore(db, clock: () => now);
      await store.execute(
        WorkspaceCommand(
          operationId: 'op_create',
          actions: [
            WorkspaceMutation(
              actionId: 'todo',
              kind: WorkspaceEntityKind.todo,
              entityId: 'todo_a',
              mutation: WorkspaceMutationKind.create,
              patch: const {'title': '现有待办', 'note': '这里是备注'},
            ),
          ],
        ),
      );
      final reports = ReportGenerationService(db, settings, clock: () => now);
      final report = await reports.generate(
        kind: ReportPeriodKind.weekly,
        timezone: 'Asia/Shanghai',
      );
      await SqliteReportStore(db).saveSummary(report.id, summary: '归档的那一周');
      final memories = SqliteMemoryPersistence(db);
      await memories.remember(content: '用户选择的记忆', kindId: 'fact');
      final deleted = await memories.remember(content: '已经清除', kindId: 'fact');
      await memories.delete(deleted.memoryId);
      await db.customStatement(
        "INSERT INTO chat_conversations (id,title,revision,created_at,updated_at,deleted_at) VALUES ('room','标题可选',1,1,1,NULL),('gone','已删除会话',1,1,1,1)",
      );
      await db.customStatement(
        "INSERT INTO chat_turns (input_id,session_id,run_id,content,position,history_start,created_at,agent_enabled) VALUES ('test','room','run','对话原文',0,0,1,1)",
      );
      final defaults = await read(ExportSection.defaults);
      expect(defaults['format'], 'towork_data_export');
      expect(defaults['counts']['todos'], 1);
      expect(defaults['todos'].single['payload']['title'], '现有待办');
      expect(defaults['todos'].single['id'], 'todo_a');
      expect(defaults['reports'].single['summary'], '归档的那一周');
      expect(defaults['reports'].single['snapshot']['metrics']['created'], 1);
      expect(defaults.containsKey('chat_sessions'), isFalse);
      expect(defaults.containsKey('memories'), isFalse);
      final all = await read(ExportSection.values.toSet());
      expect(all['chat_sessions'].single['title'], '标题可选');
      expect(all['memories'].single['content'], '用户选择的记忆');
      expect(all['counts']['memories'], 1);
      for (final private in [
        'fixture-export-credential',
        saved.configuration.credentialRef!,
        'not-in-export',
        '已经清除',
        '已删除会话',
        '对话原文',
        'op_create',
        'credential_ref',
      ]) {
        expect(jsonEncode(all), isNot(contains(private)));
      }
      expect(gateway.calls, 0);
    },
  );

  test(
    'multi-chunk table export retains columns, exact values and Unicode',
    () async {
      final store = SqliteWorkspaceCommandStore(db);
      await store.execute(
        WorkspaceCommand(
          operationId: 'group',
          actions: [
            WorkspaceMutation(
              actionId: 'create_table',
              kind: WorkspaceEntityKind.dataTable,
              entityId: 'ledger',
              mutation: WorkspaceMutationKind.create,
              patch: const {
                'name': '项目',
                'fields': [
                  {
                    'id': 'title',
                    'name': '项目名',
                    'type': 'text',
                    'required': true,
                    'options': <Object?>[],
                  },
                  {
                    'id': 'value',
                    'name': '金额',
                    'type': 'money',
                    'scale': 2,
                    'options': <Object?>[],
                    'required': false,
                  },
                ],
              },
            ),
          ],
        ),
      );
      final prefix = '记录🧑🏽‍💻 \n"字段" ' * 32;
      await store.execute(
        WorkspaceCommand(
          operationId: 'rows',
          actions: [
            for (var i = 0; i < 240; i++)
              WorkspaceMutation(
                actionId: 'row_$i',
                kind: WorkspaceEntityKind.dataRow,
                entityId: 'r_$i',
                mutation: WorkspaceMutationKind.create,
                patch: {
                  'table_id': 'ledger',
                  'values': {'title': '$prefix$i', 'value': '1234.50'},
                },
              ),
          ],
        ),
      );
      final data = await read({ExportSection.tables});
      expect(data['counts'], {
        'data_tables': 1,
        'table_types': 0,
        'data_rows': 240,
      });
      expect(data['data_tables'].single['payload']['fields'][1]['name'], '金额');
      final rows = data['data_rows'] as List;
      expect(rows, hasLength(240));
      final record = rows.firstWhere((r) => r['id'] == 'r_139');
      expect(record['payload']['values'], {
        'title': '${prefix}139',
        'value': '1234.50',
      });
      expect(data.containsKey('todos'), isFalse);
    },
  );

  test(
    'empty scope, corrupt rows and collisions never publish a partial file',
    () async {
      await expectLater(service.write(dir, sections: {}), throwsArgumentError);
      await db.customStatement(
        "INSERT INTO work_categories(id,version,archived,sort_order,payload,created_at,updated_at) VALUES('bad',1,0,0,'{',0,0)",
      );
      await expectLater(
        service.write(dir, sections: {ExportSection.tasks}, at: now),
        throwsA(isA<FormatException>()),
      );
      expect(dir.listSync(), isEmpty);
      final ok = await service.write(
        dir,
        sections: {ExportSection.reports},
        at: now,
      );
      final before = await ok.readAsBytes();
      await expectLater(
        service.write(dir, sections: {ExportSection.tables}, at: now),
        throwsA(isA<FileSystemException>()),
      );
      expect(await ok.readAsBytes(), before);
      expect(dir.listSync().single.path, ok.path);
    },
  );
}
