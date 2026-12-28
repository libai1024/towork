import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/agent/agent_runner.dart';
import 'package:towork/agent/record_tool_scope.dart';
import 'package:towork/app/business_row_search_provider.dart';
import 'package:towork/data/local/agent_run_store.dart';
import 'package:towork/data/local/agent_tool_executor.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/chat/business_panel.dart';
import 'package:towork/domain/chat/chat_question.dart';
import 'package:towork/domain/chat/record_target.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

import '../support/free/business_agent_fixture.dart';
import '../support/free/scripted_business_model.dart';

void main() {
  late AppDatabase db;
  late SqliteWorkspaceCommandStore workspace;
  late SqliteAgentToolExecutor tools;
  late SqliteAgentRunStore runs;
  var n = 0;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    workspace = SqliteWorkspaceCommandStore(db);
    tools = SqliteAgentToolExecutor(db);
    runs = SqliteAgentRunStore(db);
    await workspace.execute(businessAgentFixture());
    final prefs = SqliteAppPreferencesStore(db);
    final prev = await prefs.loadOrCreate();
    await prefs.update({'permission': 'auto'}, expectedVersion: prev.version);
  });
  tearDown(() => db.close());
  Future<AgentRun> generate(
    List<JsonObject> calls, {
    RecordTarget? target,
  }) async {
    final turn = await ChatPersistence(db).prepare(
      inputId: 'msg${++n}',
      content: 'test',
      profile: ModelProfile(model: 'test'),
      agentEnabled: true,
      recordTarget: target,
    );
    final running = await runs.save(
      turn.run.next(AgentRunStatus.generating, round: 1),
      expectedRevision: turn.run.revision,
    );
    return tools.propose(running, businessCalls(calls));
  }

  Future<AgentRun> confirm(AgentRun run) => tools.execute(
    run,
    approval: AgentApproval(
      runRevision: run.revision,
      proposalId: run.proposal!['id'] as String,
      digest: run.proposal!['digest'] as String,
    ),
  );
  test('record scope survives multiple model rounds and blocks a mixed write batch', () async {
    final chat = ChatPersistence(db);
    final turn = await chat.prepare(
      inputId: 'declined',
      content: '都不是',
      profile: ModelProfile(model: 'fixture'),
      agentEnabled: true,
      recordTarget: noRecordSelected,
    );
    final gateway = ScriptedBusinessModel();
    final result = await AgentRunner(
      gateway: gateway,
      store: runs,
      tools: tools,
    ).resume(turn.run.id, apiKey: 'synthetic-fixture');
    expect(result.status, AgentRunStatus.failed);
    expect(result.receipts, isEmpty);
    expect(gateway.requests, hasLength(4));
    for (final request in gateway.requests) {
      expect(selectedRecord(request.messages), noRecordSelected);
      expect(
        request.tools,
        RecordToolScope.schemasFor(request.messages, tools.schemas),
      );
    }
    final snapshot = await workspace.load();
    expect(snapshot.dataRows, hasLength(2));
    expect(snapshot.dataRows.every((row) => row.version == 1), isTrue);
  });

  test('only compatible tools are advertised for each kind of selection', () {
    Set<String> names(RecordTarget target) => RecordToolScope.schemasFor(
      [
        recordContext(target),
        {'role': 'user', 'content': '选项'},
        {'role': 'assistant', 'content': '继续查询'},
      ],
      tools.schemas,
    ).map((schema) => (schema['function'] as Map)['name'] as String).toSet();

    final reads = names(noRecordSelected);
    expect(
      reads,
      containsAll([
        'todo_get',
        'todo_list',
        'show_question',
        'show_record_choices',
        'show_data_rows',
      ]),
    );
    expect(
      reads.intersection({
        'todo_create',
        'todo_update',
        'todo_delete',
        'memory_create',
        'data_row_delete',
      }),
      isEmpty,
    );
    expect(names((id: 'todo', tableId: null)).difference(reads), {
      'todo_update',
      'todo_complete',
      'todo_delete',
      'todo_repeat_start',
      'todo_repeat_update',
      'todo_repeat_delete',
    });
    expect(names((id: 'row', tableId: 'ledger')).difference(reads), {
      'data_row_update',
      'data_row_delete',
    });
    expect(
      RecordToolScope.schemasFor([
        {'role': 'user', 'content': '新消息'},
      ], tools.schemas),
      same(tools.schemas),
    );
  });

  test('none of the suggested records keeps this answer read-only, including retries', () async {
    final read = await generate([
      businessCall('list', 'todo_list', {}),
    ], target: noRecordSelected);
    expect(selectedRecord(read.history), noRecordSelected);
    expect((await tools.execute(read)).receipts, isEmpty);
    await expectLater(
      ChatPersistence(db).prepare(
        inputId: read.inputId,
        content: 'test',
        profile: read.profile,
        agentEnabled: true,
      ),
      throwsA(isA<AgentFailure>()),
    );
    for (final (name, args) in <(String, JsonObject)>[
      ('todo_complete', {'id': 'todo', 'expected_version': 1}),
      ('todo_delete', {'id': 'todo', 'expected_version': 1}),
      ('todo_create', {'title': '没有选择'}),
      (
        'data_row_delete',
        {
          'id': 'keep',
          'table_id': 'ledger',
          'expected_version': 1,
          'expected_table_version': 1,
        },
      ),
      ('memory_create', {'content': '错误选择'}),
    ]) {
      await expectLater(
        generate([
          businessCall('unknown', name, args),
        ], target: noRecordSelected),
        throwsA(isA<AgentFailure>()),
      );
    }
    final snapshot = await workspace.load();
    expect(snapshot.todos.single.version, 1);
    expect(snapshot.dataRows, hasLength(2));
  });

  test('record markers expire after the answer and ordinary user text has no scope', () async {
    final chat = ChatPersistence(db);
    final turn = await chat.prepare(
      inputId: 'first',
      content: '都不是',
      profile: ModelProfile(model: 'test'),
      agentEnabled: true,
      recordTarget: noRecordSelected,
    );
    expect(selectedRecord(turn.run.history), noRecordSelected);
    final next = await chat.prepare(
      inputId: 'next',
      sessionId: turn.sessionId,
      content: '创建新待办',
      profile: turn.run.profile,
      agentEnabled: true,
    );
    expect(selectedRecord(next.run.history), isNull);
    expect(next.run.history.where(isRecordContext), isEmpty);
    expect(
      selectedRecord([
        {'role': 'user', 'content': recordContext(noRecordSelected)['content']},
        {'role': 'user', 'content': '都不是'},
      ]),
      isNull,
    );
  });

  test('ambiguity picks an exact ID, rejects a different target and requires approval in auto mode', () async {
    await workspace.execute(
      WorkspaceCommand(
        operationId: 'seed2',
        actions: [
          WorkspaceMutation(
            actionId: 'second',
            kind: WorkspaceEntityKind.todo,
            entityId: 'other',
            mutation: WorkspaceMutationKind.create,
            patch: {'title': '核对账本'},
          ),
        ],
      ),
    );
    final choice = await tools.execute(
      await generate([
        businessCall('pick', 'show_record_choices', {
          'question': '改哪一条？',
          'todo_ids': ['todo', 'other'],
        }),
      ]),
    );
    final q = questionsFromHistory(choice.history, 0).values.single;
    expect(q.records, isTrue);
    expect(q.options, ['todo', 'other']);
    final target = (id: 'other', tableId: null);
    JsonObject edit(String id) => businessCall('update', 'todo_update', {
      'id': id,
      'expected_version': 1,
      'patch': {'title': '改后的标题'},
    });
    await expectLater(
      generate([edit('todo')], target: target),
      throwsA(isA<AgentFailure>()),
    );
    final waiting = await tools.execute(
      await generate([edit('other')], target: target),
    );
    expect(waiting.status, AgentRunStatus.awaitingConfirmation);
    expect(
      (await workspace.load()).find(WorkspaceEntityKind.todo, 'other')!.version,
      1,
    );
    await confirm(waiting);
    final saved = await workspace.load();
    expect(
      saved.find(WorkspaceEntityKind.todo, 'other')!.data['title'],
      '改后的标题',
    );
    expect(saved.find(WorkspaceEntityKind.todo, 'todo')!.data['title'], '核对账本');
  });
  test('reselection cancels only the exact pending proposal and rejects an approval race', () async {
    final call = businessCall('finish', 'todo_complete', {
      'id': 'todo',
      'expected_version': 1,
    });
    Future<AgentRun> pending() async => tools.execute(
      await generate([call], target: (id: 'todo', tableId: null)),
    );
    Future<void> replace(AgentRun run) async {
      await ChatPersistence(db).prepare(
        inputId: 'replace_${run.inputId}',
        content: '重新选择',
        profile: run.profile,
        agentEnabled: true,
        sessionId: run.sessionId,
        replyToInputId: run.inputId,
        replacePendingRevision: run.revision,
      );
    }

    final first = await pending();
    await replace(first);
    expect((await runs.read(first.id)).status, AgentRunStatus.cancelled);
    final second = await pending();
    await confirm(second);
    await expectLater(replace(second), throwsA(isA<AgentFailure>()));
  });

  test('reselection after cancellation checks the conversation and the saved revision', () async {
    const choice = (id: 'todo', tableId: null);
    final chat = ChatPersistence(db);
    final prepared = await generate([
      businessCall('finish', 'todo_complete', {
        'id': 'todo',
        'expected_version': 1,
      }),
    ], target: choice);
    final waiting = await tools.execute(prepared);
    final stopped = await runs.save(
      waiting.next(AgentRunStatus.cancelled),
      expectedRevision: waiting.revision,
    );
    Future<void> select(String? reply, int revision) async {
      await chat.prepare(
        inputId: 'answer2',
        content: '都不是',
        sessionId: stopped.sessionId,
        profile: stopped.profile,
        agentEnabled: true,
        replyToInputId: reply,
        replacePendingRevision: revision,
        recordTarget: noRecordSelected,
      );
    }

    await expectLater(
      select(null, stopped.revision),
      throwsA(isA<AgentFailure>()),
    );
    await expectLater(
      select(stopped.inputId, waiting.revision),
      throwsA(isA<AgentFailure>()),
    );
    await select(stopped.inputId, stopped.revision);
    final next = (await chat.load()).turns.singleWhere(
      (t) => t.inputId == 'answer2',
    );
    expect(selectedRecord(next.run.history), noRecordSelected);
    expect(next.run.history.where(isRecordContext), hasLength(1));
    expect((await workspace.load()).todos.single.version, 1);
  });

  test('SQL-filtered live card pages 120 records, payment leaves the filter only on approval', () async {
    await workspace.execute(
      WorkspaceCommand(
        operationId: 'more_rows',
        actions: [
          for (int i = 0; i < 118; i++)
            WorkspaceMutation(
              actionId: 'add_$i',
              kind: WorkspaceEntityKind.dataRow,
              entityId: 'row_$i',
              mutation: WorkspaceMutationKind.create,
              patch: {
                'table_id': 'ledger',
                'values': {'title': '采购 $i', 'paid': false},
              },
            ),
        ],
      ),
    );
    final args = <String, Object?>{
      'table_id': 'ledger',
      'field_ids': ['title', 'amount', 'paid'],
      'filters': [
        {'field_id': 'paid', 'op': 'eq', 'value': false},
      ],
      'action': {'field_id': 'paid', 'value': true},
    };
    final read = await tools.execute(
      await generate([businessCall('results', 'show_data_rows', args)]),
    );
    final panel = businessPanelsFromHistory(read.history, 0).values.single;
    final search = BusinessRowSearch(db);
    Future<JsonObject> query(int page) =>
        search.rows({...panel.query, 'limit': 5}, displayPage: page);
    final last = await query(23);
    expect(last['total'], 120);
    expect(last['items'], hasLength(5));
    final id = ((last['items'] as List).last as Map)['id'] as String;
    final waiting = await tools.execute(
      await generate(
        [
          businessCall('pay', 'data_row_update', {
            'table_id': 'ledger',
            'expected_table_version': 1,
            'id': id,
            'expected_version': 1,
            'values': {'paid': true},
          }),
        ],
        target: (id: id, tableId: 'ledger'),
      ),
    );
    expect(waiting.status, AgentRunStatus.awaitingConfirmation);
    expect((await query(23))['total'], 120);
    await confirm(waiting);
    final after = await query(23);
    expect(after['total'], 119);
    expect(after['items'], hasLength(4));
    expect(
      (after['items'] as List).map((r) => (r as Map)['id']),
      isNot(contains(id)),
    );
    final turn = (await ChatPersistence(
      db,
    ).load()).turns.firstWhere((t) => t.run.id == read.id);
    expect(turn.messages.where((m) => m.businessPanel != null), hasLength(1));
  });
}
