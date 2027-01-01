// Run with flutter test --no-pub -r expanded tool/benchmarks/chat_history_test.dart
// Compares the same synthetic SQLite data on one machine. Timings are
// diagnostic only, so ordinary test suites do not enforce device-specific limits.
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/chat_persistence.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';

void main() {
  test('local history read and repeated projection', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final clock = DateTime(2026, 12, 28);
    final profile = ModelProfile(model: 'fixture');
    final projection = LocalChatProjection();
    addTearDown(projection.dispose);
    final store = ChatPersistence(db);
    const count = 500;
    const rounds = 8;
    final stamp = clock.microsecondsSinceEpoch;
    var units = 0;
    await db.batch((batch) {
      for (var i = 0; i < count; i++) {
        final id = 's_$i';
        batch.insert(
          db.chatConversations,
          ChatConversationsCompanion.insert(
            id: id,
            title: '行程$i',
            revision: rounds,
            createdAt: stamp + i,
            updatedAt: stamp + i,
          ),
        );
        for (var j = 0; j < rounds; j++) {
          final inputId = 'i_${i}_$j', runId = 'r_${i}_$j';
          final content = '帮我准备$i组的报表，版本$j';
          final run = AgentRun(
            id: runId,
            sessionId: id,
            inputId: inputId,
            profile: profile,
            status: AgentRunStatus.succeeded,
            history: [
              {'role': 'user', 'content': content},
              {'role': 'assistant', 'content': '报表已整理。$i / $j'},
            ],
          );
          final payload = jsonEncode(run.toJson());
          units += payload.length;
          batch.insert(
            db.agentRunRows,
            AgentRunRowsCompanion.insert(
              id: runId,
              sessionId: id,
              inputId: inputId,
              revision: 1,
              status: run.status.name,
              initialRequest: '{}',
              payload: payload,
            ),
          );
          batch.insert(
            db.chatTurns,
            ChatTurnsCompanion.insert(
              inputId: inputId,
              sessionId: id,
              runId: runId,
              content: content,
              position: j,
              historyStart: 0,
              createdAt: stamp + i + j,
              agentEnabled: true,
            ),
          );
        }
      }
    });
    debugPrint('SAMPLE sessions=$count turns=${rounds * count} units=$units');
    final loads = <int>[], projections = <int>[], reads = <int>[];
    // Discard two warm-up runs and report the median of the next seven.
    for (var k = 0; k < 9; k++) {
      final watch = Stopwatch()..start();
      final snapshot = await store.load();
      final load = watch.elapsedMicroseconds;
      expect(snapshot.turns.length, count * rounds);
      watch.reset();
      projection.accept(snapshot);
      final project = watch.elapsedMicroseconds;
      expect(projection.snapshot.length, count);
      watch.reset();
      var sum = 0;
      // A coprime stride visits every session without sequential lookup bias.
      for (var j = 0; j < 500; j++) {
        final i = (j * 379) % count;
        sum += projection.messageById('i_${i}_6')!.content.length;
        sum += projection.sessionById('s_$i')!.title.length;
        sum += projection.turn('r_${i}_4')!.position;
      }
      final lookup = watch.elapsedMicroseconds;
      expect(sum, greaterThan(500));
      if (k >= 2) {
        loads.add(load);
        projections.add(project);
        reads.add(lookup);
      }
    }
    for (final a in [loads, projections, reads]) {
      a.sort();
    }
    debugPrint(
      'MEDIAN_US load=${loads[3]} project=${projections[3]} lookup=${reads[3]}',
    );
  });
}
