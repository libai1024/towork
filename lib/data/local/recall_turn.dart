import '../../agent/tools/local_recall_tool.dart';
import '../../domain/ai/agent_run.dart';
import '../../domain/ai/model_gateway.dart';
import '../../domain/workspace/workspace_commands.dart';
import 'agent_run_store.dart';
import 'chat_persistence.dart';
import 'recall_reader.dart';

/// Returns null for model-led intents. A successful local turn and its
/// citation keys are committed together, even if no model account exists.
Future<String?> tryLocalRecall(
  ChatPersistence chat,
  String text, {
  String? inputId,
  String? sessionId,
  required bool voice,
  required ModelCancellation signal,
}) async {
  final intent = LocalRecallTool.route(text, DateTime.now());
  if (!intent.local) return null;
  final db = chat.db;
  final tool = LocalRecallTool(SqliteRecallReader(db));
  return db.transaction(() async {
    signal.checkCancelled();
    await db.customStatement('UPDATE chat_turns SET position=position WHERE 0');
    final turn = await chat.prepare(
      inputId: inputId ?? newWorkspaceId('message'),
      content: text,
      agentEnabled: false,
      sessionId: sessionId,
      profile: ModelProfile(model: LocalRecallTool.profile),
      voice: voice,
    );
    if (turn.run.recallKeys != null) return turn.sessionId;
    if (turn.run.profile.model != LocalRecallTool.profile ||
        turn.run.status != AgentRunStatus.queued) {
      throw const AgentFailure(AgentFailureCode.conflict);
    }
    final evidence = await tool(
      LocalRecallTool.route(text, turn.createdAt.toLocal()),
    );
    signal.checkCancelled();
    final runs = SqliteAgentRunStore(db);
    final started = await runs.save(
      turn.run.next(AgentRunStatus.generating),
      expectedRevision: turn.run.revision,
    );
    await runs.save(
      started.next(
        AgentRunStatus.succeeded,
        recallKeys: [for (final item in evidence) item.key],
      ),
      expectedRevision: started.revision,
    );
    signal.checkCancelled();
    return turn.sessionId;
  });
}
