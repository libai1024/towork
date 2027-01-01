import 'dart:async';

import 'package:drift/native.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/assist_provider.dart';
import 'package:towork/app/capture/quick_capture_service.dart';
import 'package:towork/app/dependencies.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/core/todo/todo_detail_sheet.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/capture_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/assist/quick_assist.dart';
import 'package:towork/domain/capture/capture_models.dart';
import 'package:towork/domain/models/chat_reply.dart';
import 'package:towork/domain/models/models.dart';
import 'package:towork/domain/repositories/chat_gateway.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/features/quick_capture/quick_capture_page.dart';
import 'package:towork/features/settings/widgets/capture_metrics_sheet.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/shell/quick_assist_app.dart';
import 'package:towork/theme/app_theme.dart';

import '../../support/free/fake_speech.dart';

class _SpyChatGateway implements ChatGateway {
  int requests = 0;

  @override
  Future<ChatReply> respond(String input) async {
    requests++;
    return const ChatReply(text: 'AI 回复');
  }
}

class _FakeAssistHost implements AssistHost {
  _FakeAssistHost([this.initial = const AssistLaunch()]);

  final AssistLaunch initial;
  final StreamController<AssistLaunch> bus =
      StreamController<AssistLaunch>.broadcast(sync: true);

  @override
  Future<AssistLaunch> launch() async => initial;
  @override
  Stream<AssistLaunch> get relaunches => bus.stream;
  @override
  Future<void> close() async {}
  @override
  Future<void> hide(String notice) async {}
  @override
  Future<void> openApp(AssistHandoff handoff, {bool keepPanel = false}) async {}
}

void main() {
  // Match the Asia/Shanghai capture zone regardless of the test host's clock.
  final fixedNow = DateTime.parse('2026-11-02T09:30:00+08:00');
  late FakeSpeechInput speech;

  setUp(() => speech = FakeSpeechInput());
  tearDown(() async {
    AppToast.dismiss();
    await speech.bus.close();
  });

  Future<(AppDatabase, SqliteCaptureStore, LocalWorkspaceSession)>
  openSqliteWorkspace() async {
    final db = AppDatabase(NativeDatabase.memory());
    final commands = SqliteWorkspaceCommandStore(db, clock: () => fixedNow);
    final captures = SqliteCaptureStore(
      db,
      commandStore: commands,
      clock: () => fixedNow,
    );
    final session = LocalWorkspaceSession(commands, await commands.load());
    return (db, captures, session);
  }

  testWidgets(
    'QuickCaptureSheet streams partial previews with zero DB writes, commits multi-item self-correction, clarifies ambiguous time, views/clears raw transcript and undoes',
    (tester) async {
      final (db, capStore, session) = await openSqliteWorkspace();
      final container = ProviderContainer(
        overrides: [
          speechInputProvider.overrideWithValue(speech),
          workspaceNowProvider.overrideWithValue(() => fixedNow),
          captureTimeZoneProvider.overrideWithValue(
            () async => 'Asia/Shanghai',
          ),
          localDatabaseProvider.overrideWith((_) async => db),
          captureStoreProvider.overrideWithValue(capStore),
        ],
      );
      container.read(localWorkspaceSessionProvider.notifier).state = session;
      container.read(todoListProvider);
      container.read(categoryListProvider);

      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationDelegates,
              theme: AppTheme.light,
              home: const Scaffold(
                body: QuickCaptureSheet(
                  source: CaptureSource.todoVoice,
                  autoStartVoice: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final firstId = speech.starts.single;
        speech.emit(firstId, SpeechEventKind.partial, text: '周三交稿');
        await tester.pump();

        // Streaming partial shows candidate preview while SQLite has 0 todos.
        expect(
          find.byKey(const ValueKey('quick-capture-preview-list')),
          findsOneWidget,
        );
        expect(session.todos.snapshot, isEmpty);

        speech.emit(
          firstId,
          SpeechEventKind.finalResult,
          text: '周三交稿，不对，改到周四，再买牛奶',
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('quick-capture-result-card')),
          findsOneWidget,
        );
        expect(session.todos.snapshot, hasLength(2));
        expect(session.todos.snapshot.map((t) => t.title).toSet(), {
          '交稿',
          '买牛奶',
        });

        // Receipt undo removes the entire 2-item batch.
        await tester.tap(find.byKey(const ValueKey('quick-capture-undo-btn')));
        await tester.pumpAndSettle();
        expect(session.todos.snapshot, isEmpty);
        expect(
          find.byKey(const ValueKey('quick-capture-undone-card')),
          findsOneWidget,
        );

        // Capture another: ambiguous time ("明天三点开会") -> clarify -> view & clear raw text.
        await tester.tap(
          find.byKey(const ValueKey('quick-capture-another-btn')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('quick-capture-text-input')),
          '明天三点开会',
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const ValueKey('quick-capture-save-text-btn')),
        );
        await tester.pumpAndSettle();

        expect(session.todos.snapshot, hasLength(1));
        expect(session.todos.snapshot.single.dueAt, isNull);
        expect(
          find.byKey(const ValueKey('quick-capture-clarify-0')),
          findsOneWidget,
        );

        // “明天三点” clarified as 15:00 on the next day in Shanghai.
        await tester.tap(
          find.byKey(const ValueKey('quick-capture-clarify-opt-15-0')),
        );
        await tester.pumpAndSettle();
        final resolvedTodo = session.todos.snapshot.single;
        expect(resolvedTodo.title, '开会');
        expect(
          resolvedTodo.dueAt?.toUtc(),
          DateTime.parse('2026-11-03T15:00:00+08:00'),
        );

        // Open TodoDetailSheet -> verify raw transcript "明天三点开会" -> clear raw transcript.
        await tester.tap(
          find.byKey(ValueKey('quick-capture-edit-${resolvedTodo.id}')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(TodoDetailSheet), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('todo-capture-raw-text')),
          180,
          scrollable: find
              .descendant(
                of: find.byType(TodoDetailSheet),
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Scrollable && w.axisDirection == AxisDirection.down,
                ),
              )
              .first,
          maxScrolls: 10,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('todo-capture-raw-text')),
          findsOneWidget,
        );
        expect(find.textContaining('明天三点开会'), findsWidgets);

        await tester.ensureVisible(
          find.byKey(const ValueKey('todo-capture-clear-raw')),
        );
        await tester.tap(find.byKey(const ValueKey('todo-capture-clear-raw')));
        await tester.pumpAndSettle();
        // Confirm destructive clear dialog.
        await tester.tap(
          find.text(strings.quickCaptureClearTranscriptAction).last,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('todo-capture-raw-cleared')),
          findsOneWidget,
        );
        expect(session.todos.snapshot.single.title, '开会');
      } finally {
        await tester.pumpWidget(const SizedBox());
        container.dispose();
        final cleanup = session.dispose().then((_) => db.close());
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 16));
        await cleanup;
      }
    },
  );

  testWidgets('月度快记与实际生成共享前三期，取消与过期结果均不落库', (tester) async {
    final (db, captures, session) = await openSqliteWorkspace();
    final container = ProviderContainer(
      overrides: [
        speechInputProvider.overrideWithValue(speech),
        workspaceNowProvider.overrideWithValue(() => fixedNow),
        captureTimeZoneProvider.overrideWithValue(() async => 'Asia/Shanghai'),
        localDatabaseProvider.overrideWith((_) async => db),
        captureStoreProvider.overrideWithValue(captures),
      ],
    );
    container.read(localWorkspaceSessionProvider.notifier).state = session;
    try {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            locale: const Locale('zh'),
            localizationsDelegates: appLocalizationDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              body: QuickCaptureSheet(
                source: CaptureSource.todoVoice,
                autoStartVoice: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final id = speech.starts.single;
      const utterance = '每个月 10 号提醒我交房租';
      speech.emit(id, SpeechEventKind.partial, text: utterance);
      await tester.pumpAndSettle();
      for (final date in ['2026/11/10', '2026/12/10', '2027/01/10']) {
        expect(find.text('$date 18:00'), findsOneWidget);
      }
      expect(session.todos.snapshot, isEmpty);
      await tester.tap(find.byKey(const ValueKey('quick-capture-cancel-btn')));
      speech.emit(id, SpeechEventKind.finalResult, text: utterance);
      await tester.pumpAndSettle();
      expect((await session.store.load()).todos, isEmpty);
      expect(
        find.byKey(const ValueKey('quick-capture-result-card')),
        findsNothing,
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      final done = session.dispose().then((_) => db.close());
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 16));
      await done;
    }
  });

  testWidgets(
    'QuickAssist separates share prefill, chat and explicit offline capture',
    (tester) async {
      final spyGateway = _SpyChatGateway();
      final host = _FakeAssistHost(
        const AssistLaunch(source: AssistSource.share, text: '下周五交稿'),
      );
      addTearDown(host.bus.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assistHostProvider.overrideWithValue(host),
            speechInputProvider.overrideWithValue(speech),
            chatGatewayProvider.overrideWithValue(spyGateway),
            workspaceNowProvider.overrideWithValue(() => fixedNow),
            captureTimeZoneProvider.overrideWithValue(
              () async => 'Asia/Shanghai',
            ),
          ],
          child: const QuickAssistApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byKey(const ValueKey('quick-assist-capture'))),
      );
      final initialTodoCount = container.read(todoListProvider).length;

      // Share prefill alone makes 0 model calls and 0 todo commits.
      expect(spyGateway.requests, 0);
      expect(container.read(todoListProvider), hasLength(initialTodoCount));

      // Tapping explicit Quick Capture commits locally with 0 model gateway requests.
      await tester.tap(find.byKey(const ValueKey('quick-assist-capture')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('quick-capture-save-text-btn')),
      );
      await tester.pumpAndSettle();

      expect(spyGateway.requests, 0);
      expect(container.read(todoListProvider), hasLength(initialTodoCount + 1));
      expect(container.read(todoListProvider).first.title, '交稿');
    },
  );

  testWidgets(
    'V3 QuickCaptureEntryController deduplicates requestId, waits for interactive state, and clears on permission denial',
    (tester) async {
      final entry = QuickCaptureEntryController(initiallyInteractive: false);
      const intent = QuickCaptureIntent(
        requestId: 'v3_req_1',
        source: CaptureSource.systemShortcut,
        autoStartVoice: true,
      );
      expect(
        entry.submitIntent(intent),
        QuickCaptureConsumeResult.awaitingInteractive,
      );
      expect(entry.submitIntent(intent), QuickCaptureConsumeResult.duplicate);
      // While non-interactive, claiming returns null (no background mic!).
      expect(entry.claimPending(), isNull);

      entry.setInteractive(true);
      speech.capabilities = SpeechCapabilities(
        available: true,
        authorized: false,
        locales: const [],
        onDeviceSupported: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            speechInputProvider.overrideWithValue(speech),
            quickCaptureEntryProvider.overrideWith((_) => entry),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationDelegates,
            theme: AppTheme.light,
            home: const QuickCapturePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(speech.starts, isEmpty);
      expect(
        find.byKey(const ValueKey('quick-capture-open-settings')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('quick-capture-use-text')),
        findsOneWidget,
      );
      expect(entry.state.pending, isNull);
    },
  );

  testWidgets(
    'V1 3.2 CaptureMetricsSheet displays 9/10 first-pass and 1/10 undo without raw utterances',
    (tester) async {
      final summary = CaptureMetricsSummary(
        overall: CaptureSourceMetrics(
          source: null,
          validCaptures: 10,
          firstPassSucceeded: 9,
          committedOperations: 10,
          undoneOperations: 1,
          latenciesMs: const [18, 22, 24, 30],
          cancelledCount: 2,
          interruptedCount: 1,
          failureCounts: const {CaptureFailureReason.storageFailure: 1},
        ),
        bySource: {
          for (final s in CaptureSource.values)
            s: CaptureSourceMetrics(
              source: s,
              validCaptures: s == CaptureSource.todoVoice ? 10 : 0,
              firstPassSucceeded: s == CaptureSource.todoVoice ? 9 : 0,
              committedOperations: s == CaptureSource.todoVoice ? 10 : 0,
              undoneOperations: s == CaptureSource.todoVoice ? 1 : 0,
              latenciesMs: s == CaptureSource.todoVoice ? const [22] : const [],
            ),
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            captureMetricsSummaryProvider.overrideWith((_) async => summary),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationDelegates,
            theme: AppTheme.light,
            home: const Scaffold(body: CaptureMetricsSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('9/10'), findsWidgets);
      expect(find.textContaining('1/10'), findsWidgets);
      expect(
        find.byKey(const ValueKey('capture-metrics-overall')),
        findsOneWidget,
      );
    },
  );
}
