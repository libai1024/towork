import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart' show NativeDatabase;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/capture/quick_capture_service.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/core/todo/todo_detail_sheet.dart';
import 'package:towork/core/todo/todo_refinement_entry.dart';
import 'package:towork/core/todo/todo_refinement_sheet.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/model_account_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/ai/model_transmission.dart';
import 'package:towork/domain/capture/capture_models.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_settings.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/domain/todo/todo_refinement.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

class _Vault implements KeyVault {
  final Map<String, String> _data = {};
  @override
  Future<String?> read(String reference) async => _data[reference];
  @override
  Future<void> write(String reference, String secret) async =>
      _data[reference] = secret;
  @override
  Future<void> delete(String reference) async => _data.remove(reference);
}

class _ScriptedRefinementGateway implements DeferredModelGateway {
  bool allowConsent = true;
  int contentRequests = 0;
  List<JsonObject> nextToolCalls = const [];

  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
    Future<void> Function()? beforeSend,
  }) async* {
    await authorizeModelRequest(
      (_, _) async {
        if (!allowConsent) {
          throw const ModelFailure(ModelFailureCode.cancelled);
        }
      },
      request.profile,
      cancellation,
    );
    if (beforeSend != null) {
      await prepareModelTransmission(cancellation, beforeSend);
    }
    cancellation?.checkCancelled();
    contentRequests++;
    yield ModelCompleted(
      assistantMessage: {
        'role': 'assistant',
        'content': null,
        'tool_calls': nextToolCalls,
      },
      finishReason: 'tool_calls',
      usage: const {'total_tokens': 32},
    );
  }
}

JsonObject _fn(String name, JsonObject args, {String id = 'call_0'}) => {
  'id': id,
  'type': 'function',
  'function': {'name': name, 'arguments': jsonEncode(args)},
};

class _UiHarness {
  _UiHarness({
    required this.directory,
    required this.db,
    required this.session,
    required this.gateway,
    required this.settings,
    required this.accounts,
    required this.container,
  });

  final Directory directory;
  final AppDatabase db;
  final LocalWorkspaceSession session;
  final _ScriptedRefinementGateway gateway;
  final ModelSettingsService settings;
  final ModelAccountService accounts;
  final ProviderContainer container;

  Widget buildApp({required Widget home, String lang = 'zh'}) {
    container.read(appPreferencesSnapshotProvider.notifier).state =
        AppPreferences(language: lang);
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light,
        locale: Locale(lang),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationDelegates,
        home: Scaffold(body: home),
      ),
    );
  }
}

void _refineUiTest(
  String description,
  Future<void> Function(WidgetTester tester, _UiHarness h) body,
) {
  testWidgets(description, (tester) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('towork-refine-ui-'),
    ))!;
    final db = AppDatabase(NativeDatabase(File('${directory.path}/ui.sqlite')));
    final commandStore = SqliteWorkspaceCommandStore(db);
    await SqliteAppPreferencesStore(db).loadOrCreate();
    await commandStore.execute(
      WorkspaceCommand(
        operationId: 'seed_cat_ui',
        actions: [
          WorkspaceMutation(
            actionId: 'cat_ui_1',
            kind: WorkspaceEntityKind.category,
            entityId: 'cat_home',
            mutation: WorkspaceMutationKind.create,
            patch: const {
              'name': '生活',
              'color_value': 0xFF4CAF50,
              'icon_key': 'home',
              'parent_id': null,
              'sort_order': 0,
              'archived': false,
            },
          ),
        ],
      ),
    );
    final session = LocalWorkspaceSession(
      commandStore,
      await commandStore.load(),
    );
    final gateway = _ScriptedRefinementGateway();
    final settings = ModelSettingsService(db, _Vault(), gateway);
    final accounts = ModelAccountService(settings, SqliteModelAccountStore(db));
    await accounts.save(
      profile: ModelProfile(
        model: 'kimi-for-coding',
        product: ProviderKind.kimiCode,
      ),
      newKey: 'synthetic-ui-key-12345',
      activate: true,
    );
    final container = ProviderContainer(
      overrides: [
        captureTimeZoneProvider.overrideWithValue(() async => 'Asia/Shanghai'),
        localDatabaseProvider.overrideWith((_) async => db),
        localWorkspaceSessionProvider.overrideWith((_) => session),
        modelSettingsServiceProvider.overrideWith((_) async => settings),
        modelAccountServiceProvider.overrideWith((_) async => accounts),
      ],
    );
    await container.read(localDatabaseProvider.future);
    container.read(todoListProvider);
    container.read(categoryListProvider);

    final harness = _UiHarness(
      directory: directory,
      db: db,
      session: session,
      gateway: gateway,
      settings: settings,
      accounts: accounts,
      container: container,
    );

    try {
      await body(tester, harness);
    } finally {
      AppToast.dismiss();
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      final cleanup = session.dispose().then((_) => db.close());
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 16));
      await cleanup;
      await tester.runAsync(() => directory.delete(recursive: true));
    }
  });
}

void main() {
  _refineUiTest(
    'TodoDetailSheet production entry opens refinement, splits task after confirmation, and supports toast undo',
    (tester, h) async {
      final committed = await h.container
          .read(quickCaptureServiceProvider)
          .commit(
            captureId: 'ui_cap_1',
            source: CaptureSource.quickAskVoice,
            text: '周四交周报并买牛奶',
          );
      final todo = committed.todos.single;

      await tester.pumpWidget(
        h.buildApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTodoDetailSheet(context, todo.id),
              child: const Text('打开详情'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开详情'));
      await tester.pumpAndSettle();
      expect(h.gateway.contentRequests, 0);

      final entry = find.byKey(const ValueKey('todo-detail-refine-entry'));
      final detailScroll = find
          .descendant(
            of: find.byType(TodoDetailSheet),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(entry, 180, scrollable: detailScroll);
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();

      // Opening the refinement sheet must never trigger an automatic request.
      expect(
        find.byKey(const ValueKey('todo-refinement-sheet')),
        findsOneWidget,
      );
      expect(h.gateway.contentRequests, 0);

      // Select Split and request suggestion.
      h.gateway.nextToolCalls = [
        _fn('todo_update', {
          'id': todo.id,
          'expected_version': todo.version,
          'patch': {'title': '周四交周报'},
        }, id: 'split_u'),
        _fn('todo_create', {'title': '买牛奶'}, id: 'split_c'),
      ];
      await tester.tap(find.byKey(const ValueKey('todo-refine-kind-split')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('todo-refine-generate')));
      await tester.pumpAndSettle();

      expect(h.gateway.contentRequests, 1);
      // Visible suggestion shown; local record still untouched before adoption.
      expect(
        find.byKey(const ValueKey('todo-refine-suggestion-card')),
        findsOneWidget,
      );
      expect(h.session.todos.byId(todo.id)!.title, todo.title);
      expect(h.session.todos.state.length, 1);

      final adoptBtn = find.byKey(const ValueKey('todo-refine-adopt'));
      await tester.ensureVisible(adoptBtn);
      await tester.tap(adoptBtn);
      await tester.pumpAndSettle();

      expect(h.session.todos.byId(todo.id)!.title, '周四交周报');
      expect(h.session.todos.state.length, 2);

      // Undo from toast restores single original task.
      await tester.tap(find.byKey(const ValueKey('toast-action')));
      await tester.pumpAndSettle();
      expect(h.session.todos.byId(todo.id)!.title, todo.title);
      expect(h.session.todos.state.length, 1);
    },
  );

  _refineUiTest(
    'QuickCaptureCommitResult getter handles consent denial, rejection, stale conflict, and zh/en/ja narrow large-text rendering',
    (tester, h) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 780);
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final committed = await h.container
          .read(quickCaptureServiceProvider)
          .commit(
            captureId: 'ui_cap_2',
            source: CaptureSource.todoVoice,
            text: '买水果',
          );
      final todo = committed.todos.single;

      await tester.pumpWidget(
        h.buildApp(home: Center(child: committed.refinementEntryButton)),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(ValueKey('quick-capture-refine-${committed.captureId}')),
      );
      await tester.pumpAndSettle();

      // 1. Outbound consent denied -> error banner, 0 HTTP content requests.
      h.gateway.allowConsent = false;
      await tester.tap(find.byKey(const ValueKey('todo-refine-generate')));
      await tester.pumpAndSettle();
      expect(h.gateway.contentRequests, 0);
      expect(find.byKey(const ValueKey('todo-refine-error')), findsOneWidget);
      expect(h.session.todos.byId(todo.id)!.version, 1);

      // 2. Consent allowed, then Reject -> 0 writes, rejected notice shown.
      h.gateway.allowConsent = true;
      h.gateway.nextToolCalls = [
        _fn('todo_update', {
          'id': todo.id,
          'expected_version': 1,
          'patch': {'category_id': 'cat_home'},
        }),
      ];
      await tester.tap(find.byKey(const ValueKey('todo-refine-generate')));
      await tester.pumpAndSettle();
      expect(h.gateway.contentRequests, 1);
      final rejectBtn = find.byKey(const ValueKey('todo-refine-reject'));
      await tester.ensureVisible(rejectBtn);
      await tester.tap(rejectBtn);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('todo-refine-rejected-notice')),
        findsOneWidget,
      );
      expect(h.session.todos.byId(todo.id)!.categoryId, isNull);

      // 3. Generate again, edit task concurrently before tapping Adopt -> stale conflict, 0 writes.
      await tester.tap(find.byKey(const ValueKey('todo-refine-generate')));
      await tester.pumpAndSettle();
      await h.session.execute(
        WorkspaceCommand(
          operationId: 'concurrent_ui_edit',
          actions: [
            WorkspaceMutation(
              actionId: 'a0',
              kind: WorkspaceEntityKind.todo,
              entityId: todo.id,
              mutation: WorkspaceMutationKind.update,
              expectedVersion: 1,
              patch: {'title': '买苹果和香蕉'},
            ),
          ],
        ),
      );
      final adoptBtn = find.byKey(const ValueKey('todo-refine-adopt'));
      await tester.ensureVisible(adoptBtn);
      await tester.tap(adoptBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('todo-refine-error')), findsOneWidget);
      expect(h.session.todos.byId(todo.id)!.categoryId, isNull);
      expect(h.session.todos.byId(todo.id)!.title, '买苹果和香蕉');

      // 4. Verify zh / en / ja rendering on 320px x 1.8x text scale without overflow.
      for (final lang in ['zh', 'en', 'ja']) {
        await tester.pumpWidget(
          h.buildApp(
            lang: lang,
            home: TodoRefinementSheet(
              target: CaptureRefinementTarget(
                captureId: committed.captureId,
                operationId: committed.operationId,
                items: [
                  CaptureRefinementItem(
                    todoId: todo.id,
                    expectedVersion: 2,
                    title: '买苹果和香蕉',
                  ),
                ],
              ),
              initialKind: TodoRefinementKind.steps,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'overflow in $lang');
      }
    },
  );
}
