import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/chat/local_chat.dart';

void main() {
  final now = DateTime(2026, 12, 28);
  LocalConversation conversation(
    String id, {
    int revision = 1,
    bool deleted = false,
  }) => LocalConversation(
    id: id,
    title: '会话$id',
    revision: revision,
    createdAt: now,
    updatedAt: now,
    deletedAt: deleted ? now : null,
  );
  LocalChatTurn turn(
    String id,
    int index, {
    AgentRun? run,
    bool undone = false,
  }) {
    final input = '${id}_$index';
    return LocalChatTurn(
      inputId: input,
      sessionId: id,
      content: '第$index条',
      position: index,
      historyStart: 0,
      createdAt: now,
      agentEnabled: true,
      undoneAt: undone ? now : null,
      run:
          run ??
          AgentRun(
            id: 'r_$input',
            sessionId: id,
            inputId: input,
            profile: ModelProfile(model: 'fixture'),
            history: [
              {'role': 'user', 'content': '第$index条'},
            ],
          ),
    );
  }

  test('projection keeps immutable rows, merges partial updates and clears deleted lookups', () {
    final projection = LocalChatProjection();
    addTearDown(projection.dispose);
    final a0 = turn('a', 0);
    final a1 = turn('a', 1);
    final b0 = turn('b', 0);
    final first = LocalChatSnapshot(
      [conversation('a'), conversation('b')],
      [a1, b0, a0],
    );
    projection.accept(first);
    final earlier = projection.messagesOf('a');
    expect(earlier.first.id, a0.inputId);
    expect(projection.messagesOf('a'), same(earlier));
    expect(earlier.clear, throwsUnsupportedError);
    expect(projection.messageById('a_0'), same(earlier.first));
    final finished = a1.run.next(
      AgentRunStatus.succeeded,
      history: [
        ...a1.run.history,
        {'role': 'assistant', 'content': '已处理'},
      ],
    );
    projection.accept(
      LocalChatSnapshot([], [turn('a', 1, run: finished, undone: true)]),
    );
    projection.accept(first);
    expect(projection.messageById('reply_r_a_1_1')?.content, '已处理');
    expect(projection.turn('r_a_1')?.undoneAt, now);
    expect(projection.sessionById('a')?.lastMessagePreview, '已处理');
    expect(earlier.map((m) => m.content), isNot(contains('已处理')));
    expect(projection.messagesOf('b').first.id, b0.inputId);
    projection.accept(
      LocalChatSnapshot([conversation('a', revision: 2, deleted: true)], []),
    );
    projection.accept(first);
    expect(projection.messageById('a_0'), isNull);
    expect(projection.sessionById('a'), isNull);
    expect(projection.messagesOf('a'), isEmpty);
    expect(projection.conversation('a')?.deletedAt, now);
    expect(projection.snapshot.single.id, 'b');
    expect(projection.turn(a0.run.id), isNull);
    expect(projection.turnForInput(a1.inputId), isNull);
    expect(projection.lastTurn('a'), isNull);
    expect(projection.data.turns.single.inputId, b0.inputId);
    expect(projection.turnForInput(b0.inputId), same(b0));
  });
}
