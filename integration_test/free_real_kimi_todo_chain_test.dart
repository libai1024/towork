import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:towork/app/free_workspace_bootstrap.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/local_chat_runtime.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/workspace_state.dart';
import 'package:towork/app/model_transmission.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/app_preferences_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/ai/agent_run.dart';
import 'package:towork/domain/ai/approval_choice.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/chat/local_chat.dart';
import 'package:towork/domain/chat/todo_panel.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/app/chat/chat_view_model.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/main.dart';

import '../test/support/free/fake_model_gateway.dart';
import 'fixtures/android_relay_probe.dart';
import 'fixtures/android_relay_table.dart';

/// Live verification of the basic todo chain. Opt-in only so the default
/// test entry never spends paid quota: run with
///   TOWORK_REAL_KIMI=1 flutter test integration_test/free_real_kimi_todo_chain_test.dart -d macos
/// Android uses tool/verify_android_relay.sh on a clean emulator. Only
/// synthetic tasks and a dedicated, limited test credential may be used.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final appleTest =
      Platform.isIOS && const bool.fromEnvironment('TOWORK_IOS_DEEPSEEK_TEST');
  final relay = AndroidRelayProbe.enabled ? AndroidRelayProbe() : null;
  final tables =
      relay != null &&
      const String.fromEnvironment('TOWORK_RELAY_SCENARIO') == 'tables';
  final enabled =
      relay != null ||
      appleTest ||
      Platform.environment['TOWORK_REAL_KIMI'] == '1';
  testWidgets(
    tables
        ? 'live table approval, refresh, partial decisions, reopen and undo'
        : 'live model chat UI drives todo create, edit, query, complete, delete confirm and undo',
    (tester) async {
      if (!enabled) {
        // Not a failure: this suite is deliberately excluded from CI.
        return;
      }
      final env = <String, String>{...Platform.environment};
      // The test runs inside the launched app whose working directory is not
      // the repo root; resolve the private .env from an explicit root or by
      // walking up from the cwd looking for the project.
      final roots = <String?>[
        env['TOWORK_PROJECT_ROOT'],
        Directory.current.path,
        for (
          var dir = Directory.current.parent;
          dir.path != dir.parent.path;
          dir = dir.parent
        )
          dir.path,
      ];
      for (final root in appleTest || relay != null ? <String?>[] : roots) {
        if (root == null) continue;
        final envFile = File('$root/.env');
        if (!await envFile.exists()) continue;
        for (final line in await envFile.readAsLines()) {
          if (line.startsWith('#')) continue;
          final separator = line.indexOf('=');
          if (separator > 0) {
            env.putIfAbsent(
              line.substring(0, separator).trim(),
              () => line.substring(separator + 1).trim(),
            );
          }
        }
        break;
      }
      final apiKey = relay != null
          ? await relay.receive()
          : appleTest
          ? await _simulatorTestKey()
          : env['KIMI_API_KEY']?.trim();
      if (apiKey == null || apiKey.isEmpty) {
        fail('KIMI_API_KEY missing from environment or private .env');
      }
      final model = relay != null
          ? AndroidRelayProbe.model
          : appleTest
          ? 'deepseek-flash'
          : env['KIMI_CODE_MODEL']?.trim().isNotEmpty == true
          ? env['KIMI_CODE_MODEL']!.trim()
          : 'kimi-for-coding';
      final support = await getApplicationSupportDirectory();
      final directory = await Directory(
        '${support.path}/real-kimi-${DateTime.now().microsecondsSinceEpoch}',
      ).create();
      final file = File('${directory.path}/real.sqlite');
      final vault = FakeKeyVault();
      final gateway = createPlatformModelGateway();
      AppDatabase? db;
      ProviderContainer? container;
      final log = <String>[];

      List<LocalChatTurn> turns() =>
          container!
              .read(localChatRuntimeProvider)!
              .projection
              .data
              .turns
              .toList()
            ..sort((a, b) => a.position.compareTo(b.position));
      // Positions restart per session; always judge the active conversation.
      AgentRun latest() {
        final sessionId = container!.read(currentSessionIdProvider);
        final inSession =
            turns().where((t) => t.sessionId == sessionId).toList()
              ..sort((a, b) => a.position.compareTo(b.position));
        return (inSession.isEmpty ? turns() : inSession).last.run;
      }

      List<Todo> todos() => container!.read(todoListProvider);

      Future<void> until(
        bool Function() condition, {
        Duration limit = const Duration(seconds: 150),
        String stage = '',
      }) async {
        final watch = Stopwatch()..start();
        while (!condition() && watch.elapsed < limit) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final runtime = container?.read(localChatRuntimeProvider);
        final statuses = runtime?.projection.data.turns
            .map((t) => t.run.status.name)
            .join(',');
        final hasTurns =
            runtime != null && runtime.projection.data.turns.isNotEmpty;
        final lastFailure = !hasTurns
            ? ''
            : '; lastFailure=${latest().failureCode}';
        expect(
          condition(),
          isTrue,
          reason:
              'stage=$stage; generating='
              '${container?.read(chatViewModelProvider).isGenerating}; error='
              '${container?.read(chatViewModelProvider).error.runtimeType}; '
              'turns=$statuses$lastFailure',
        );
        await tester.pumpAndSettle();
      }

      Future<void> open({
        bool initial = false,
        String permission = 'auto',
      }) async {
        final current = AppDatabase.background(file);
        db = current;
        final settings = ModelSettingsService(current, vault, gateway);
        if (initial && relay != null) {
          await relay.configure(current, settings, apiKey);
        } else if (initial) {
          await settings.save(
            profile: ModelProfile(
              model: model,
              product: appleTest
                  ? ProviderKind.deepseek
                  : ProviderKind.kimiCode,
              disableThinking: true,
            ),
            expectedVersion: 0,
            newKey: apiKey,
          );
        }
        final prefs = SqliteAppPreferencesStore(current);
        if (initial) {
          final old = await prefs.loadOrCreate();
          await prefs.update({
            'permission': permission,
            'input_mode': 'keyboard',
            if (relay != null) 'language': 'zh',
          }, expectedVersion: old.version);
        }
        container = ProviderContainer(
          overrides: [
            localDatabaseProvider.overrideWith((ref) async => current),
            modelSettingsServiceProvider.overrideWith((ref) async => settings),
          ],
        );
        final application = UncontrolledProviderScope(
          container: container!,
          child: const FreeWorkspaceBootstrap(child: ToWorkApp()),
        );
        await tester.pumpWidget(relay?.wrap(application) ?? application);
        await until(
          () => container!.read(localChatRuntimeProvider) != null,
          stage: 'bootstrap',
        );
      }

      Future<void> close() async {
        await tester.pumpWidget(const SizedBox());
        container?.dispose();
        container = null;
        await db?.close();
        db = null;
      }

      Future<void> record(String stage, AgentRun run) async {
        log.add(
          jsonEncode({
            'stage': stage,
            'status': run.status.name,
            'rounds': run.round,
            'receipts': run.receipts.length,
            'usage': run.usage,
          }),
        );
        stdout.writeln('Verified stage: $stage (${run.status.name})');
        if (relay != null) {
          await relay.screenshot(tester, stage);
          return;
        }
        // Device stdout is not forwarded by `flutter test`; persist evidence
        // next to the app support dir so the runner can read it afterwards.
        unawaited(
          File('${support.path}/real-kimi-acceptance.json')
              .writeAsString('${log.join('\n')}\n'),
        );
      }

      Future<void> send(
        String text, {
        required AgentRunStatus expectStatus,
        required String stage,
      }) async {
        final before = turns().length;
        final input = find.byKey(const ValueKey('chat-text-input'));
        // On phones the transparent hold-to-talk target receives the
        // first tap and focuses the keyboard underneath.
        await tester.tapAt(tester.getCenter(input));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
        await tester.enterText(input, text);
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.send);
        if (relay != null) FocusManager.instance.primaryFocus?.unfocus();
        await until(
          () =>
              !container!.read(chatViewModelProvider).isGenerating &&
              (turns().length > before ||
                  container!.read(chatViewModelProvider).error != null),
          stage: stage,
        );
        expect(turns().length, greaterThan(before), reason: stage);
        if (relay != null &&
            latest().failureCode == 'model_outputLimit' &&
            latest().receipts.isEmpty) {
          // Exercise the visible retry action once, before any mutation.
          final failed = latest();
          await record('output-limit', failed);
          final retry = find.text(strings.retry).last;
          await tester.ensureVisible(retry);
          await tester.tap(retry);
          await until(
            () =>
                !container!.read(chatViewModelProvider).isGenerating &&
                latest().revision > failed.revision,
            stage: '$stage-retry',
          );
          expect(latest().id, failed.id);
          expect(turns().length, before + 1);
        }
        expect(
          latest().status,
          expectStatus,
          reason: '$stage: ${latest().failureCode}',
        );
        await record(stage, latest());
      }

      Future<void> accept({required String stage}) async {
        if (relay != null) {
          final call =
              (latest().proposal!['calls'] as List).single as JsonObject;
          final deleting = stage == 'delete';
          expect(call['name'], deleting ? 'todo_delete' : 'todo_create');
          final preview = approvalChoice(call, rejected: false);
          expect(preview['title'], deleting ? '整理周会纪要' : '核对下周排期');
        }
        final button = find.byKey(const ValueKey('agent-approve')).last;
        await tester.ensureVisible(button);
        await tester.tap(button);
        await until(
          () =>
              !container!.read(chatViewModelProvider).isGenerating &&
              latest().status == AgentRunStatus.succeeded,
          stage: stage,
        );
        await record('$stage-accept', latest());
      }

      try {
        // Tier: 智能确认 — create/edit/complete auto-execute, delete confirms.
        await open(initial: true, permission: tables ? 'auto' : 'askOnChange');
        if (appleTest) {
          final profile = ModelProfile(
            model: model,
            product: ProviderKind.deepseek,
          );
          await platformModelAuthorization(
            profile.completionsUri.origin,
            profile.descriptor.label,
          );
        }
        await relay?.screenshot(tester, 'start');
        if (tables) {
          await verifyRelayTable(
            tester: tester,
            database: () => db!,
            latest: latest,
            turns: turns,
            idle: () => !container!.read(chatViewModelProvider).isGenerating,
            reopen: () async {
              await close();
              await open();
            },
            send: send,
            until: until,
            record: record,
          );
        } else {
          const title = '整理周会纪要';
          await send(
            '请直接调用工具创建一条待办：标题为「$title」，备注为「补充项目进度」。不要向我确认。',
            expectStatus: AgentRunStatus.succeeded,
            stage: 'create',
          );
          await until(
            () => todos().any((t) => t.title == title),
            stage: 'create-visible',
          );
          final created = todos().singleWhere((t) => t.title == title);
          expect(created.note, contains('补充项目进度'));

          await send(
            '请把「$title」的备注改为「同步给设计组」。直接执行，不要确认。',
            expectStatus: AgentRunStatus.succeeded,
            stage: 'edit',
          );
          await until(
            () => todos().singleWhere((t) => t.title == title).note == '同步给设计组',
            stage: 'edit-visible',
          );

          await send(
            relay == null
                ? '我现在有哪些待办？请只列出标题清单，不要调用写入工具。'
                : '用 show_todo_list 展示我的全部待办清单，范围选 all。只查清单，不改数据。',
            expectStatus: AgentRunStatus.succeeded,
            stage: 'query',
          );
          expect(todos().length, 1);
          if (relay != null) {
            final turn = turns().singleWhere((t) => t.run.id == latest().id);
            final panel = todoPanelsFromHistory(
              turn.run.history,
              turn.historyStart,
            ).values.single;
            expect(panel.sections.expand((s) => s.todoIds), [created.id]);
            expect(turn.run.receipts, isEmpty);
          }

          await send(
            '请把「$title」标记为完成。直接执行，不要确认。',
            expectStatus: AgentRunStatus.succeeded,
            stage: 'complete',
          );
          await until(
            () =>
                todos().singleWhere((t) => t.title == title).status ==
                TodoStatus.done,
            stage: 'complete-visible',
          );

          // Smart tier: deletion must wait for explicit approval.
          final turnsBeforeDelete = turns().length;
          await send(
            '请删除待办「$title」。直接调用删除工具。',
            expectStatus: AgentRunStatus.awaitingConfirmation,
            stage: 'delete-propose',
          );
          expect(todos().length, 1, reason: 'smart tier must not delete yet');
          expect(turns().length, turnsBeforeDelete + 1);
          if (relay != null) {
            final deletion =
                (latest().proposal!['calls'] as List).single as Map;
            expect((deletion['before'] as Map)['id'], created.id);
          }
          await accept(stage: 'delete');
          await until(() => todos().isEmpty, stage: 'delete-visible');

          // Undo restores the deleted todo locally, without another model call.
          final callsBeforeUndo = turns().length;
          // Earlier succeeded runs also expose undo buttons; take the newest.
          final compactUndo = find.byTooltip(
            strings.undoAllChangesInThisRequest,
          );
          final undo =
              (compactUndo.evaluate().isNotEmpty
                      ? compactUndo
                      : find.text(strings.undo))
                  .last;
          await tester.ensureVisible(undo);
          await tester.tap(undo);
          await until(
            () => todos().any((t) => t.title == title),
            stage: 'undo-visible',
          );
          expect(turns().length, callsBeforeUndo, reason: 'undo is local only');
          await relay?.screenshot(tester, 'undo');

          // Kill and reopen: committed state survives without extra model calls.
          final callsBeforeReopen = turns().length;
          await close();
          await open();
          await until(
            () =>
                todos().any((t) => t.title == title) &&
                turns().length == callsBeforeReopen,
            stage: 'reopen',
          );

          if (relay != null) {
            final restored = todos().single;
            expect(restored.id, created.id);
            expect(restored.status, TodoStatus.done);
            expect(restored.note, '同步给设计组');
          }

          // Tier: 总是询问 — even a create must wait for approval. Persisting the
          // preference and remounting keeps the tier read explicit.
          final turnsBeforeAskAll = turns().length;
          final prefs = SqliteAppPreferencesStore(db!);
          final old = await prefs.loadOrCreate();
          await prefs.update({
            'permission': 'askAll',
          }, expectedVersion: old.version);
          await close();
          await open();
          await until(
            () => turns().length == turnsBeforeAskAll,
            stage: 'askall-reopen',
          );
          await send(
            '请直接调用工具创建一条标题为「核对下周排期」的待办。不要向我确认。',
            expectStatus: AgentRunStatus.awaitingConfirmation,
            stage: 'askall-propose',
          );
          expect(
            todos().where((t) => t.title == '核对下周排期'),
            isEmpty,
            reason: 'askAll tier must not write before approval',
          );
          await accept(stage: 'askall');
          await until(
            () => todos().any((t) => t.title == '核对下周排期'),
            stage: 'askall-visible',
          );
          if (relay != null) {
            expect(
              todos().map((t) => t.title),
              unorderedEquals([title, '核对下周排期']),
            );
            expect(
              (await SqliteWorkspaceCommandStore(db!).load()).dataTables,
              isEmpty,
            );
          }
        }

        // Free failure path: unreadable credential keeps the input and shows
        // a readable error instead of a half-sent request.
        final committed = turns().length;
        vault.failRead = true;
        final input = find.byKey(const ValueKey('chat-text-input'));
        if (relay != null) {
          await tester.tapAt(tester.getCenter(input));
          await tester.pumpAndSettle();
        }
        await tester.enterText(input, '这条不应发送');
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.send);
        if (relay != null) FocusManager.instance.primaryFocus?.unfocus();
        await until(
          () =>
              !container!.read(chatViewModelProvider).isGenerating &&
              container!.read(chatViewModelProvider).error != null,
          stage: 'credential-error',
        );
        expect((tester.widget<TextField>(input)).controller!.text, '这条不应发送');

        expect(turns().length, committed);
        expect(
          find.text(strings.secureStorageIsUnavailableUnlockTheDevice),
          findsOneWidget,
        );
        stdout.writeln('--- live model acceptance log ---');
        for (final line in log) {
          stdout.writeln(line);
        }
        stdout.writeln('--------------------------------');
        if (relay != null) {
          await relay.screenshot(tester, 'credential-error');
        } else {
          await File('${support.path}/real-kimi-acceptance.json')
              .writeAsString('${log.join('\n')}\n');
        }
        expect(tester.takeException(), isNull);
      } catch (_) {
        try {
          await relay?.screenshot(tester, 'failure');
        } catch (_) {
          // Preserve the original failure if the view was already unmounted.
        }
        rethrow;
      } finally {
        try {
          gateway.close();
          await close();
          await directory.delete(recursive: true);
        } finally {
          await relay?.export(log);
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 15)),
  );
}

/// The host writes a one-use credential into the isolated simulator's tmp folder.
/// Nothing secret is passed to the compiler or test runner command line.
Future<String> _simulatorTestKey() async {
  final marker = File('${Directory.systemTemp.path}/towork-live-ready');
  final secret = File('${Directory.systemTemp.path}/towork-live-key');
  await marker.create();
  try {
    final limit = Stopwatch()..start();
    while (!await secret.exists() &&
        limit.elapsed < const Duration(minutes: 4)) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return (await secret.readAsString()).trim();
  } finally {
    if (await secret.exists()) await secret.delete();
    if (await marker.exists()) await marker.delete();
  }
}
