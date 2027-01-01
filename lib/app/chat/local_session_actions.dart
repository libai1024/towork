import '../../domain/ai/agent_run.dart';
import '../local_chat_runtime.dart';

Future<void> renameLocalSession(
  LocalChatRuntime runtime,
  String id,
  String title,
) async {
  final conversation = runtime.projection.conversation(id);
  if (conversation == null) {
    throw const AgentFailure(AgentFailureCode.conflict);
  }
  await runtime.persistence.rename(
    id,
    title,
    expectedRevision: conversation.revision,
  );
  await runtime.refresh();
}

Future<void> deleteLocalSession(LocalChatRuntime runtime, String id) async {
  await runtime.refresh();
  for (final turn in runtime.projection.data.turns.where(
    (t) => t.sessionId == id && !t.run.isTerminal,
  )) {
    await runtime.runner(true).cancelWaiting(turn.run.id);
  }
  final conversation = runtime.projection.conversation(id);
  if (conversation == null) {
    throw const AgentFailure(AgentFailureCode.conflict);
  }
  await runtime.persistence.delete(id, expectedRevision: conversation.revision);
  await runtime.refresh();
}
