import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../agent/tools/local_recall_tool.dart';
import '../../data/local/recall_reader.dart';
import '../../domain/chat/recall.dart';
import '../local_chat_runtime.dart';

typedef RecallResult = ({
  bool missing,
  bool clarify,
  List<RecallEvidence> evidence,
});
const noSource = (missing: true, clarify: false, evidence: <RecallEvidence>[]);

Future<RecallResult> resolveRecall(
  LocalChatRuntime? runtime,
  String runId,
) async {
  final turn = runtime?.projection.turn(runId);
  if (runtime == null ||
      turn == null ||
      turn.run.profile.model != LocalRecallTool.profile ||
      turn.run.recallKeys == null ||
      turn.undoneAt != null) {
    return noSource;
  }
  final query = LocalRecallTool.route(turn.content, turn.createdAt.toLocal());
  final keys = turn.run.recallKeys!;
  final tool = LocalRecallTool(SqliteRecallReader(runtime.db));
  final rows = await tool.verify(query, keys);
  return (
    missing: keys.isNotEmpty && rows.length != keys.length,
    clarify: query.intent == RecallIntent.clarify,
    evidence: rows,
  );
}

final recallResultProvider = StreamProvider.autoDispose
    .family<RecallResult, String>((ref, id) async* {
      final runtime = ref.watch(localChatRuntimeProvider);
      if (runtime == null) {
        yield noSource;
        return;
      }
      final db = runtime.db;
      final changes = db.customSelect(
        'SELECT 1',
        readsFrom: {
          db.workTodos,
          db.workspaceOperations,
          db.localReports,
          db.localMemories,
          db.localMemoryState,
          db.workDataRows,
          db.chatConversations,
        },
      );
      await for (final _ in changes.watch()) {
        yield await resolveRecall(runtime, id);
      }
    });

final recallMemoryTextProvider = FutureProvider.autoDispose
    .family<String?, ({String run, String key})>((ref, source) async {
      final runtime = ref.watch(localChatRuntimeProvider);
      final result = ref.watch(recallResultProvider(source.run)).asData?.value;
      final item = result?.evidence
          .where((e) => e.key == source.key && e.kind == RecallKind.memory)
          .firstOrNull;
      if (item == null || runtime == null) return null;
      final db = runtime.db;
      final row = await (db.select(
        db.localMemories,
      )..where((m) => m.id.equals(item.id))).getSingleOrNull();
      if (row?.deletedAt != null || row?.version.toString() != item.version) {
        return null;
      }
      return row?.content;
    });
