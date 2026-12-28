import '../agent/tools/question_tool.dart';

import 'dart:async';

import '../l10n/strings.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../agent/agent_runner.dart';
import '../data/local/agent_run_store.dart';
import '../data/local/attachment_store.dart';
import '../data/local/agent_tool_executor.dart';
import '../data/local/app_database.dart';
import '../data/local/chat_persistence.dart';
import '../data/local/model_account_store.dart';
import '../domain/ai/agent_run.dart';
import '../domain/ai/context_window.dart';
import '../domain/ai/model_gateway.dart';
import '../domain/ai/model_transmission.dart';
import '../domain/attachments/image_tool_scope.dart';
import '../domain/chat/local_chat.dart';
import '../domain/models/chat.dart';
import '../domain/repositories/chat_store.dart';
import '../domain/settings/model_account_service.dart';
import '../domain/settings/model_settings.dart';
import '../domain/settings/model_settings_service.dart';

final localChatRuntimeProvider = StateProvider<LocalChatRuntime?>(
  (ref) => null,
);
final liveChatConfigurationProvider = StreamProvider<ModelConfiguration>((ref) {
  final runtime = ref.watch(localChatRuntimeProvider);
  return runtime?.configurations ?? const Stream.empty();
});

class LocalChatProjection extends ChatStore {
  LocalChatProjection() : super([]);
  LocalChatSnapshot data = LocalChatSnapshot([], []);
  final _messages = <String, List<ChatMessage>>{};
  final _sessions = <String, ChatSession>{};
  final _messageIndex = <String, ChatMessage>{};
  final _runs = <String, LocalChatTurn>{};
  final _lastTurn = <String, LocalChatTurn>{};
  final _conversations = <String, LocalConversation>{};
  final _turns = <String, LocalChatTurn>{};

  @override
  List<ChatMessage> messagesOf(String sessionId) =>
      _messages[sessionId] ?? const [];
  @override
  ChatSession? sessionById(String? id) => _sessions[id];
  @override
  ChatMessage? messageById(String? id) => _messageIndex[id];
  LocalChatTurn? turn(String runId) => _runs[runId];
  LocalChatTurn? turnForInput(String? inputId) => _turns[inputId];
  LocalChatTurn? lastTurn(String? sessionId) => _lastTurn[sessionId];
  LocalConversation? conversation(String id) => _conversations[id];

  void accept(LocalChatSnapshot value) {
    if (!mounted) return;
    final dirty = <String>{};
    for (final s in value.conversations) {
      final old = _conversations[s.id];
      if (old == null ||
          old.revision < s.revision ||
          (old.revision == s.revision && old.deletedAt == null)) {
        _conversations[s.id] = s;
      }
    }
    final removed = {...data.deletedInputIds, ...value.deletedInputIds};
    bool hidden(LocalChatTurn turn) {
      if (_conversations[turn.sessionId]?.deletedAt != null) {
        removed.add(turn.inputId);
      }
      return removed.contains(turn.inputId);
    }

    // An older watch snapshot can arrive after the deletion was committed.
    _turns.removeWhere((_, turn) => hidden(turn));
    for (final t in value.turns) {
      if (hidden(t)) continue;
      final old = _turns[t.inputId];
      if (old == null ||
          t.run.revision > old.run.revision ||
          (t.run.revision == old.run.revision &&
              (old.undoneAt == null || t.undoneAt != null))) {
        _turns[t.inputId] = t;
        // Undo and result receipts update the controls, not the projected
        // message text. The UI still receives a fresh list of sessions.
        if (old == null ||
            !identical(old.run, t.run) ||
            old.sessionId != t.sessionId ||
            old.content != t.content ||
            old.historyStart != t.historyStart ||
            old.position != t.position ||
            old.createdAt != t.createdAt) {
          dirty.add(t.sessionId);
          if (old != null) dirty.add(old.sessionId);
        }
      }
    }
    data = LocalChatSnapshot(
      _conversations.values,
      _turns.values,
      deletedInputIds: removed,
    );
    final grouped = <String, List<LocalChatTurn>>{};
    _runs.clear();
    _lastTurn.clear();
    for (final turn in _turns.values) {
      (grouped[turn.sessionId] ??= []).add(turn);
      _runs[turn.run.id] = turn;
    }
    _sessions.clear();
    _messageIndex.clear();
    for (final s in _conversations.values) {
      if (s.deletedAt != null) {
        _messages.remove(s.id);
        continue;
      }
      final ordered = grouped[s.id] ?? [];
      ordered.sort((a, b) => a.position.compareTo(b.position));
      if (ordered.isNotEmpty) _lastTurn[s.id] = ordered.last;
      if (dirty.contains(s.id) || !_messages.containsKey(s.id)) {
        _messages[s.id] = List.unmodifiable(ordered.expand((t) => t.messages));
      }
      final messages = _messages[s.id]!;
      for (final message in messages) {
        _messageIndex[message.id] = message;
      }
      _sessions[s.id] = ChatSession(
        id: s.id,
        title: s.title,
        createdAt: s.createdAt,
        updatedAt: s.updatedAt,
        modelId: ordered.lastOrNull?.run.profile.model ?? '',
        lastMessagePreview:
            messages.reversed
                .where((m) => m.type == ChatMessageType.text)
                .firstOrNull
                ?.content ??
            '',
      );
    }
    state = _sessions.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  Never _readonly() => throw StateError('Use awaited chat commands');
  @override
  ChatSession createSession() => _readonly();
  @override
  void appendMessage(ChatMessage message) => _readonly();
  @override
  void insertMessageAt(int index, ChatMessage message) => _readonly();
  @override
  void updateMessage(ChatMessage message) => _readonly();
  @override
  void removeMessage(String sessionId, String messageId) => _readonly();
  @override
  String nextMessageId() => _readonly();
  @override
  void renameSession(String id, String title) => _readonly();
}

class LocalChatRuntime {
  LocalChatRuntime(
    this.db,
    this.settings,
    LocalChatSnapshot initial,
    this.initialConfiguration, {
    this.attachments,
    ModelAccountService? accounts,
  }) : persistence = ChatPersistence(
         db,
         replyLanguage: () => strings.localeName,
       ),
       runs = SqliteAgentRunStore(db),
       accounts =
           accounts ??
           ModelAccountService(settings, SqliteModelAccountStore(db)) {
    projection.accept(initial);
    _subscription = persistence.watch().listen(
      (value) {
        readError = null;
        projection.accept(value);
      },
      onError: (Object error) {
        readError = error;
        projection.accept(projection.data);
      },
    );
  }
  final AppDatabase db;
  final ModelSettingsService settings;

  /// 多账户与路由。测试可注入带额度网关的实现。
  final ModelAccountService accounts;
  final ModelConfiguration initialConfiguration;
  final Future<AttachmentStore> Function()? attachments;
  final ChatPersistence persistence;
  final SqliteAgentRunStore runs;
  final projection = LocalChatProjection();
  StreamSubscription<LocalChatSnapshot>? _subscription;
  Object? readError;
  bool _disposed = false;
  Stream<ModelConfiguration> get configurations => db
      .select(db.providerConfigurations)
      .watch()
      .asyncMap((_) => db.readConfiguration());
  Future<void> refresh() async {
    try {
      final snapshot = await persistence.load();
      if (!_disposed) {
        readError = null;
        projection.accept(snapshot);
      }
    } catch (error) {
      if (!_disposed) {
        readError = error;
        projection.accept(projection.data);
      }
      rethrow;
    }
  }

  AgentRunner runner(
    bool agentEnabled, {
    bool? automatic,
    void Function(int)? onRoundStart,
  }) {
    final executor = SqliteAgentToolExecutor(
      db,
      requireCurrentConfiguration: true,
    );
    return AgentRunner(
      gateway: _ConfiguredGateway(this, automatic),
      store: runs,
      tools: agentEnabled ? executor : _ChatOnlyTools(executor),
      // 参数写错或版本过期时让模型自己改两次，而不是让用户重说。
      maxCorrections: agentEnabled ? 2 : 0,
      onRoundStart: onRoundStart,
    );
  }

  /// 把失败的运行改绑到给定配置，供「换模型重试」与自动换用使用。
  Future<AgentRun> rebind(AgentRun run, ModelProfile profile) =>
      runs.rebind(run.id, expectedRevision: run.revision, profile: profile);

  Future<AgentRun> refreshProposal(
    String id, {
    required int expectedRevision,
  }) =>
      SqliteAgentToolExecutor(db)
          .refreshProposal(id, expectedRevision: expectedRevision);

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _subscription?.cancel();
  }
}

class _ConfiguredGateway implements ModelGateway {
  const _ConfiguredGateway(this.runtime, this.automatic);
  final LocalChatRuntime runtime;
  final bool? automatic;

  Future<void> _validate(ModelProfile profile) =>
      runtime.db.transaction(() async {
        final config = await runtime.db.readConfiguration();
        if (config.version != profile.revision ||
            config.credentialRef == null ||
            config.profile.model != profile.model ||
            config.profile.product != profile.product ||
            config.profile.region != profile.region ||
            config.profile.baseUrl != profile.baseUrl ||
            config.profile.disableThinking != profile.disableThinking ||
            (automatic != null &&
                !await SqliteModelAccountStore(runtime.db)
                    .allowsRouting(automatic!))) {
          throw const ModelFailure(ModelFailureCode.configuration);
        }
      });

  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    var outgoing = request;
    if (ContextWindow.hasImages(request.messages) ||
        ImageToolScope.isClarification(request.messages)) {
      final attachments = runtime.attachments;
      if (attachments == null) {
        throw const ModelFailure(ModelFailureCode.configuration);
      }
      outgoing = await prepareModelTransmission(cancellation, () async {
        final store = await attachments();
        return store.hydrate(request, cancellation: cancellation);
      });
    }
    // Never keep a database transaction open during file I/O or consent.
    Future<void> validate() => _validate(request.profile);
    await prepareModelTransmission(cancellation, validate);
    cancellation?.checkCancelled();
    final gateway = runtime.settings.gateway;
    if (gateway is DeferredModelGateway) {
      yield* gateway.stream(
        outgoing,
        apiKey: apiKey,
        cancellation: cancellation,
        beforeSend: validate,
      );
    } else {
      yield* gateway.stream(
        outgoing,
        apiKey: apiKey,
        cancellation: cancellation,
      );
    }
  }
}

/// Chat-only mode can ask questions while keeping workspace tools unavailable.
class _ChatOnlyTools implements AgentToolExecutor {
  _ChatOnlyTools(this.delegate);
  final AgentToolExecutor delegate;
  @override
  List<JsonObject> get schemas => [const QuestionTool().schema];
  @override
  Future<AgentRun> propose(AgentRun run, ModelCompleted completion) {
    final calls = completion.assistantMessage['tool_calls'];
    if (calls is! List ||
        calls.any(
          (call) =>
              call is! Map ||
              call['function'] is! Map ||
              call['function']['name'] != 'show_question',
        )) {
      throw const ModelFailure(ModelFailureCode.protocol);
    }
    return delegate.propose(run, completion);
  }

  @override
  Future<AgentRun> execute(
    AgentRun run, {
    AgentApproval? approval,
    ModelCancellation? cancellation,
  }) {
    final calls = run.proposal?['calls'];
    if (calls is! List ||
        calls.any((call) => call is! Map || call['name'] != 'show_question')) {
      throw const ModelFailure(ModelFailureCode.protocol);
    }
    return delegate.execute(
      run,
      approval: approval,
      cancellation: cancellation,
    );
  }
}
