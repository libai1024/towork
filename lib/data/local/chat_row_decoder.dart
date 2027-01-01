part of 'chat_persistence.dart';

typedef _DecodedRun = ({String payload, AgentRun run});

/// A watch emission repeats all rows, including unchanged completed runs.
/// Reuse immutable runs only when the full stored payload matches. Always
/// validate the joined metadata again. Keep at most 4 MiB of UTF-16 payload
/// from the last snapshot, ordered by the most recently active session.
class _ChatRowDecoder {
  Map<String, _DecodedRun> _previous = const {};

  LocalChatSnapshot decode(List<QueryRow> rows, {bool replaceCache = true}) {
    final next = <String, _DecodedRun>{};
    var remaining = 2 * 1024 * 1024;
    final conversations = <String, LocalConversation>{};
    final turns = <LocalChatTurn>[];
    final deletedInputs = <String>{};
    DateTime date(QueryRow row, String key) =>
        DateTime.fromMicrosecondsSinceEpoch(
          row.read<int>(key),
          isUtc: true,
        ).toLocal();
    for (final row in rows) {
      final sessionId = row.read<String>('session_id');
      // 单行损坏（payload 非法、一致性断裂）只跳过该轮，不让整个
      // 聊天加载失败——启动链路依赖 load()，整体失败会卡死聊天功能。
      try {
        conversations[sessionId] ??= LocalConversation(
          id: sessionId,
          title: row.read<String>('title'),
          revision: row.read<int>('revision'),
          createdAt: date(row, 'session_created'),
          updatedAt: date(row, 'updated_at'),
          deletedAt: row.readNullable<int>('deleted_at') == null
              ? null
              : date(row, 'deleted_at'),
        );
        final inputId = row.readNullable<String>('input_id');
        if (inputId == null) continue;
        if (conversations[sessionId]!.deletedAt != null) {
          deletedInputs.add(inputId);
          continue;
        }
        final payload = row.read<String>('run_payload');
        final cached = _previous[inputId];
        final run = cached != null && cached.payload == payload
            ? cached.run
            : AgentRun.fromJson(
                (jsonDecode(payload) as Map).cast<String, Object?>(),
              );
        if (run.inputId != inputId || run.sessionId != sessionId) {
          throw const AgentFailure(AgentFailureCode.storage);
        }
        final start = row.read<int>('history_start');
        if (start < 0 ||
            start >= run.history.length ||
            run.history[start]['role'] != 'user' ||
            run.history[start]['content'] != row.read<String>('content')) {
          throw const AgentFailure(AgentFailureCode.storage);
        }
        turns.add(
          LocalChatTurn(
            inputId: run.inputId,
            sessionId: sessionId,
            content: row.read<String>('content'),
            position: row.read<int>('position'),
            historyStart: start,
            createdAt: date(row, 'input_created'),
            agentEnabled: row.read<int>('agent_enabled') == 1,
            run: run,
            undoneAt: row.readNullable<int>('undone_at') == null
                ? null
                : date(row, 'undone_at'),
          ),
        );
        if (replaceCache && payload.length <= remaining) {
          next[inputId] = (payload: payload, run: run);
          remaining -= payload.length;
        }
      } catch (_) {
        // Keep other conversations readable even if one row is damaged.
        continue;
      }
    }
    if (replaceCache) _previous = next;
    return LocalChatSnapshot(
      conversations.values,
      turns,
      deletedInputIds: deletedInputs,
    );
  }
}
