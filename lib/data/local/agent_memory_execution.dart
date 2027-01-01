part of 'agent_tool_executor.dart';

extension _AgentMemoryExecution on SqliteAgentToolExecutor {
  Future<Map<String, Object?>> _memory(
    String name,
    Map<String, Object?> args,
    AgentRun run,
  ) async {
    final memory = SqliteMemoryPersistence(db, clock: _clock);
    // The caller owns the proposal transaction. The privacy check and write
    // share its SQLite snapshot; a peer write cannot race a stale commit.
    if (name != 'memory_search') {
      final current = await memory.agentWriteEpoch();
      if (current == null) return MemoryAgentTools.pausedResult();
      if (run.memoryWriteEpoch == null || current != run.memoryWriteEpoch) {
        return MemoryAgentTools.epochResult();
      }
    }
    try {
      switch (name) {
        case 'memory_create':
          final parsed = MemoryAgentTools.validate(args);
          final write = await memory.remember(
            content: parsed.content,
            kindId: parsed.kindId,
            source: MemoryPersistSource.ai,
            reviewStatus: MemoryReviewStatus.pending,
            occurredAt: parsed.occurredAt,
            entities: parsed.entities,
            sourceMessageId: run.inputId,
            sourceSessionId: run.sessionId,
            expectedEpoch: run.memoryWriteEpoch,
          );
          return MemoryAgentTools.writeResult(
            memoryId: write.memoryId,
            version: write.version,
            epoch: write.epoch,
          );
        case 'memory_search':
          final parsed = MemoryAgentTools.validateSearch(args);
          final now = _clock().toUtc();
          final found = parsed.query.isEmpty
              ? await memory.list(reviewStatus: MemoryReviewStatus.confirmed)
              : await memory.search(parsed.query, limit: parsed.limit);
          return {
            'items': [
              for (final item
                  in found
                      .where((m) => m.isRecallableAt(now))
                      .take(parsed.limit))
                MemoryAgentTools.item(
                  id: item.id,
                  version: item.version,
                  kindId: item.kindId,
                  content: item.content,
                  updatedAt: item.updatedAt,
                ),
            ],
            'match': parsed.query.isEmpty ? 'recent' : 'keyword',
          };
        default:
          final parsed = MemoryAgentTools.validateUpdate(args);
          final updated = await memory.update(
            parsed.id,
            content: parsed.content,
            kindId: parsed.kindId,
            occurredAt: parsed.hasOccurredAt
                ? parsed.occurredAt
                : keepMemoryOccurredAt,
            entities: parsed.entities,
            reviewStatus: MemoryReviewStatus.pending,
            sourceMessageId: run.inputId,
            sourceSessionId: run.sessionId,
            expectedVersion: parsed.expectedVersion,
            expectedEpoch: run.memoryWriteEpoch,
          );
          return MemoryAgentTools.writeResult(
            memoryId: updated.id,
            version: updated.version,
            epoch: updated.epoch,
          );
      }
    } on MemoryPersistenceFailure catch (failure) {
      return switch (failure.code) {
        MemoryPersistenceFailureCode.paused => MemoryAgentTools.pausedResult(),
        MemoryPersistenceFailureCode.epochChanged =>
          MemoryAgentTools.epochResult(),
        MemoryPersistenceFailureCode.notFound =>
          MemoryAgentTools.notFoundResult(),
        MemoryPersistenceFailureCode.versionConflict =>
          MemoryAgentTools.versionResult(),
        _ => MemoryAgentTools.invalidContentResult(),
      };
    }
  }
}
