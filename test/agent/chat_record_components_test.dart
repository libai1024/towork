import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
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
