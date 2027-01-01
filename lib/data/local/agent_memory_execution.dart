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
            topicKey: parsed.fields.topicKey,
            scope: parsed.fields.scope ?? 'global',
            aliases: parsed.fields.aliases ?? const [],
            pinned: parsed.fields.pinned ?? false,
            expiresAt: parsed.fields.expiresAt,
            source: MemoryPersistSource.ai,
            reviewStatus: MemoryReviewStatus.pending,
            occurredAt: parsed.occurredAt,
            entities: parsed.entities,
            sourceMessageId: run.inputId,
            sourceSessionId: run.sessionId,
            expectedEpoch: run.memoryWriteEpoch,
          );
          return {
            ...MemoryAgentTools.writeResult(
              memoryId: write.memoryId,
              deduplicated: write.deduplicated,
              version: write.version,
              epoch: write.epoch,
            ),
            'status': write.reviewStatus.wire,
          };
        case 'memory_search':
          final parsed = MemoryAgentTools.validateSearch(args);
          final now = _clock().toUtc();
          final found = parsed.query.isEmpty
              ? await memory.list(reviewStatus: MemoryReviewStatus.confirmed)
              : await memory.search(parsed.query, limit: parsed.limit);
          final matches = found
              .where((m) => m.isRecallableAt(now))
              .take(parsed.limit)
              .toList();
          await memory.recordRecall(matches.map((m) => m.id));
          return {
            'items': [
              for (final item in matches)
                MemoryAgentTools.item(
                  id: item.id,
                  version: item.version,
                  kindId: item.kindId,
                  content: item.content,
                  updatedAt: item.updatedAt,
                  topicKey: item.topicKey,
                  scope: item.scope,
                  pinned: item.pinned,
                  aliases: item.aliases,
                  expiresAt: item.expiresAt,
                ),
            ],
            'match': parsed.query.isEmpty ? 'recent' : 'keyword',
          };
        case 'memory_forget':
          final target = MemoryAgentTools.validateForget(args);
          final item = await currentMemory(
            db,
            target.id,
            target.expectedVersion,
          );
          return {'content': item.content};
        case 'memory_update':
          final parsed = MemoryAgentTools.validateUpdate(args);
          final base = await currentMemory(
            db,
            parsed.id,
            parsed.expectedVersion,
          );
          final fields = parsed.fields;
          final proposed = await memory.remember(
            content: parsed.content ?? base.content,
            kindId: parsed.kindId ?? base.kindId,
            confidence: base.confidence,
            source: MemoryPersistSource.ai,
            reviewStatus: MemoryReviewStatus.pending,
            scope: fields.scope ?? base.scope,
            pinned: fields.pinned ?? base.pinned,
            aliases: fields.aliases ?? base.aliases,
            topicKey: args.containsKey('topic_key')
                ? fields.topicKey
                : base.topicKey,
            expiresAt: args.containsKey('expires_at')
                ? fields.expiresAt
                : base.expiresAt,
            occurredAt: parsed.hasOccurredAt
                ? parsed.occurredAt
                : base.occurredAt,
            entities: parsed.entities ?? base.entities,
            replaces: (id: base.id, expectedVersion: base.version),
            sourceMessageId: run.inputId,
            sourceSessionId: run.sessionId,
            expectedEpoch: run.memoryWriteEpoch,
          );
          return {
            ...MemoryAgentTools.writeResult(
              memoryId: proposed.memoryId,
              version: proposed.version,
              epoch: proposed.epoch,
            ),
            'status': 'pending',
            'replaces_id': base.id,
          };
        default:
          throw const AgentFailure(AgentFailureCode.invalid);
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

  /// Validate the complete selection before its first delete. Only the run
  /// that received the approval can continue at the newly committed epoch.
  Future<({Map<String, JsonObject> results, int? epoch, int count})>
  _forgetApproved(
    AgentRun run,
    List<JsonObject> calls,
    AgentApproval? approval,
  ) async {
    final targets = calls.where((c) => c['memory_intent'] != null).toList();
    final results = <String, JsonObject>{};
    final unchanged = (results: results, epoch: null, count: 0);
    if (targets.isEmpty) return unchanged;
    if (approval == null) throw const AgentFailure(AgentFailureCode.invalid);
    void abort(JsonObject error) {
      for (final call in targets) {
        results[call['tool_call_id']! as String] = error;
      }
    }

    if (approval.reject) {
      abort({'status': 'not_executed', 'reason': 'user_rejected'});
      return unchanged;
    }
    final memory = SqliteMemoryPersistence(db, clock: _clock);
    final epoch = await memory.agentWriteEpoch();
    if (epoch == null || epoch != run.memoryWriteEpoch) {
      abort(
        epoch == null
            ? MemoryAgentTools.pausedResult()
            : MemoryAgentTools.epochResult(),
      );
      return unchanged;
    }
    final verified = <String, MemoryVersionTarget>{};
    try {
      for (final call in targets) {
        final target = MemoryAgentTools.validateForget(
          call['memory_intent'] as JsonObject,
        );
        final current = await currentMemory(
          db,
          target.id,
          target.expectedVersion,
        );
        if (current.content !=
            ((call['before'] as Map)['data'] as Map)['title']) {
          throw const AgentFailure(AgentFailureCode.conflict);
        }
        verified[call['tool_call_id'] as String] = target;
      }
    } on MemoryPersistenceFailure catch (e) {
      abort(
        e.code == MemoryPersistenceFailureCode.notFound
            ? MemoryAgentTools.notFoundResult()
            : MemoryAgentTools.versionResult(),
      );
      return unchanged;
    }
    var nextEpoch = epoch;
    for (final entry in verified.entries) {
      final target = entry.value;
      await memory.delete(target.id, expectedVersion: target.expectedVersion);
      results[entry.key] = MemoryAgentTools.forgetResult(
        memoryId: target.id,
        epoch: ++nextEpoch,
      );
    }
    return (results: results, epoch: nextEpoch, count: verified.length);
  }
}
