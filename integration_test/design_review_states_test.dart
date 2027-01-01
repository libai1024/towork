import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:towork/app/chat/chat_view_model.dart';
import 'package:towork/app/free_workspace_bootstrap.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/memory_persistence_provider.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/routes.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/repositories/memory_persistence.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/router.dart';

import '../test/support/free/fake_model_gateway.dart';
import 'support/approval_chat.dart';
import 'support/visual_audit_capture.dart';

/// Proposal stays pending. Never dispatch a real model request or execute a tool.
class _PreviewModel implements ModelGateway {
  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    yield ModelCompleted(
      assistantMessage: {
        'role': 'assistant',
        'content': '可以分成两件事，先核对预算，再发出评审邀请。',
        'tool_calls': [
          for (final title in ['核对项目预算', '发出评审邀请'])
            {
              'id': title == '核对项目预算' ? 'budget' : 'review',
              'type': 'function',
              'function': {
                'name': 'todo_create',
                'arguments': jsonEncode({'title': title}),
              },
            },
        ],
      },
      finishReason: 'tool_calls',
    );
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('chat approvals, draft menu and memory inbox in both themes', (
    tester,
  ) async {
    final root = await getApplicationSupportDirectory();
    final folder = await Directory(
      '${root.path}/visual-audit-${DateTime.now().microsecondsSinceEpoch}',
    ).create();
    final db = AppDatabase.background(File('${folder.path}/review.sqlite'));
    final settings = ModelSettingsService(db, FakeKeyVault(), _PreviewModel());
    await settings.save(
      profile: ModelProfile(product: ProviderKind.kimiCode, model: 'kimi-k3'),
      newKey: 'local-review-fixture',
      expectedVersion: 0,
    );
    final preferences = SqliteAppPreferencesStore(db);
    await preferences.update({
      'language': 'zh',
      'permission': 'askAll',
      'input_mode': 'keyboard',
    }, expectedVersion: (await preferences.loadOrCreate()).version);
    final state = ProviderContainer(
      overrides: [
        localDatabaseProvider.overrideWith((ref) async => db),
        modelSettingsServiceProvider.overrideWith((ref) async => settings),
      ],
    );
    final key = GlobalKey();
    final shots = <String, String>{};
    binding.reportData = {'screenshots': shots};
    Finder keyed(String value) => find.byKey(ValueKey(value));
    Future<void> bothThemes(String scene, Finder target) async {
      for (final theme in [ThemeMode.light, ThemeMode.dark]) {
        state.read(themeModeProvider.notifier).state = theme;
        await tester.pumpAndSettle();
        expect(target, findsOneWidget);
        expect(tester.takeException(), isNull, reason: scene);
        debugPrint('AUDIT ${Platform.operatingSystem} ${theme.name} $scene');
        await captureAuditFrame(
          boundaryKey: key,
          platform: Platform.operatingSystem,
          scene: scene,
          theme: theme,
          shots: shots,
          auditDir: folder,
        );
      }
    }

    try {
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: UncontrolledProviderScope(
            container: state,
            child: const FreeWorkspaceBootstrap(child: ToWorkApp()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await sendApprovalPrompt(tester, '把项目评审前要做的两件事加进待办。');
      for (var n = 0; n < 200; n++) {
        final turns = state
            .read(localChatRuntimeProvider)
            ?.projection
            .data
            .turns;
        if (turns != null &&
            turns.isNotEmpty &&
            turns.last.run.status == AgentRunStatus.awaitingConfirmation &&
            !state.read(chatViewModelProvider).isGenerating) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      await bothThemes('conversation', keyed('agent-select-budget'));
      final field = keyed('chat-text-input');
      const draft = '再补一项，整理上次评审的反馈。';
      await tester.tapAt(tester.getCenter(field));
      await tester.pumpAndSettle();
      await tester.enterText(field, draft);
      await tester.pumpAndSettle();
      final editor = tester.widget<TextField>(field).controller!;
      expect(editor.text, draft, reason: 'typed draft');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(editor.text, draft, reason: 'after dismissing keyboard');
      await tester.tap(keyed('add-attachment'));
      await tester.pumpAndSettle();
      await bothThemes('composer', keyed('composer-model-menu'));
      expect(find.text('草稿  $draft'), findsOneWidget);
      expect(editor.text, draft, reason: 'after theme changes');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(keyed('composer-model-menu'), findsNothing);
      expect(tester.widget<TextField>(field).controller, same(editor));
      expect(editor.text, draft, reason: 'after closing menu');
      expect(state.read(todoListProvider), isEmpty);
      final pending = await state.read(memoryPersistenceProvider.future);
      for (final content in ['周报开头先写结论和本周风险。', '评审会议安排在周三下午。']) {
        await pending!.remember(
          content: content,
          kindId: 'preference',
          source: MemoryPersistSource.ai,
        );
      }
      final vault = await state.read(memoryVaultProvider.future);
      await vault!.load();
      state.read(appRouterProvider).go(AppRoutes.memory);
      await tester.pumpAndSettle();
      await tester.tap(keyed('memory-open-inbox-banner'));
      await tester.pumpAndSettle();
      await bothThemes('memory-inbox', keyed('memory-inbox-list'));
      expect(shots.length, 6);
    } finally {
      await tester.pumpWidget(const SizedBox());
      state.dispose();
      await db.close();
      if (!const bool.fromEnvironment('DEVICE_SCREENSHOTS')) {
        await folder.delete(recursive: true);
      }
    }
  });
}
