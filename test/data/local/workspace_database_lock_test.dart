import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' show Database;
import 'package:towork/agent/report_agent_tools.dart';
import 'package:towork/data/local/agent_run_store.dart';
import 'package:towork/data/local/agent_tool_executor.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/period_report_opener.dart';
import 'package:towork/data/local/workspace_database_lock.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/reports/report_documents.dart';

// Report actual contention across isolates so the owner can commit without
// relying on a sleep or an assumed ordering between the two connections.
void Function(Database) _notifyOnBusy(SendPort signal) => (sqlite) {
  configureWorkspaceConnection(sqlite);
  sqlite.busyHandler = (_) {
    signal.send(null);
    return false;
  };
};

void main() {
  late Directory dir;
  late AppDatabase owner, peer;
  late ReceivePort busy;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('workspace-lock-');
    final file = File('${dir.path}/workspace.sqlite');
    owner = AppDatabase.background(file);
    await owner.customSelect('SELECT 1').getSingle();
    busy = ReceivePort();
    peer = AppDatabase(
      NativeDatabase.createInBackground(
        file,
        setup: _notifyOnBusy(busy.sendPort),
      ),
    );
    await peer.customSelect('SELECT 1').getSingle();
  });

  tearDown(() async {
    busy.close();
    await peer.close();
    await owner.close();
    await dir.delete(recursive: true);
  });

  test(
    'a busy Quick Assist proposal reads the report committed by the main app',
    () async {
      final now = DateTime.utc(2027, 1, 3, 2);
      const zone = 'Asia/Shanghai';
      final runs = SqliteAgentRunStore(peer);
      final queued = await runs.create(
        AgentRun(
          id: 'run',
          inputId: 'input',
          sessionId: 'session',
          profile: ModelProfile(
            model: 'fixture',
            product: ProviderKind.kimiCode,
          ),
          history: [
            {'role': 'user', 'content': '总结一下上个月'},
          ],
        ),
      );
      final generating = await runs.save(
        queued.next(AgentRunStatus.generating, round: 1),
        expectedRevision: queued.revision,
      );
      final locked = Completer<void>();
      final publish = owner.transaction(() async {
        final doc = await SqlitePeriodReports(owner).open(
          ReportPeriodKind.monthly,
          now: now,
          timezone: zone,
          previous: true,
        );
        locked.complete();
        await busy.first.timeout(const Duration(seconds: 5));
        return doc.id;
      });
      await locked.future;
      final observe =
          SqliteAgentToolExecutor(
            peer,
            clock: () => now,
            deviceTimezone: () async => zone,
          ).propose(
            generating,
            ModelCompleted(
              assistantMessage: {
                'role': 'assistant',
                'tool_calls': [
                  {
                    'id': 'c1',
                    'type': 'function',
                    'function': {
                      'name': ReportAgentTools.name,
                      'arguments': '{"month":"previous_month"}',
                    },
                  },
                ],
              },
              finishReason: 'tool_calls',
            ),
          );
      final (id, ready) = await (publish, observe).wait;
      expect(ready.status, AgentRunStatus.ready);
      final call = (ready.proposal!['calls']! as List).single as Map;
      expect(call['operation'], 'query');
      expect((call['result']! as Map)['report_id'], id);
      final events = await owner.select(owner.agentRunEvents).get();
      expect(events.map((e) => e.sequence), unorderedEquals([1, 2, 3]));
    },
  );

  test(
    'a busy error inside the body rolls back and never replays effects',
    () async {
      var entered = 0;
      await expectLater(
        owner.transactionWithBusyRetry(() async {
          entered++;
          await owner.customStatement(
            'CREATE TABLE provisional (revision INTEGER)',
          );
          // The other connection cannot enter a write while the owner holds it.
          await peer.customStatement(
            'UPDATE agent_run_rows SET revision=revision WHERE 0',
          );
        }),
        throwsA(
          predicate<Object>((e) => e.toString().contains('SqliteException(5)')),
        ),
      );
      expect(entered, 1);
      expect(
        await owner
            .customSelect(
              "SELECT 1 FROM sqlite_master WHERE name='provisional'",
            )
            .get(),
        isEmpty,
      );
    },
  );
}
