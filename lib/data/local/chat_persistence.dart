import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../agent/agent_prompt.dart';
import '../../domain/ai/agent_run.dart';
import '../../domain/ai/context_window.dart';
import '../../domain/ai/model_gateway.dart';
import '../../domain/attachments/image_tool_scope.dart';
import '../../domain/chat/chat_input_limits.dart';
import '../../domain/chat/local_chat.dart';
import '../../domain/text_limits.dart';
import '../../domain/chat/record_target.dart';
import '../../domain/repositories/memory_persistence.dart';
import '../../domain/settings/local_profile.dart';
import '../../domain/workspace/workspace_commands.dart';
import '../../domain/workspace/workspace_validation.dart';
import 'agent_run_store.dart';
import 'chat_turn_results.dart';
import 'app_database.dart';
import 'app_preferences_store.dart';
import 'memory_persistence.dart';
import 'memory_prompt_assembler.dart';
import 'workspace_command_store.dart';

part 'chat_prompt_context.dart';
part 'chat_row_decoder.dart';

class ChatPersistence {
  ChatPersistence(
    this.db, {
    DateTime Function()? clock,
    this.replyLanguage,
    this.contextWindow = const ContextWindow(tokenBudget: 96 * 1024),
  }) : _clock = clock ?? DateTime.now;
  final String Function()? replyLanguage;
  final AppDatabase db;
  final ContextWindow contextWindow;
  final DateTime Function() _clock;

  Future<T> _guard<T>(Future<T> Function() work) async {
    try {
      return await work();
    } on AgentFailure {
      rethrow;
    } on ModelFailure {
      rethrow;
    } on WorkspaceFailure {
      rethrow;
    } catch (_) {
      throw const AgentFailure(AgentFailureCode.storage);
    }
  }

  Selectable<QueryRow> _query({String? latestSession}) {
    final tail = latestSession == null
        ? 'ORDER BY c.updated_at DESC, c.id, t.position'
        : 'WHERE c.id = ? AND c.deleted_at IS NULL ORDER BY t.position DESC LIMIT 1';
    return db.customSelect(
      '''
    SELECT c.id AS session_id, c.revision, c.created_at AS session_created,
      CASE WHEN c.deleted_at IS NULL THEN c.title ELSE '' END AS title,
      c.updated_at, c.deleted_at, t.input_id, t.position, t.history_start,
      CASE WHEN c.deleted_at IS NULL THEN t.content END AS content,
      t.created_at AS input_created, t.agent_enabled, t.undone_at, r.payload AS run_payload
    FROM chat_conversations c LEFT JOIN chat_turns t ON t.session_id=c.id
    LEFT JOIN agent_run_rows r ON c.deleted_at IS NULL AND t.run_id=r.id
    $tail
  ''',
      variables: [if (latestSession != null) Variable<String>(latestSession)],
      readsFrom: {db.chatConversations, db.chatTurns, db.agentRunRows},
    );
  }

  final _decoder = _ChatRowDecoder();

  Future<LocalChatSnapshot> load() => _guard(() async {
    final snapshot = _decoder.decode(await _query().get());
    return withChatResults(db, snapshot);
  });

  /// 行级容错后的 watch：解码错误以错误事件下发且不终止流；上游查询
  /// 失败（如数据库瞬时 busy）按退避重连，恢复后继续推送。
  Stream<LocalChatSnapshot> watch() {
    late StreamController<LocalChatSnapshot> controller;
    var closed = false;
    var failures = 0;
    Future<void> pending = Future.value();
    StreamSubscription<List<QueryRow>>? sub;
    void listen() {
      sub = _query().watch().listen(
        (rows) {
          pending = pending.then((_) async {
            if (closed) return;
            try {
              final snapshot = _decoder.decode(rows);
              controller.add(await withChatResults(db, snapshot));
              failures = 0;
            } catch (_) {
              failures++;
              if (!closed) {
                controller.addError(
                  const AgentFailure(AgentFailureCode.storage),
                );
              }
            }
          });
        },
        onError: (Object error, StackTrace stack) async {
          failures++;
          await sub?.cancel();
          if (closed) return;
          controller.addError(const AgentFailure(AgentFailureCode.storage));
          if (failures < 5) {
            await Future<void>.delayed(
              Duration(milliseconds: 200 * failures * failures),
            );
            if (!closed) listen();
          } else {
            closed = true;
            await controller.close();
          }
        },
      );
    }

    controller = StreamController<LocalChatSnapshot>(
      onPause: () => sub?.pause(),
      onResume: () => sub?.resume(),
      onCancel: () async {
        closed = true;
        await sub?.cancel();
      },
    );
    listen();
    return controller.stream;
  }

  /// Other windows can start work while this engine reads the key vault.
  /// Check only indexed turn metadata, including inside the routing transaction.
  Future<bool> canStart(String sessionId, {AgentRun? resuming}) =>
      _guard(() async {
        final row = await db
            .customSelect(
              '''
      SELECT 1 FROM chat_conversations c
      WHERE c.id = ? AND c.deleted_at IS NULL
        AND NOT EXISTS (
          SELECT 1 FROM agent_run_rows r
          WHERE r.session_id = c.id AND r.status = ?
        )
        AND (? IS NULL OR EXISTS (
          SELECT 1 FROM chat_turns t JOIN agent_run_rows r ON t.run_id = r.id
          WHERE t.session_id = c.id AND t.run_id = ?
            AND t.undone_at IS NULL AND r.revision = ?
        ))
      ''',
              variables: [
                Variable<String>(sessionId),
                Variable<String>(AgentRunStatus.generating.name),
                Variable<String>(resuming?.id),
                Variable<String>(resuming?.id),
                Variable<int>(resuming?.revision),
              ],
            )
            .getSingleOrNull();
        return row != null;
      });

  /// Preview only mixed-media follow-ups. Use the same compaction, prompt
  /// budget and turn boundaries as prepare without shelving a pending proposal.
  Future<bool> retainsImages({
    required String? sessionId,
    String? replyToInputId,
    required String text,
    required bool agentEnabled,
    required bool voice,
    required RecordTarget? recordTarget,
  }) async {
    if (sessionId == null) return false;
    // Quick Ask may have committed a turn since the latest UI projection.
    // Fetch just the tail without replacing the full watch decoder's cache.
    final previous = await _guard(
      () async => _decoder
          .decode(
            await _query(latestSession: sessionId).get(),
            replaceCache: false,
          )
          .turns
          .firstOrNull,
    );
    if (previous == null || !ContextWindow.hasImages(previous.run.history)) {
      return false;
    }
    // Match prepare's effective receipts without loading every older turn.
    final undone = await _guard(
      () => db
          .customSelect(
            r'''
      SELECT j.value AS operation_id
      FROM chat_turns t JOIN agent_run_rows r ON t.run_id = r.id
      JOIN json_each(CASE WHEN json_valid(r.payload) THEN r.payload END, '$.receipts') j
      WHERE t.session_id = ? AND r.session_id = t.session_id
        AND t.undone_at IS NOT NULL AND j.type = 'text'
      ''',
            variables: [Variable<String>(sessionId)],
          )
          .map((row) => row.read<String>('operation_id'))
          .get(),
    );
    final (selected, _) = await _guard(
      () => _selectInputContext(
        previous: previous,
        undone: undone.toSet(),
        image: null,
        replyToInputId: replyToInputId,
        text: text.trim(),
        agentEnabled: agentEnabled,
        voice: voice,
        recordTarget: recordTarget,
        now: _clock(),
      ),
    );
    return ContextWindow.hasImages(selected.messages);
  }

  /// User input, session and initial run commit as one unit before UI clears text.
  Future<LocalChatTurn> prepare({
    required String inputId,
    required String content,
    required ModelProfile profile,
    required bool agentEnabled,
    String? sessionId,
    String? attachmentId,
    String? replyToInputId,
    RecordTarget? recordTarget,
    int? replacePendingRevision,
    bool voice = false,
    bool automaticRouting = false,
  }) => _guard(() async {
    validateWorkspaceId(inputId);
    final text = content.trim();
    if (text.isEmpty || text.length > chatInputLimit) {
      throw const AgentFailure(AgentFailureCode.invalid);
    }
    return db.transaction(() async {
      final snapshot = await load();
      if (snapshot.deletedInputIds.contains(inputId)) {
        throw const AgentFailure(AgentFailureCode.conflict);
      }
      final duplicate = snapshot.turns
          .where((t) => t.inputId == inputId)
          .firstOrNull;
      if (duplicate != null) {
        if (duplicate.content != text ||
            selectedRecord(duplicate.run.history) != recordTarget ||
            duplicate.agentEnabled != agentEnabled ||
            duplicate.run.history[duplicate
                    .historyStart]['_towork_attachment_id'] !=
                attachmentId ||
            (sessionId != null && duplicate.sessionId != sessionId)) {
          throw const AgentFailure(AgentFailureCode.conflict);
        }
        return duplicate;
      }
      LocalAttachment? image;
      if (attachmentId != null) {
        validateWorkspaceId(attachmentId);
        image = await (db.select(
          db.localAttachments,
        )..where((r) => r.id.equals(attachmentId))).getSingleOrNull();
        if (image == null ||
            (!agentEnabled && image.tableId.isNotEmpty) ||
            image.state != 'ready' ||
            image.inputId != inputId) {
          throw const AgentFailure(AgentFailureCode.invalid);
        }
        // 对话直传图片（tableId 为空串）不属于业务表，跳过表存在性校验。
        if (image.tableId.isNotEmpty) {
          final table =
              await (db.select(db.workDataTables)..where(
                    (r) => r.id.equals(image!.tableId) & r.deletedAt.isNull(),
                  ))
                  .getSingleOrNull();
          if (table == null) {
            throw const WorkspaceFailure(WorkspaceFailureCode.notFound);
          }
        }
      }
      final now = _clock();
      final stamp = now.toUtc().microsecondsSinceEpoch;
      final id = sessionId ?? newWorkspaceId('s');
      final conversation = snapshot.conversations
          .where((s) => s.id == id && s.deletedAt == null)
          .firstOrNull;
      if (sessionId != null && conversation == null) {
        throw const AgentFailure(AgentFailureCode.conflict);
      }
      final turns = snapshot.turns.where((t) => t.sessionId == id).toList()
        ..sort((a, b) => a.position.compareTo(b.position));
      final previous = turns.lastOrNull;
      if ((replyToInputId != null && previous?.inputId != replyToInputId) ||
          (replacePendingRevision != null &&
              (previous == null ||
                  previous.run.revision != replacePendingRevision ||
                  !previous.canReselectRecord ||
                  previous.run.isTerminal &&
                      (recordTarget == null || replyToInputId == null)))) {
        throw const AgentFailure(AgentFailureCode.conflict);
      }
      if (previous != null && !previous.run.isTerminal) {
        if (previous.run.status == AgentRunStatus.generating) {
          throw const AgentFailure(AgentFailureCode.conflict);
        }
        // 续聊即搁置等待中的提案（同卡片「取消本次」语义）：run 置为
        // cancelled，continuationHistory 为未执行调用补 not_executed 回执，
        // 模型明确知道上一轮提案没有落地，对话可以继续。
        await SqliteAgentRunStore(db).save(
          previous.run.next(AgentRunStatus.cancelled),
          expectedRevision: previous.run.revision,
        );
      }
      final (selected, memoryWriteEpoch) = await _selectInputContext(
        previous: previous,
        undone: {
          for (final turn in turns)
            if (turn.undoneAt != null) ...turn.run.receipts,
        },
        image: image,
        replyToInputId: replyToInputId,
        text: text,
        agentEnabled: agentEnabled,
        voice: voice,
        recordTarget: recordTarget,
        now: now,
      );
      final historyStart = selected.messages.length - 1;
      final run = await SqliteAgentRunStore(db).create(
        AgentRun(
          id: newWorkspaceId('run'),
          sessionId: id,
          inputId: inputId,
          profile: profile,
          history: selected.messages,
          automaticRouting: automaticRouting,
          memoryWriteEpoch: memoryWriteEpoch,
          historyOmittedTurns:
              (previous?.run.historyOmittedTurns ?? 0) + selected.omittedTurns,
        ),
      );
      if (conversation == null) {
        final title = shortenLabel(text, 16);
        await db
            .into(db.chatConversations)
            .insert(
              ChatConversationsCompanion.insert(
                id: id,
                title: title,
                revision: 1,
                createdAt: stamp,
                updatedAt: stamp,
              ),
            );
      } else {
        await (db.update(
          db.chatConversations,
        )..where((r) => r.id.equals(id))).write(
          ChatConversationsCompanion(
            revision: Value(conversation.revision + 1),
            updatedAt: Value(stamp),
          ),
        );
      }
      // 行级容错可能跳过损坏轮，position 不能依赖解码结果推导，
      // 直接取库内最大值，避免与被跳过的行撞 (session_id, position) 唯一约束。
      final maxRow = await db
          .customSelect(
            'SELECT MAX(position) AS max_position FROM chat_turns WHERE session_id=?',
            variables: [Variable.withString(id)],
            readsFrom: {db.chatTurns},
          )
          .getSingle();
      final position = (maxRow.readNullable<int>('max_position') ?? -1) + 1;
      await db
          .into(db.chatTurns)
          .insert(
            ChatTurnsCompanion.insert(
              inputId: inputId,
              sessionId: id,
              runId: run.id,
              content: text,
              position: position,
              historyStart: historyStart,
              createdAt: stamp,
              agentEnabled: agentEnabled,
            ),
          );
      return LocalChatTurn(
        inputId: inputId,
        sessionId: id,
        content: text,
        position: position,
        historyStart: historyStart,
        createdAt: now,
        agentEnabled: agentEnabled,
        run: run,
      );
    });
  });

  /// 每轮「当前情况」需要的事实。全部是尽力而为：任何一项读不到都不影响
  /// 发送，只是模型少一点上下文。
  Future<void> rename(
    String id,
    String title, {
    required int expectedRevision,
  }) => _guard(() async {
    final name = title.trim();
    if (name.isEmpty || name.runes.length > 100) {
      throw const AgentFailure(AgentFailureCode.invalid);
    }
    final count =
        await (db.update(db.chatConversations)..where(
              (r) =>
                  r.id.equals(id) &
                  r.revision.equals(expectedRevision) &
                  r.deletedAt.isNull(),
            ))
            .write(
              ChatConversationsCompanion(
                title: Value(name),
                revision: Value(expectedRevision + 1),
                updatedAt: Value(_clock().toUtc().microsecondsSinceEpoch),
              ),
            );
    if (count != 1) throw const AgentFailure(AgentFailureCode.conflict);
  });

  Future<void> delete(String id, {required int expectedRevision}) => _guard(
    () => db.transaction(() async {
      final turns = (await load()).turns.where((t) => t.sessionId == id);
      if (turns.any((t) => !t.run.isTerminal)) {
        throw const AgentFailure(AgentFailureCode.conflict);
      }
      final count =
          await (db.update(db.chatConversations)..where(
                (r) =>
                    r.id.equals(id) &
                    r.revision.equals(expectedRevision) &
                    r.deletedAt.isNull(),
              ))
              .write(
                ChatConversationsCompanion(
                  deletedAt: Value(_clock().toUtc().microsecondsSinceEpoch),
                  revision: Value(expectedRevision + 1),
                ),
              );
      if (count != 1) throw const AgentFailure(AgentFailureCode.conflict);
    }),
  );

  /// All batches and the chat marker are compensated atomically.
  Future<void> undo(String runId) => _guard(
    () => db.transaction(() async {
      final snapshot = await load();
      final turn = snapshot.turns.where((t) => t.run.id == runId).firstOrNull;
      if (turn == null) throw const AgentFailure(AgentFailureCode.conflict);
      if (turn.undoneAt != null) return;
      if (!turn.run.isTerminal ||
          turn.run.receipts.isEmpty ||
          snapshot.conversations
                  .singleWhere((s) => s.id == turn.sessionId)
                  .deletedAt !=
              null) {
        throw const AgentFailure(AgentFailureCode.conflict);
      }
      final operation = 'chat_undo_${sha256.convert(utf8.encode(runId))}';
      final workspace = SqliteWorkspaceCommandStore(db);
      if (turn.run.receipts.length == 1) {
        await workspace.undo(turn.run.receipts.single, operationId: operation);
      } else {
        await workspace.undoMany(turn.run.receipts, operationId: operation);
      }
      await (db.update(
        db.chatTurns,
      )..where((r) => r.runId.equals(runId))).write(
        ChatTurnsCompanion(
          undoneAt: Value(_clock().toUtc().microsecondsSinceEpoch),
        ),
      );
    }),
  );
}
