import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/capture/quick_capture_service.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/todo/todo_refinement_service.dart';
import 'package:towork/app/workspace_ui_commands.dart';
import 'package:towork/data/ai/openai_compatible_gateway.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/capture_store.dart';
import 'package:towork/data/local/model_account_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/ai/model_router.dart';
import 'package:towork/domain/ai/permission_policy.dart';
import 'package:towork/domain/capture/capture_models.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_settings.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/domain/todo/todo_refinement.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

import '../support/loopback_transport.dart';

class _MemoryVault implements KeyVault {
  final Map<String, String> _secrets = {};

  @override
  Future<String?> read(String reference) async => _secrets[reference];

  @override
  Future<void> write(String reference, String secret) async {
    _secrets[reference] = secret;
  }

  @override
  Future<void> delete(String reference) async {
    _secrets.remove(reference);
  }
}

String _sseToolFrame(List<JsonObject> toolCalls) {
  final chunk = jsonEncode({
    'id': 'cmpl_refine',
    'object': 'chat.completion.chunk',
    'choices': [
      {
        'index': 0,
        'delta': {
          'role': 'assistant',
          'tool_calls': [
            for (final (i, call) in toolCalls.indexed)
              {
                'index': i,
                'id': call['id'] ?? 'call_$i',
                'type': 'function',
                'function': call['function'],
              },
          ],
        },
        'finish_reason': 'tool_calls',
      },
    ],
    'usage': {'prompt_tokens': 24, 'completion_tokens': 16, 'total_tokens': 40},
  });
  return 'data: $chunk\n\ndata: [DONE]\n\n';
}

JsonObject _toolCall(String name, JsonObject args, {String id = 'call_1'}) => {
  'id': id,
  'function': {'name': name, 'arguments': jsonEncode(args)},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppDatabase db;
  late _MemoryVault vault;
  late SqliteWorkspaceCommandStore commandStore;
  late LocalWorkspaceSession session;
  late SqliteCaptureStore captureStore;
  late QuickCaptureService captureService;
  late HttpServer server;
  late OpenAiCompatibleGateway gateway;
  late ModelSettingsService settings;
  late ModelAccountService accounts;
  late TodoRefinementService refinement;

  var allowConsent = true;
  final recordedPayloads = <String>[];
  Future<void> Function(HttpRequest request)? serverHandler;
  DateTime now = DateTime(2026, 12, 29, 10, 0);

  setUp(() async {
    final prevOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = prevOverrides);

    allowConsent = true;
    recordedPayloads.clear();
    serverHandler = null;
    now = DateTime(2026, 12, 29, 10, 0);

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      recordedPayloads.add(body);
      if (serverHandler != null) {
        await serverHandler!(request);
        return;
      }
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(_sseToolFrame(const []));
      await request.response.close();
    });

    tempDir = await Directory.systemTemp.createTemp('todo-refinement-test');
    db = AppDatabase.background(File('${tempDir.path}/workspace.sqlite'));
    vault = _MemoryVault();
    commandStore = SqliteWorkspaceCommandStore(db, clock: () => now);
    final initialSnapshot = await commandStore.load();
    session = LocalWorkspaceSession(commandStore, initialSnapshot);
    captureStore = SqliteCaptureStore(
      db,
      commandStore: commandStore,
      clock: () => now,
    );
    captureService = QuickCaptureService(
      store: captureStore,
      session: session,
      uiCommands: WorkspaceUiCommands(session.todos, session.categories),
      todoReader: session.todos,
      clock: () => now,
      readTimeZone: () async => 'Asia/Shanghai',
      bumpRevision: () {},
    );

    gateway = OpenAiCompatibleGateway(
      authorize: (origin, provider) async {
        if (!allowConsent) {
          throw const ModelFailure(ModelFailureCode.cancelled);
        }
      },
      transport: LoopbackTransport(server.port),
    );
    settings = ModelSettingsService(db, vault, gateway);
    accounts = ModelAccountService(
      settings,
      SqliteModelAccountStore(db),
      clock: () => now.toUtc(),
    );
    refinement = TodoRefinementService(
      db: db,
      settings: settings,
      session: session,
      clock: () => now,
    );

    await SqliteAppPreferencesStore(db).loadOrCreate();
    await accounts.save(
      profile: ModelProfile(
        model: 'kimi-for-coding',
        product: ProviderKind.kimiCode,
      ),
      newKey: 'synthetic-refinement-key-01',
      activate: true,
    );
    await commandStore.execute(
      WorkspaceCommand(
        operationId: 'seed_categories',
        actions: [
          WorkspaceMutation(
            actionId: 'cat_action_1',
            kind: WorkspaceEntityKind.category,
            entityId: 'cat_work',
            mutation: WorkspaceMutationKind.create,
            patch: {
              'name': '工作',
              'color_value': 0xFF336699,
              'icon_key': 'briefcase',
              'parent_id': null,
              'sort_order': 0,
              'archived': false,
            },
          ),
        ],
      ),
    );
    await session.refresh();
  });

  tearDown(() async {
    refinement.dispose();
    gateway.close();
    await session.dispose();
    await db.close();
    await server.close(force: true);
    await tempDir.delete(recursive: true);
  });

  Future<void> setPermission(AiWritePermission permission) async {
    final store = SqliteAppPreferencesStore(db);
    final current = await store.loadOrCreate();
    await store.update({
      'permission': permission.name,
    }, expectedVersion: current.version);
  }

  void respondWithToolCalls(List<JsonObject> calls) {
    serverHandler = (request) async {
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(_sseToolFrame(calls));
      await request.response.close();
    };
  }

  test('快记与目标待办必须属于同一回执，串用两个有效回执时不发请求', () async {
    allowConsent = true;
    final first = await captureService.commit(
      captureId: 'cap_receipt_a',
      source: CaptureSource.todoVoice,
      text: '交周报',
    );
    final second = await captureService.commit(
      captureId: 'cap_receipt_b',
      source: CaptureSource.todoVoice,
      text: '交月报',
    );
    await expectLater(
      refinement.requestSuggestion(
        target: CaptureRefinementTarget(
          captureId: first.captureId,
          operationId: first.operationId,
          items: [
            ...first.refinementTarget.items,
            ...second.refinementTarget.items,
          ],
        ),
        kind: TodoRefinementKind.values.first,
        replyLanguage: 'zh',
      ),
      throwsA(
        isA<TodoRefinementException>().having(
          (e) => e.reason,
          'reason',
          TodoRefinementFailureReason.sourceMissing,
        ),
      ),
    );
    expect(recordedPayloads, isEmpty);
  });

  test('2.1 three-tier permission x consent denial matrix proves zero silent overwrite, zero content requests on denial, and zero raw transcript leakage', () async {
    var index = 0;
    for (final permission in AiWritePermission.values) {
      await setPermission(permission);
      for (final kind in TodoRefinementKind.values) {
        index++;
        final committed = await captureService.commit(
          captureId: 'cap_matrix_$index',
          source: CaptureSource.quickAskVoice,
          text: '明天下午三点整理周报 SECRET_RAW_TRANSCRIPT_$index',
        );
        final original = committed.todos.single;
        // Edit the committed title so rawText differs from current title.
        final editReceipt = await session.execute(
          WorkspaceCommand(
            operationId: 'edit_clean_$index',
            actions: [
              WorkspaceMutation(
                actionId: 'a_edit_$index',
                kind: WorkspaceEntityKind.todo,
                entityId: original.id,
                mutation: WorkspaceMutationKind.update,
                expectedVersion: original.version,
                patch: {'title': '整理周报与采购清单'},
              ),
            ],
          ),
        );
        final editedVersion = editReceipt.affected.single.version;
        final target = CaptureRefinementTarget(
          captureId: committed.captureId,
          operationId: committed.operationId,
          items: [
            CaptureRefinementItem(
              todoId: original.id,
              expectedVersion: editedVersion,
              title: '整理周报与采购清单',
              dueAt: original.dueAt,
            ),
          ],
        );

        // Matrix Branch A: Outbound consent denied -> 0 HTTP requests, 0 writes.
        allowConsent = false;
        final requestsBeforeDenial = recordedPayloads.length;
        await expectLater(
          refinement.requestSuggestion(
            target: target,
            kind: kind,
            replyLanguage: 'zh',
          ),
          throwsA(
            isA<TodoRefinementException>().having(
              (e) => e.reason,
              'reason',
              TodoRefinementFailureReason.consentDenied,
            ),
          ),
        );
        expect(recordedPayloads.length, requestsBeforeDenial);
        expect(session.todos.byId(original.id)!.version, editedVersion);

        // Matrix Branch B: Outbound consent allowed -> visible proposal only,
        // NEVER silently applied under askAll, askOnChange, or auto!
        allowConsent = true;
        respondWithToolCalls(switch (kind) {
          TodoRefinementKind.category => [
            _toolCall('todo_update', {
              'id': original.id,
              'expected_version': editedVersion,
              'patch': {'category_id': 'cat_work'},
            }),
          ],
          TodoRefinementKind.steps => [
            _toolCall('todo_update', {
              'id': original.id,
              'expected_version': editedVersion,
              'patch': {
                'add_steps': ['收集本周数据', '输出重点结论'],
              },
            }),
          ],
          TodoRefinementKind.split => [
            _toolCall('todo_update', {
              'id': original.id,
              'expected_version': editedVersion,
              'patch': {'title': '整理周报'},
            }, id: 'call_u'),
            _toolCall('todo_create', {'title': '整理采购清单'}, id: 'call_c'),
          ],
        });

        final countBeforeRequest = session.todos.state.length;
        final suggestion = await refinement.requestSuggestion(
          target: target,
          kind: kind,
          replyLanguage: 'zh',
        );
        expect(suggestion.permissionAtProposal, permission);
        expect(
          recordedPayloads.last,
          isNot(contains('SECRET_RAW_TRANSCRIPT_$index')),
        );
        // Even in auto / askOnChange, task version and count remain untouched
        // until explicit user adoption.
        expect(session.todos.byId(original.id)!.version, editedVersion);
        expect(session.todos.state.length, countBeforeRequest);

        // Explicit adoption commits via FC1 and can be undone atomically.
        final adopted = await refinement.adoptSuggestion(suggestion);
        final afterTodo = session.todos.byId(original.id)!;
        expect(afterTodo.version, editedVersion + 1);
        switch (kind) {
          case TodoRefinementKind.category:
            expect(afterTodo.categoryId, 'cat_work');
          case TodoRefinementKind.steps:
            expect(afterTodo.steps.map((s) => s.title).toList(), [
              '收集本周数据',
              '输出重点结论',
            ]);
          case TodoRefinementKind.split:
            expect(afterTodo.title, '整理周报');
            expect(session.todos.state.length, countBeforeRequest + 1);
        }

        // Raw transcript in capture_log remains intact and untouched.
        final trace = await captureService.traceForTodo(original.id);
        expect(trace?.rawText, contains('SECRET_RAW_TRANSCRIPT_$index'));

        // Undo restores pre-adoption state cleanly.
        await refinement.undoAdoption(adopted.receipt);
        expect(session.todos.byId(original.id)!.title, '整理周报与采购清单');
        expect(session.todos.state.length, countBeforeRequest);
      }
    }
  });

  test('2.1 account cooldown/quota restrictions and out-of-bounds tool proposals make zero writes and never silently failover', () async {
    // Add a secondary account that must NOT be silently switched to when the
    // active account is denied consent or restricted.
    final snap = await accounts.save(
      profile: ModelProfile(
        model: 'deepseek-flash',
        product: ProviderKind.deepseek,
      ),
      newKey: 'synthetic-backup-key-02',
      activate: false,
    );
    final activeId = snap.activeId!;
    final committed = await captureService.commit(
      captureId: 'cap_restrict',
      source: CaptureSource.todoVoice,
      text: '周五复盘项目',
    );
    final todo = committed.todos.single;

    // Put active account into quota cooldown -> 0 HTTP requests, no failover.
    await accounts.penalize(
      activeId,
      ModelRouter.adviceFor(ModelFailureCode.quota)!,
    );
    final beforeCount = recordedPayloads.length;
    await expectLater(
      refinement.requestSuggestion(
        target: committed.refinementTarget,
        kind: TodoRefinementKind.steps,
      ),
      throwsA(
        isA<TodoRefinementException>().having(
          (e) => e.reason,
          'reason',
          TodoRefinementFailureReason.quotaExhausted,
        ),
      ),
    );
    expect(recordedPayloads.length, beforeCount);
    expect((await accounts.load()).activeId, activeId);

    await accounts.clearCooldown(activeId);

    // Out-of-bounds model responses (e.g. todo_delete or unrequested priority
    // change during category refinement) are rejected locally with 0 writes.
    for (final illegalCalls in [
      [
        _toolCall('todo_delete', {
          'id': todo.id,
          'expected_version': todo.version,
        }),
      ],
      [
        _toolCall('todo_update', {
          'id': todo.id,
          'expected_version': todo.version,
          'patch': {'category_id': 'cat_work', 'priority': 'urgent'},
        }),
      ],
      [
        _toolCall('todo_update', {
          'id': todo.id,
          'expected_version': todo.version,
          'patch': {'category_id': 'nonexistent_cat'},
        }),
      ],
    ]) {
      respondWithToolCalls(illegalCalls);
      await expectLater(
        refinement.requestSuggestion(
          target: committed.refinementTarget,
          kind: TodoRefinementKind.category,
        ),
        throwsA(
          isA<TodoRefinementException>().having(
            (e) => e.reason,
            'reason',
            TodoRefinementFailureReason.invalidSuggestion,
          ),
        ),
      );
      expect(session.todos.byId(todo.id)!.version, todo.version);
    }
  });

  test('2.2 late arrival after edit, edit before adoption, undo before return/adoption, service failure, rejection, and duplicate/replayed adoption make zero mis-writes', () async {
    await setPermission(AiWritePermission.auto);

    // 1. Late response arriving AFTER user edited the task mid-flight.
    final cap1 = await captureService.commit(
      captureId: 'cap_late_edit',
      source: CaptureSource.quickAskVoice,
      text: '买牛奶和面包',
    );
    final todo1 = cap1.todos.single;
    final received1 = Completer<void>();
    final gate1 = Completer<void>();
    serverHandler = (request) async {
      if (!received1.isCompleted) received1.complete();
      await gate1.future;
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        _sseToolFrame([
          _toolCall('todo_update', {
            'id': todo1.id,
            'expected_version': 1,
            'patch': {'title': '买牛奶'},
          }, id: 'u1'),
          _toolCall('todo_create', {'title': '买面包'}, id: 'c1'),
        ]),
      );
      await request.response.close();
    };
    final inFlightEdit = refinement.requestSuggestion(
      target: cap1.refinementTarget,
      kind: TodoRefinementKind.split,
    );
    final expectLateEditConflict = expectLater(
      inFlightEdit,
      throwsA(
        isA<TodoRefinementException>().having(
          (e) => e.reason,
          'reason',
          TodoRefinementFailureReason.versionConflict,
        ),
      ),
    );
    await received1.future;
    // User edits task while model request is genuinely in flight.
    await session.execute(
      WorkspaceCommand(
        operationId: 'manual_edit_midflight',
        actions: [
          WorkspaceMutation(
            actionId: 'a0',
            kind: WorkspaceEntityKind.todo,
            entityId: todo1.id,
            mutation: WorkspaceMutationKind.update,
            expectedVersion: 1,
            patch: {'title': '只买燕麦奶'},
          ),
        ],
      ),
    );
    gate1.complete();
    await expectLateEditConflict;
    expect(session.todos.byId(todo1.id)!.title, '只买燕麦奶');
    expect(session.todos.byId(todo1.id)!.version, 2);
    expect(session.todos.state.length, 1);

    // 2. Late response arriving AFTER user undid the original capture.
    final cap2 = await captureService.commit(
      captureId: 'cap_late_undo',
      source: CaptureSource.quickAskVoice,
      text: '周四交报告',
    );
    final todo2 = cap2.todos.single;
    final received2 = Completer<void>();
    final gate2 = Completer<void>();
    serverHandler = (request) async {
      if (!received2.isCompleted) received2.complete();
      await gate2.future;
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        _sseToolFrame([
          _toolCall('todo_update', {
            'id': todo2.id,
            'expected_version': 1,
            'patch': {
              'add_steps': ['写大纲'],
            },
          }),
        ]),
      );
      await request.response.close();
    };
    final inFlightUndo = refinement.requestSuggestion(
      target: cap2.refinementTarget,
      kind: TodoRefinementKind.steps,
    );
    final expectLateUndoRejected = expectLater(
      inFlightUndo,
      throwsA(
        isA<TodoRefinementException>().having(
          (e) => e.reason,
          'reason',
          TodoRefinementFailureReason.sourceUndone,
        ),
      ),
    );
    await received2.future;
    await cap2.undo();
    gate2.complete();
    await expectLateUndoRejected;
    expect(session.todos.byId(todo2.id), isNull);

    // 3. Suggestion prepared while valid, then user edits or undoes BEFORE clicking Adopt.
    final cap3 = await captureService.commit(
      captureId: 'cap_stale_adopt',
      source: CaptureSource.todoVoice,
      text: '提交报销单并归档发票',
    );
    final todo3 = cap3.todos.single;
    respondWithToolCalls([
      _toolCall('todo_update', {
        'id': todo3.id,
        'expected_version': 1,
        'patch': {'title': '提交报销单'},
      }, id: 's_u'),
      _toolCall('todo_create', {'title': '归档发票'}, id: 's_c'),
    ]);
    final splitSuggestion = await refinement.requestSuggestion(
      target: cap3.refinementTarget,
      kind: TodoRefinementKind.split,
    );

    // Tampered suggestion ID is rejected with 0 writes.
    await expectLater(
      refinement.adoptSuggestion(
        splitSuggestion,
        expectedSuggestionId: 'ap_wrong_id',
      ),
      throwsA(
        isA<TodoRefinementException>().having(
          (e) => e.reason,
          'reason',
          TodoRefinementFailureReason.invalidSuggestion,
        ),
      ),
    );

    // Edit todo3 before adopting -> even adopting ONLY the todo_create call
    // must fail FC1 target-version verification with 0 orphan subtasks!
    final countBeforeStaleAdopt = session.todos.state.length;
    await session.execute(
      WorkspaceCommand(
        operationId: 'edit_before_adopt',
        actions: [
          WorkspaceMutation(
            actionId: 'a0',
            kind: WorkspaceEntityKind.todo,
            entityId: todo3.id,
            mutation: WorkspaceMutationKind.update,
            expectedVersion: 1,
            patch: {'title': '仅提交差旅报销单'},
          ),
        ],
      ),
    );
    await expectLater(
      refinement.adoptSuggestion(
        splitSuggestion,
        selectedToolCallIds: const ['s_c'],
      ),
      throwsA(
        isA<TodoRefinementException>().having(
          (e) => e.reason,
          'reason',
          TodoRefinementFailureReason.versionConflict,
        ),
      ),
    );
    expect(session.todos.state.length, countBeforeStaleAdopt);
    expect(session.todos.byId(todo3.id)!.title, '仅提交差旅报销单');

    // 4. Undo after suggestion shown, before clicking Adopt -> sourceUndone, 0 writes.
    final cap4 = await captureService.commit(
      captureId: 'cap_undo_before_adopt',
      source: CaptureSource.quickTile,
      text: '预约牙医',
    );
    final todo4 = cap4.todos.single;
    respondWithToolCalls([
      _toolCall('todo_update', {
        'id': todo4.id,
        'expected_version': 1,
        'patch': {'category_id': 'cat_work'},
      }),
    ]);
    final catSuggestion = await refinement.requestSuggestion(
      target: cap4.refinementTarget,
      kind: TodoRefinementKind.category,
    );
    await cap4.undo();
    await expectLater(
      refinement.adoptSuggestion(catSuggestion),
      throwsA(
        isA<TodoRefinementException>().having(
          (e) => e.reason,
          'reason',
          TodoRefinementFailureReason.sourceUndone,
        ),
      ),
    );
    expect(session.todos.byId(todo4.id), isNull);

    // 5. Service HTTP failure -> 0 writes, task preserved.
    final cap5 = await captureService.commit(
      captureId: 'cap_failure_dup',
      source: CaptureSource.textCapture,
      text: '买咖啡豆和滤纸',
    );
    final todo5 = cap5.todos.single;
    serverHandler = (request) async {
      request.response.statusCode = 503;
      request.response.write('{"error":{"message":"service down"}}');
      await request.response.close();
    };
    await expectLater(
      refinement.requestSuggestion(
        target: cap5.refinementTarget,
        kind: TodoRefinementKind.split,
      ),
      throwsA(
        isA<TodoRefinementException>().having(
          (e) => e.reason,
          'reason',
          TodoRefinementFailureReason.providerUnavailable,
        ),
      ),
    );
    expect(session.todos.byId(todo5.id)!.version, 1);

    // 6. Rejection makes 0 writes and locks out subsequent adoption of the rejected ID.
    respondWithToolCalls([
      _toolCall('todo_update', {
        'id': todo5.id,
        'expected_version': 1,
        'patch': {'category_id': 'cat_work'},
      }),
    ]);
    final toReject = await refinement.requestSuggestion(
      target: cap5.refinementTarget,
      kind: TodoRefinementKind.category,
    );
    await refinement.rejectSuggestion(toReject);
    expect(session.todos.byId(todo5.id)!.categoryId, isNull);
    await expectLater(
      refinement.adoptSuggestion(toReject),
      throwsA(
        isA<TodoRefinementException>().having(
          (e) => e.reason,
          'reason',
          TodoRefinementFailureReason.duplicateAdoption,
        ),
      ),
    );
    expect(session.todos.byId(todo5.id)!.version, 1);

    // 7. Duplicate adoption & service replay create 0 duplicate subtasks.
    final splitCalls = [
      _toolCall('todo_update', {
        'id': todo5.id,
        'expected_version': 1,
        'patch': {'title': '买咖啡豆'},
      }, id: 'dup_u'),
      _toolCall('todo_create', {'title': '买滤纸'}, id: 'dup_c'),
    ];
    respondWithToolCalls(splitCalls);
    final toAdoptOnce = await refinement.requestSuggestion(
      target: cap5.refinementTarget,
      kind: TodoRefinementKind.split,
    );
    final todosBeforeSplit = session.todos.state.length;
    await refinement.adoptSuggestion(toAdoptOnce);
    expect(session.todos.state.length, todosBeforeSplit + 1);
    expect(session.todos.byId(todo5.id)!.version, 2);

    // Second adoption call on the same suggestion ID -> duplicateAdoption, 0 new rows.
    await expectLater(
      refinement.adoptSuggestion(toAdoptOnce),
      throwsA(
        isA<TodoRefinementException>().having(
          (e) => e.reason,
          'reason',
          TodoRefinementFailureReason.duplicateAdoption,
        ),
      ),
    );
    expect(session.todos.state.length, todosBeforeSplit + 1);

    // Service replaying the old v1 split suggestion -> versionConflict, 0 new rows.
    respondWithToolCalls(splitCalls);
    await expectLater(
      refinement.requestSuggestion(
        target: cap5.refinementTarget,
        kind: TodoRefinementKind.split,
      ),
      throwsA(
        isA<TodoRefinementException>().having(
          (e) => e.reason,
          'reason',
          TodoRefinementFailureReason.versionConflict,
        ),
      ),
    );
    expect(session.todos.state.length, todosBeforeSplit + 1);
  });
}
