import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/approval_choice.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/chat/local_chat.dart';
import 'package:towork/domain/data_tables/business_queries.dart';
import 'package:towork/l10n/strings.dart';

/// Require the live model to return a *single* three-row batch. Never approve
/// a different proposal just to keep the script going.
Future<void> verifyRelayTable({
  required WidgetTester tester,
  required AppDatabase Function() database,
  required AgentRun Function() latest,
  required List<LocalChatTurn> Function() turns,
  required bool Function() idle,
  required Future<void> Function() reopen,
  required Future<void> Function(
    String text, {
    required AgentRunStatus expectStatus,
    required String stage,
  })
  send,
  required Future<void> Function(bool Function(), {required String stage})
  until,
  required Future<void> Function(String stage, AgentRun run) record,
}) async {
  Future<void> tap(Finder item) async {
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    expect(item.hitTestable(), findsOneWidget);
    await tester.tap(item);
  }

  Finder action(String key) => find.byKey(ValueKey('agent-$key')).last;
  List<JsonObject> pending() =>
      (latest().proposal!['calls'] as List).cast<JsonObject>();
  Future<void> decide(String key, String stage, AgentRunStatus status) async {
    final previous = latest();
    await tap(action(key));
    await until(
      () => idle() && latest().revision > previous.revision,
      stage: stage,
    );
    expect(latest().id, previous.id);
    expect(latest().status, status, reason: '$stage: ${latest().failureCode}');
    await record(stage, latest());
  }

  const waiting = AgentRunStatus.awaitingConfirmation;
  const done = AgentRunStatus.succeeded;
  final store = SqliteWorkspaceCommandStore(database());
  const name = '星海项目采购台账';
  await send(
    '只调用 data_table_create 新建「$name」，本轮不加数据。依次设置四列：'
    '采购事项（必填文本）、含税金额（必填金额，两位小数，单位元）、'
    '交付时间（选填日期时间）、已验收（选填布尔）。',
    expectStatus: waiting,
    stage: 'table-propose',
  );
  final schema = pending().single;
  expect(schema['name'], 'data_table_create');
  final table = schema['after'] as JsonObject;
  expect(table['name'], name);
  final fields = (table['fields'] as List).cast<JsonObject>();
  expect(fields.map((f) => f['name']), ['采购事项', '含税金额', '交付时间', '已验收']);
  expect(fields.map((f) => f['type']), [
    'text',
    'money',
    'datetime',
    'boolean',
  ]);
  expect(fields.map((f) => f['required'] == true), [true, true, false, false]);
  expect(fields[1]['scale'], 2);
  expect(fields[1]['unit'], '元');
  expect((await store.load()).dataTables, isEmpty);
  await decide('approve', 'table-accept', done);
  final created = (await store.load()).dataTables.single;
  expect(created.data['name'], name);
  final ids = BusinessQueries.fields(created).map((f) => f['id']).toList();
  const prices = {'机柜导轨': '680.50', '测试治具': '3200.00', '网络专线': '1500.00'};
  const instant = '2026-12-31T16:30:00Z';
  await send(
    '在「$name」新增三行：机柜导轨 680.50 元、测试治具 3200.00 元、网络专线 1500.00 元。'
    '三行都是未验收，交付时间都是 UTC $instant。金额用字符串。'
    '请在同一条回复中并行调用三次 data_row_create，合并为一个批次让我勾选。仅执行我勾选确认的部分，拒绝的行不要重试。',
    expectStatus: waiting,
    stage: 'rows-propose',
  );
  final batch = pending();
  expect(batch, hasLength(3));
  String title(JsonObject call) => approvalRowIdentity(call)!.title;
  expect(batch.map(title), unorderedEquals(prices.keys));
  for (final row in batch) {
    expect(row['name'], 'data_row_create');
    expect((row['business_table'] as Map)['id'], created.id);
    final values = (row['after'] as Map)['values'] as JsonObject;
    expect(values[ids[1]], prices[title(row)]);
    expect(DateTime.parse(values[ids[2]] as String), DateTime.parse(instant));
    expect(values[ids[3]], false);
  }
  final local = DateFormat('yyyy-MM-dd HH:mm')
      .format(DateTime.parse(instant).toLocal());
  expect(find.textContaining(local, findRichText: true), findsNWidgets(3));
  expect((await store.load()).dataRows, isEmpty);
  final omit = batch.singleWhere((call) => title(call) == '测试治具');
  final check = action('select-${omit['tool_call_id']}');
  await tap(check);
  await tester.pumpAndSettle();
  expect(tester.widget<Checkbox>(check).value, isFalse);
  final revision = latest().revision;
  await tap(action('approval-more'));
  await tester.pumpAndSettle();
  await tap(find.text(strings.refreshChanges).last);
  await until(
    () => idle() && latest().revision > revision,
    stage: 'rows-refresh',
  );
  expect(tester.widget<Checkbox>(check).value, isFalse);
  expect(find.text(strings.confirmSelection(2)), findsOneWidget);
  expect(find.text(strings.rejectSelected(2)), findsOneWidget);
  expect((await store.load()).dataRows, isEmpty);
  await record('rows-refresh', latest());
  await decide('approve', 'rows-partial', waiting);
  expect(title(pending().single), '测试治具');
  expect(latest().receipts, hasLength(1));

  Future<void> verifyRows() async {
    final snapshot = await SqliteWorkspaceCommandStore(database()).load();
    expect(snapshot.dataTables.single.id, created.id);
    final rows = snapshot.dataRows
        .map((r) => r.data['values'] as JsonObject)
        .toList();
    expect(rows.map((v) => v[ids.first]), unorderedEquals(['机柜导轨', '网络专线']));
    for (final values in rows) {
      expect(values[ids[1]], prices[values[ids.first]]);
      expect(DateTime.parse(values[ids[2]] as String), DateTime.parse(instant));
      expect(values[ids[3]], false);
    }
  }

  await verifyRows();
  await decide('reject', 'rows-rejected', done);
  expect(latest().receipts, hasLength(1));
  final choices = latest().approvalChoices;
  expect(choices, hasLength(3));
  expect(choices.where((c) => c['rejected'] == true).single['title'], '测试治具');
  await verifyRows();
  final count = turns().length;
  final session = latest().sessionId;
  final batchId = latest().id;
  await reopen();
  await until(() => turns().length == count, stage: 'rows-reopen');
  await verifyRows();
  await tap(find.byKey(const ValueKey('chat-header-menu')));
  await tester.pumpAndSettle();
  await tap(find.byKey(ValueKey('sidebar-session-$session')));
  await tester.pumpAndSettle();
  expect(latest().id, batchId);
  expect(latest().approvalChoices, choices);
  await record('rows-reopen', latest());
  await tap(find.byTooltip(strings.undoAllChangesInThisRequest).last);
  await until(
    () => turns().any((t) => t.run.id == batchId && t.undoneAt != null),
    stage: 'rows-undo',
  );
  await record('rows-undo', latest());
  expect(turns(), hasLength(count));
  final undone = await SqliteWorkspaceCommandStore(database()).load();
  expect(undone.dataRows, isEmpty);
  expect(undone.dataTables.single.id, created.id);
}
