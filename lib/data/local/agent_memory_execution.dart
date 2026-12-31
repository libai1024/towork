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
      if (current != run.memoryWriteEpoch) {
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
            topicKey: parsed.topicKey,
            expiresAt: parsed.expiresAt,
            pinned: parsed.pinned,
            scope: parsed.scope,
            aliases: parsed.aliases,
            source: MemoryPersistSource.ai,
            sourceMessageId: run.inputId,
          );
          return MemoryAgentTools.writeResult(
            memoryId: write.memoryId,
            version: write.version,
            epoch: write.epoch,
            supersededId: write.supersededId,
            deduplicated: write.deduplicated,
          );
        case 'memory_search':
          final parsed = MemoryAgentTools.validateSearch(args);
          final now = _clock().toUtc();
          final found = parsed.query.isEmpty
              ? await memory.list()
              : await memory.search(parsed.query, limit: parsed.limit);
          final active = found
              .where((m) => m.expiresAt == null || m.expiresAt!.isAfter(now))
              .take(parsed.limit)
              .toList();
          if (parsed.query.isNotEmpty && active.isNotEmpty) {
            await memory.recordRecall(active.map((m) => m.id));
          }
          return {
            'items': [
              for (final item in active)
                MemoryAgentTools.item(
                  id: item.id,
                  version: item.version,
                  kindId: item.kindId,
                  content: item.content,
                  updatedAt: item.updatedAt,
                  topicKey: item.topicKey,
                  expiresAt: item.expiresAt,
                  pinned: item.pinned,
                  scope: item.scope,
                  aliases: item.aliases,
                ),
            ],
            'match': parsed.query.isEmpty ? 'recent' : 'keyword',
          };
        case 'memory_forget':
          final parsed = MemoryAgentTools.validateForget(args);
          await memory.delete(
            parsed.id,
            expectedVersion: parsed.expectedVersion,
          );
          return MemoryAgentTools.forgetResult(
            memoryId: parsed.id,
            epoch: await memory.epoch(),
          );
        default:
          final parsed = MemoryAgentTools.validateUpdate(args);
          final updated = await memory.update(
            parsed.id,
            content: parsed.content,
            kindId: parsed.kindId,
            topicKey: parsed.topicKey,
            expiresAt: parsed.expiresAt,
            pinned: parsed.pinned,
            scope: parsed.scope,
            aliases: parsed.aliases,
            expectedVersion: parsed.expectedVersion,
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
