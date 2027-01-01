import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/chat/chat_view_model.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/core/agent/agent_table_results.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/data/services/mock_chat_service.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/chat/chat_question.dart';
import 'package:towork/domain/chat/local_chat.dart';
import 'package:towork/domain/chat/todo_panel.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/features/chat/chat_page.dart';
import 'package:towork/features/chat/widgets/chat_messages.dart';
import 'package:towork/features/chat/widgets/chat_thread.dart';
import 'package:towork/features/chat/widgets/ai_todo_panel.dart';
import 'package:towork/theme/app_theme.dart';

import '../../support/free/fake_model_gateway.dart';

class _Generation extends ChatViewModel {
  _Generation(ChatStore chats, TodoStore todos)
    : super(
        chats: chats,
        todos: todos,
        gateway: MockChatService(),
        currentSession: () => 'session',
        selectSession: (_) {},
      );
  final undone = <String>[];
  final decisions = <AgentApproval>[];
  final continuations = <ResumeModelSelection?>[];
  @override
  Future<void> resumeRun(
    String id, {
    AgentApproval? approval,
    bool retry = false,
    ResumeModelSelection? selection,
  }) async {
    if (approval == null) {
      continuations.add(selection);
    } else {
      decisions.add(approval);
    }
  }

  void publish(ChatGenerationState value) => state = value;
  @override
  Future<void> undoRun(String id) async => undone.add(id);
}

void main() {
  late AppDatabase db;
  late LocalChatRuntime runtime;
  late TodoRepository todos;
  late _Generation generation;
  late ProviderContainer container;
  late ScrollController scroll;
  final now = DateTime(2026, 11, 17);

  LocalChatTurn turn(
    AgentRun run, {
    DateTime? undoneAt,
    int position = 0,
    List<ChatTableChange> changes = const [],
    String? inputId,
  }) => LocalChatTurn(
    inputId: inputId ?? 'input-${run.id}',
    sessionId: 'session',
    content: '整理一下',
    position: position,
    historyStart: 0,
    createdAt: now,
    agentEnabled: true,
    run: run,
    undoneAt: undoneAt,
    tableChanges: changes,
    createdTodoIds: run.receipts.isEmpty || changes.isNotEmpty
        ? []
        : ['todo-1', 'todo-2'],
  );

  AgentRun run({
    AgentRunStatus status = AgentRunStatus.succeeded,
    bool writes = true,
    String id = 'run',
    int panelCount = 0,
    List<JsonObject> choices = const [],
  }) => AgentRun(
    id: id,
    sessionId: 'session',
    inputId: 'input-$id',
    profile: ModelProfile(model: 'fixture', product: ProviderKind.moonshot),
    history: [
      {'role': 'user', 'content': '整理一下'},
      {'role': 'assistant', 'content': '先整理资料。'},
      {'role': 'tool', 'content': '{}', 'tool_call_id': 'query'},
      for (var i = 0; i < panelCount; i++) ...[
        {
          'role': 'assistant',
          'tool_calls': [
            {
              'id': 'panel-$i',
              'type': 'function',
              'function': {'name': 'show_todo_list', 'arguments': '{}'},
            },
          ],
        },
        {
          'role': 'tool',
          'tool_call_id': 'panel-$i',
          'content': jsonEncode({
            'ui': TodoPanel(
              title: '清单 $i',
              asOfLocal: '2026-11-17T09:00+08:00',
              overview: false,
              sections: [
                TodoPanelSection(
                  title: '清单 $i',
                  todoIds: ['todo-${i + 1}'],
                  matchedCount: 1,
                ),
              ],
            ).toJson(),
          }),
        },
      ],
      {'role': 'assistant', 'content': '两件事都已记下。'},
    ],
    status: status,
    approvalChoices: choices,
    receipts: writes ? ['op-1'] : [],
    failureCode: status == AgentRunStatus.failed ? 'model_network' : null,
  );

  void project(List<LocalChatTurn> turns) => runtime.projection.accept(
    LocalChatSnapshot([
      LocalConversation(
        id: 'session',
        title: '测试会话',
        revision: 1,
        createdAt: now,
        updatedAt: now,
      ),
    ], turns),
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    final settings = ModelSettingsService(
      db,
      FakeKeyVault(),
      FakeKimiGateway(),
    );
    runtime = LocalChatRuntime(
      db,
      settings,
      LocalChatSnapshot([], []),
      await db.readConfiguration(),
    );
    todos = TodoRepository(
      initial: [
        for (var i = 1; i <= 2; i++)
          Todo(id: 'todo-$i', title: '项目事项 $i', createdAt: now),
      ],
    );
    generation = _Generation(runtime.projection, todos);
    container = ProviderContainer(
      overrides: [
        localChatRuntimeProvider.overrideWith((ref) => runtime),
        todoListProvider.overrideWith((ref) => todos),
        chatViewModelProvider.overrideWith((ref) => generation),
      ],
    );
    scroll = ScrollController();
  });
  tearDown(() async {
    AppToast.dismiss();
    container.dispose();
    scroll.dispose();
    await runtime.dispose();
    await db.close();
  });

  Future<void> mount(
    WidgetTester tester, {
    bool dark = false,
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: dark ? AppTheme.dark : AppTheme.light,
          home: MediaQuery(
            data: MediaQueryData(
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: Scaffold(
              body: ChatThread(sessionId: 'session', controller: scroll),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 16));
  }

  AgentRun pending({
    int revision = 1,
    int round = 1,
    List<String> ids = const ['a', 'b', 'c'],
  }) {
    var initial = run(
      status: AgentRunStatus.awaitingConfirmation,
      writes: false,
    );
    for (var i = 0; i < revision; i++) {
      initial = initial.next(
        AgentRunStatus.awaitingConfirmation,
        round: round,
        proposal: {
          'id': 'proposal-$revision',
          'digest': 'digest-$revision',
          'calls': [
            for (final id in ids)
              {
                'tool_call_id': id,
                'operation': 'create',
                'name': 'todo_create',
                'intent_patch': {'title': '任务 $id'},
                'after': {'title': '任务 $id'},
                'mutation': {'entity_id': 'todo-$id'},
              },
          ],
        },
      );
    }
    return initial;
  }

  testWidgets('只能重选尚未写入的最后一个回答，重选后可以改为都不是', (tester) async {
    container.read(currentSessionIdProvider.notifier).state = 'session';
    final question = turn(
      AgentRun(
        id: 'pick',
        sessionId: 'session',
        inputId: 'input-pick',
        profile: ModelProfile(model: 'test'),
        status: AgentRunStatus.succeeded,
        history: [
          {'role': 'user', 'content': '完成一个项目'},
          {
            'role': 'assistant',
            'tool_calls': [
              {
                'id': 'choices',
                'type': 'function',
                'function': {'name': 'show_record_choices', 'arguments': '{}'},
              },
            ],
          },
          {
            'role': 'tool',
            'tool_call_id': 'choices',
            'content': jsonEncode({
              'ui': ChatQuestion(
                question: '选哪个项目？',
                records: true,
                options: ['todo-1', 'todo-2'],
              ).toJson(),
            }),
          },
        ],
      ),
    );
    final answerId = ChatQuestion.answerInputId(
      question.messages.singleWhere((m) => m.question != null).id,
    );
    for (final (status, writes, linked, canChoose) in [
      (AgentRunStatus.failed, false, true, true),
      (AgentRunStatus.cancelled, false, true, true),
      (AgentRunStatus.succeeded, false, true, true),
      (AgentRunStatus.succeeded, true, true, false),
      (AgentRunStatus.succeeded, false, false, false),
    ]) {
      project([
        question,
        turn(
          run(status: status, writes: writes),
          position: 1,
          inputId: linked ? answerId : null,
        ),
      ]);
      await mount(tester);
      expect(
        find.text('重选'),
        canChoose ? findsOneWidget : findsNothing,
        reason: '$status writes=$writes linked=$linked',
      );
      if (canChoose) {
        await tester.tap(find.text('重选'));
        await tester.pumpAndSettle();
        expect(find.text('都不是'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('record-choice-todo-2')),
          findsOneWidget,
        );
      }
      await unmount(tester);
    }
  });

  testWidgets('刷新、离开再回来均保留已取消的勾选，确认绑定最新预览和确切子集', (tester) async {
    project([turn(pending())]);
    await mount(tester);
    final second = find.byKey(const ValueKey('agent-select-b'));
    await tester.tap(second);
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(second).value, isFalse);
    final refreshed = pending(revision: 2, ids: ['b', 'c', 'a']);
    project([turn(refreshed)]);
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(second).value, isFalse);
    await unmount(tester);
    await mount(tester);
    expect(tester.widget<Checkbox>(second).value, isFalse);
    expect(find.text('确认 2 项'), findsOneWidget);
    expect(find.text('拒绝 2 项'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agent-approve')));
    await tester.pumpAndSettle();
    final decision = generation.decisions.single;
    expect(decision.runRevision, refreshed.revision);
    expect(decision.digest, 'digest-2');
    expect(decision.selectedToolCallIds, unorderedEquals(['a', 'c']));
    expect(decision.reject, isFalse);
    project([turn(pending(revision: 3, round: 2))]);
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(second).value, isTrue);
    await unmount(tester);
  });

  testWidgets('取消全选不会授权任何修改，可重新全选或明确拒绝全部', (tester) async {
    project([turn(pending())]);
    await mount(tester);
    final more = find.byKey(const ValueKey('agent-approval-more'));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(more);
    await tap(find.text('取消全选'));
    expect(find.byKey(const ValueKey('agent-approve')), findsNothing);
    expect(find.byKey(const ValueKey('agent-reject')), findsNothing);
    expect(generation.decisions, isEmpty);
    await tap(find.byKey(const ValueKey('agent-select-all')));
    expect(find.text('确认 3 项'), findsOneWidget);
    await tap(find.byKey(const ValueKey('agent-select-b')));
    await tap(more);
    await tap(find.text('拒绝全部 3 项'));
    expect(generation.decisions.single.reject, isTrue);
    expect(
      generation.decisions.single.selectedToolCallIds,
      unorderedEquals(['a', 'b', 'c']),
    );
    await unmount(tester);
  });

  testWidgets('multiple interactive panels share one terminal action row', (
    tester,
  ) async {
    project([turn(run(writes: false, panelCount: 2))]);
    await mount(tester);
    expect(find.byType(AiTodoPanel), findsNWidgets(2));
    expect(find.byTooltip('复制回复'), findsOneWidget);
    expect(find.byTooltip('撤销本次全部修改'), findsNothing);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('display panels replace overlapping receipt cards in one run', (
    tester,
  ) async {
    project([turn(run(panelCount: 1))]);
    await mount(tester);
    expect(find.byType(AiTodoPanel), findsOneWidget);
    expect(find.byType(AiTodoCard), findsOneWidget);
    expect(find.text('项目事项 1'), findsOneWidget);
    expect(find.text('项目事项 2'), findsOneWidget);
    expect(find.byTooltip('复制回复'), findsOneWidget);
    expect(find.byTooltip('撤销本次全部修改'), findsOneWidget);
    await unmount(tester);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'multi-round reply has one copy and undo after all cards, dark=$dark',
      (tester) async {
        project([turn(run())]);
        final clipboard = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboard.add((call.arguments as Map)['text'] as String);
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        await mount(tester, dark: dark);
        expect(find.byType(AiTextMessage), findsNWidgets(2));
        expect(find.byType(AiTodoCard), findsNWidgets(2));
        final copy = find.byTooltip('复制回复');
        final undo = find.byTooltip('撤销本次全部修改');
        expect(copy, findsOneWidget);
        expect(undo, findsOneWidget);
        expect(find.text('撤销'), findsNothing);
        expect(find.text('已提交 1 批操作'), findsNothing);
        expect(
          tester.getTopLeft(copy).dy,
          greaterThan(tester.getBottomLeft(find.byType(AiTodoCard).last).dy),
        );
        expect(tester.getSize(copy), const Size(48, 48));
        await tester.tap(copy);
        await tester.pumpAndSettle();
        expect(clipboard, ['先整理资料。\n\n两件事都已记下。']);
        await tester.tap(undo);
        await tester.pumpAndSettle();
        expect(generation.undone, ['run']);
        expect(tester.takeException(), isNull);
        await unmount(tester);
      },
    );
  }

  testWidgets('重试准备期间显示思考，持久层仍在排队也要显示增量', (tester) async {
    final queued = run(status: AgentRunStatus.queued, writes: false);
    project([turn(queued)]);
    generation.publish(
      const ChatGenerationState(
        isGenerating: true,
        sessionId: 'session',
        runId: 'run',
      ),
    );
    await mount(tester);
    expect(find.byType(TypingDots), findsOneWidget);
    generation.publish(
      const ChatGenerationState(
        isGenerating: true,
        sessionId: 'session',
        runId: 'run',
        messageId: 'stream_run',
        streamingText: '排队后的第一句',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TypingDots), findsNothing);
    expect(find.text('排队后的第一句', findRichText: true), findsOneWidget);
    expect(find.byTooltip('复制回复'), findsNothing);
    project([turn(queued.next(AgentRunStatus.generating))]);
    await tester.pumpAndSettle();
    expect(find.text('排队后的第一句', findRichText: true), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('首个持久快照之前，仅在本会话展示实时回复', (tester) async {
    project([]);
    void publish(String session) => generation.publish(
      ChatGenerationState(
        isGenerating: true,
        sessionId: session,
        runId: 'run',
        messageId: 'stream_run',
        streamingText: '投影刷新之前',
      ),
    );
    publish('elsewhere');
    await mount(tester);
    expect(find.text('投影刷新之前', findRichText: true), findsNothing);
    publish('session');
    await tester.pumpAndSettle();
    expect(find.text('投影刷新之前', findRichText: true), findsOneWidget);
    project([turn(run(status: AgentRunStatus.cancelled, writes: false))]);
    await tester.pumpAndSettle();
    expect(find.text('投影刷新之前', findRichText: true), findsNothing);
    await unmount(tester);
  });

  testWidgets('重试只覆盖旧的错误状态，新失败或删除会立刻清掉迟到的文字', (tester) async {
    final old = run(status: AgentRunStatus.failed, writes: false);
    project([turn(old)]);
    void publish(int revision) => generation.publish(
      ChatGenerationState(
        isGenerating: true,
        sessionId: 'session',
        runId: 'run',
        inputId: 'input-run',
        baseRevision: revision,
        messageId: 'stream_run',
        streamingText: '重新尝试的内容',
      ),
    );
    final text = find.text('重新尝试的内容', findRichText: true);
    publish(old.revision);
    await mount(tester);
    expect(text, findsOneWidget);
    final failed = old.next(
      AgentRunStatus.failed,
      failureCode: 'model_network',
    );
    project([turn(failed)]);
    await tester.pumpAndSettle();
    expect(text, findsNothing);
    publish(failed.revision);
    await tester.pumpAndSettle();
    expect(text, findsOneWidget);
    runtime.projection.accept(
      LocalChatSnapshot([], [], deletedInputIds: {'input-run'}),
    );
    await tester.pumpAndSettle();
    expect(text, findsNothing);
    await unmount(tester);
  });

  testWidgets(
    'streaming hides footer until persisted, historical reply remains independent',
    (tester) async {
      final current = run(status: AgentRunStatus.generating, writes: false);
      project([
        turn(run(id: 'history', writes: false)),
        turn(current, position: 1),
      ]);
      generation.publish(
        const ChatGenerationState(
          isGenerating: true,
          sessionId: 'session',
          runId: 'run',
          messageId: 'stream_run',
          streamingText: '正在继续整理',
        ),
      );
      await mount(tester);
      expect(find.byTooltip('复制回复'), findsOneWidget, reason: '历史轮仍可复制');
      expect(find.text('正在继续整理', findRichText: true), findsOneWidget);
      final firstUser = tester.widget<UserBubble>(
        find.byType(UserBubble).first,
      );
      void stream(String content) {
        generation.publish(
          ChatGenerationState(
            isGenerating: true,
            sessionId: 'session',
            runId: 'run',
            messageId: 'stream_run',
            streamingText: content,
          ),
        );
      }

      for (var i = 1; i <= 12; i++) {
        stream('实时内容 $i');
        await tester.pump();
        expect(find.text('实时内容 $i', findRichText: true), findsOneWidget);
        expect(
          tester.widget<UserBubble>(find.byType(UserBubble).first),
          same(firstUser),
          reason: '文字增量不应重建历史消息',
        );
      }
      stream('流式长回复内容' * 180);
      await tester.pumpAndSettle();
      expect(scroll.position.extentAfter, lessThan(1));
      await tester.drag(find.byType(ListView).first, const Offset(0, 140));
      await tester.pumpAndSettle();
      final paused = scroll.offset;
      stream('流式长回复内容' * 280);
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(paused, 1));
      stream('正在继续整理');
      await tester.pumpAndSettle();
      project([turn(current.next(AgentRunStatus.succeeded), position: 1)]);
      await tester.pumpAndSettle();
      expect(find.text('正在继续整理', findRichText: true), findsNothing);
      generation.publish(const ChatGenerationState());
      await tester.pumpAndSettle();
      expect(find.byTooltip('复制回复'), findsNWidgets(2), reason: '每轮一个');
      expect(find.text('回复已保存'), findsNothing);
      await unmount(tester);
    },
  );

  for (final status in [
    AgentRunStatus.cancelled,
    AgentRunStatus.failed,
    AgentRunStatus.interrupted,
  ]) {
    testWidgets('$status retains recovery and one footer', (tester) async {
      project([turn(run(status: status))]);
      await mount(tester, scale: 1.5);
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.byTooltip('复制回复'), findsOneWidget);
      if (status == AgentRunStatus.failed) {
        expect(find.text('重试'), findsOneWidget);
      }
      if (status == AgentRunStatus.interrupted) {
        expect(find.text('继续处理'), findsOneWidget);
      }
      if (status == AgentRunStatus.cancelled) {
        expect(find.text('已停止本次请求'), findsOneWidget);
        final undo = find.byTooltip('撤销本次全部修改');
        expect(undo, findsOneWidget);
        await tester.tap(undo);
        await tester.pumpAndSettle();
        expect(generation.undone, ['run']);
      }
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  }

  testWidgets(
    'another engine generating keeps processing feedback without actions',
    (tester) async {
      project([turn(run(status: AgentRunStatus.generating))]);
      await mount(tester);
      expect(find.text('正在处理'), findsOneWidget);
      expect(find.byTooltip('复制回复'), findsNothing);
      expect(find.byTooltip('撤销本次全部修改'), findsNothing);
      expect(find.byType(AiTodoCard), findsNWidgets(2));
      await unmount(tester);
    },
  );

  testWidgets('主窗口只显示后台生成提示，允许编辑但不会重复发送，结束后恢复按钮', (tester) async {
    final active = run(status: AgentRunStatus.generating, writes: false);
    project([turn(active)]);
    container.read(currentSessionIdProvider.notifier).state = 'session';
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light, home: const ChatPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byTooltip('停止生成'), findsNothing);
    expect(find.byTooltip('后台生成中'), findsOneWidget);
    final editor = find.byKey(const ValueKey('chat-text-input'));
    await tester.enterText(editor, '继续输入');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    expect(find.byTooltip('发送消息'), findsNothing);
    expect(tester.widget<TextField>(editor).controller!.text, '继续输入');
    expect(generation.snapshot.isGenerating, isFalse);
    project([turn(active.next(AgentRunStatus.succeeded))]);
    await tester.pumpAndSettle();
    expect(find.byTooltip('后台生成中'), findsNothing);
    expect(find.byTooltip('发送消息'), findsOneWidget);
    expect(tester.widget<TextField>(editor).controller!.text, '继续输入');
    await unmount(tester);
  });

  testWidgets('中断后模型已更换，按钮明确说明连接并校验用户看到的版本', (tester) async {
    final current = run(status: AgentRunStatus.interrupted, writes: false);
    project([turn(current)]);
    final settings = runtime.settings;
    final first = await settings.save(
      profile: ModelProfile(
        model: 'kimi-for-coding',
        product: ProviderKind.kimiCode,
      ),
      expectedVersion: 0,
      newKey: 'old-fixture',
    );
    final second = await settings.save(
      profile: ModelProfile(
        model: 'deepseek-flash',
        product: ProviderKind.deepseek,
      ),
      expectedVersion: first.configuration.version,
      newKey: 'new-fixture',
    );
    await container.read(liveChatConfigurationProvider.future);
    await mount(tester, scale: 1.5);
    final action = find.text('用当前模型继续');
    expect(action, findsOneWidget);
    expect(generation.continuations, isEmpty);
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(generation.continuations.single, (
      runRevision: current.revision,
      modelVersion: second.configuration.version,
      automatic: false,
    ));
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('真正耗尽响应轮次时不会提示重试或显示失效按钮', (tester) async {
    final exhausted = run(status: AgentRunStatus.failed, writes: false).next(
      AgentRunStatus.failed,
      failureCode: 'model_network',
      round: 9,
      usage: [
        for (var i = 1; i <= 8; i++) {'round': i, 'usage': null},
      ],
    );
    project([turn(exhausted)]);
    await mount(tester);
    expect(find.text('重试'), findsNothing);
    expect(find.textContaining('可以重试'), findsNothing);
    expect(find.textContaining('上限'), findsAtLeastNWidgets(1));
    await unmount(tester);
  });

  testWidgets('表格已写入且另一项被拒绝，撤销后移除入口并保留真实决策', (tester) async {
    const changes = <ChatTableChange>[
      (tableId: 'missing', rowId: 'r', created: true, deleted: false),
    ];
    final committed = run(
      choices: const [
        {
          'operation': 'create',
          'table': '采购',
          'rejected': false,
          'title': '42.00',
          'title_type': 'money',
          'title_unit': '元',
          'title_label': '价格',
        },
        {
          'operation': 'create',
          'table': '采购',
          'rejected': true,
          'id': 'internal_hash',
        },
      ],
    );
    project([turn(committed, changes: changes)]);
    await mount(tester, scale: 1.5);
    expect(find.byType(AgentTableResults), findsOneWidget);
    expect(find.text('数据表不存在或已归档'), findsOneWidget);
    expect(find.textContaining('internal_hash'), findsNothing);
    expect(find.textContaining('价格（元）：42.00'), findsOneWidget);
    expect(find.textContaining('已拒绝'), findsOneWidget);
    expect(find.byTooltip('撤销本次全部修改'), findsOneWidget);
    project([turn(committed, changes: changes, undoneAt: now)]);
    await tester.pumpAndSettle();
    expect(find.byType(AgentTableResults), findsNothing);
    expect(find.textContaining('已确认'), findsNothing);
    expect(find.textContaining('已拒绝'), findsOneWidget);
    expect(find.byTooltip('撤销本次全部修改'), findsNothing);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('undo removes result cards and keeps one readable footer', (
    tester,
  ) async {
    project([
      turn(
        run(
          choices: const [
            {'rejected': false, 'operation': 'create', 'title': '机柜导轨'},
            {'rejected': true, 'operation': 'create', 'title': '测试治具'},
            {'skipped': true, 'operation': 'edit', 'title': '旧记录'},
          ],
        ),
        undoneAt: now,
      ),
    ]);
    await mount(tester);
    expect(find.byType(AiTodoCard), findsNothing);
    expect(find.byTooltip('复制回复'), findsOneWidget);
    expect(find.byTooltip('撤销本次全部修改'), findsNothing);
    expect(find.text('已撤销本次修改'), findsOneWidget);
    expect(find.text('已撤销 新增 机柜导轨'), findsOneWidget);
    expect(find.text('已拒绝 新增 测试治具'), findsOneWidget);
    expect(find.textContaining('已跳过'), findsOneWidget);
    expect(find.textContaining('已确认'), findsNothing);
    await unmount(tester);
  });
}
