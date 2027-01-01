import 'dart:async';

import 'package:drift/native.dart' show NativeDatabase;
import 'package:flutter/material.dart';
import 'package:towork/app/capture/quick_capture_service.dart';
import 'package:towork/app/local_database_provider.dart';
import 'package:towork/app/notification_provider.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/assist_provider.dart';
import 'package:towork/app/chat_bootstrap_provider.dart';
import 'package:towork/app/free_workspace_bootstrap.dart';
import 'package:towork/app/local_profile_provider.dart';
import 'package:towork/app/providers.dart' show todoListProvider;
import 'package:towork/app/speech_provider.dart';
import 'package:towork/app/today_widget_entry_provider.dart';
import 'package:towork/app/voice_shortcuts/voice_shortcut_coordinator.dart';
import 'package:towork/app/workspace_command_provider.dart';
import 'package:towork/core/capture/voice_shortcut_guide_card.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/platform/today_widget_entry.dart';
import 'package:towork/domain/assist/quick_assist.dart';
import 'package:towork/domain/settings/local_profile.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/domain/voice_shortcuts/voice_shortcut.dart';
import 'package:towork/features/todo/todo_list_page.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/main.dart';
import 'package:towork/shell/quick_assist_app.dart';

import '../../support/free/fake_speech.dart';
import '../../support/free/fake_workspace.dart';

class _FixtureProfileStore implements LocalProfileStore {
  final _profile = LocalProfile(
    id: 'fixture',
    nickname: '测试用户',
    version: 1,
    createdAt: DateTime.utc(2026, 12, 29),
  );

  @override
  Future<LocalProfile> loadOrCreateProfile() async => _profile;

  @override
  Future<LocalProfile> renameProfile(
    String name, {
    required int expectedVersion,
  }) async => _profile;
}

class _TestVoiceBridge implements VoiceShortcutEntryBridge {
  @override
  bool get supported => true;

  final bus = StreamController<void>.broadcast(sync: true);
  VoiceShortcutRequest? pending;
  final acknowledged = <String>[];

  void emit(VoiceShortcutRequest request) {
    pending = request;
    bus.add(null);
  }

  @override
  Stream<void> get signals => bus.stream;

  @override
  Future<VoiceShortcutRequest?> takePending() async {
    final next = pending;
    pending = null;
    return next;
  }

  @override
  Future<void> acknowledge(String requestId) async {
    acknowledged.add(requestId);
  }

  @override
  void dispose() {
    unawaited(bus.close());
  }
}

class _TestAssistHost implements AssistHost, AssistLaunchReceipt {
  _TestAssistHost(this.initial);

  AssistLaunch initial;
  final again = StreamController<AssistLaunch>.broadcast(sync: true);
  final acknowledged = <String>[];
  final events = <String>[];

  @override
  Future<AssistLaunch> launch() async => initial;

  @override
  Stream<AssistLaunch> get relaunches => again.stream;

  @override
  Future<void> acknowledgeLaunch(String requestId) async {
    acknowledged.add(requestId);
  }

  @override
  Future<void> close() async => events.add('close');

  @override
  Future<void> hide(String notice) async => events.add('hide');

  @override
  Future<void> openApp(AssistHandoff handoff, {bool keepPanel = false}) async =>
      events.add('open');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeSpeechInput speech;
  late _TestVoiceBridge voiceBridge;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    speech = FakeSpeechInput();
    voiceBridge = _TestVoiceBridge();
  });

  tearDown(() async {
    AppToast.dismiss();
    voiceBridge.dispose();
    await speech.bus.close();
    messenger.setMockMethodCallHandler(TodayWidgetEntry.iosChannel, null);
    messenger.setMockMethodCallHandler(TodayWidgetEntry.androidChannel, null);
  });

  Future<ProviderContainer> mountMainApp(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationCoordinatorProvider.overrideWithValue(null),
          todayWidgetHostProvider.overrideWith(
            (_) => TodayWidgetEntry(
              supported: true,
              channel: TodayWidgetEntry.androidChannel,
            ),
          ),
          localDatabaseProvider.overrideWith((_) async => db),
          localChatLoaderProvider.overrideWith((ref) async => null),
          appPreferencesStoreProvider.overrideWith(
            (ref) async => FixturePreferencesStore(),
          ),
          workspaceCommandStoreProvider.overrideWith(
            (ref) async => SqliteWorkspaceCommandStore(db),
          ),
          localProfileStoreProvider.overrideWith(
            (ref) async => _FixtureProfileStore(),
          ),
          speechInputProvider.overrideWithValue(speech),
          captureTimeZoneProvider.overrideWithValue(
            () async => 'Asia/Shanghai',
          ),
          voiceShortcutEntryBridgeProvider.overrideWithValue(voiceBridge),
        ],
        child: const FreeWorkspaceBootstrap(child: ToWorkApp()),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(ToWorkApp)));
  }

  for (final source in [
    VoiceShortcutSource.iosAppIntent,
    VoiceShortcutSource.iosControlCenter,
  ]) {
    testWidgets(
      '${source.wire} waits for unlock, shows stop/cancel, and commits offline once',
      (tester) async {
        // Inactive is a locked, non-interactive state that still allows frames.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        voiceBridge.pending = VoiceShortcutRequest(
          requestId: 'ios_lock_1',
          source: source,
        );

        final container = await mountMainApp(tester);
        // Locked / backgrounded host must never start microphone capture.
        expect(speech.starts, isEmpty);
        expect(
          find.byKey(const ValueKey('quick-capture-recording-banner')),
          findsNothing,
        );

        // User unlocks device and ToWork enters interactive foreground.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        expect(speech.starts, hasLength(1));
        expect(voiceBridge.acknowledged, ['ios_lock_1']);
        expect(
          find.byKey(const ValueKey('quick-capture-recording-banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('quick-capture-finish-btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('quick-capture-cancel-btn')),
          findsOneWidget,
        );

        // Duplicate delivery of the same request ID does not start a second session.
        voiceBridge.emit(
          VoiceShortcutRequest(requestId: 'ios_lock_1', source: source),
        );
        await tester.pumpAndSettle();
        expect(speech.starts, hasLength(1));

        final firstCaptureId = speech.starts.single;
        speech.emit(firstCaptureId, SpeechEventKind.partial, text: '整理月度报销单');
        await tester.pump();
        expect(find.text('整理月度报销单'), findsWidgets);

        speech.emit(
          firstCaptureId,
          SpeechEventKind.finalResult,
          text: '整理月度报销单',
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('quick-capture-result-card')),
          findsOneWidget,
        );
        final created = container
            .read(todoListProvider)
            .where((t) => t.title.contains('整理月度报销单'))
            .toList();
        expect(created, hasLength(1));

        // Undo reverts the offline save cleanly.
        await tester.tap(find.byKey(const ValueKey('quick-capture-undo-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('quick-capture-undone-card')),
          findsOneWidget,
        );
        expect(
          container
              .read(todoListProvider)
              .where((t) => t.title.contains('整理月度报销单')),
          isEmpty,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 10));
      },
    );

    testWidgets(
      '${source.wire} active cancel stops microphone immediately without saving any task',
      (tester) async {
        final container = await mountMainApp(tester);
        final beforeCount = container.read(todoListProvider).length;

        voiceBridge.emit(
          VoiceShortcutRequest(requestId: 'ios_intent_cancel', source: source),
        );
        await tester.pumpAndSettle();
        expect(speech.starts, hasLength(1));
        final captureId = speech.starts.single;

        await tester.tap(
          find.byKey(const ValueKey('quick-capture-cancel-btn')),
        );
        await tester.pumpAndSettle();

        expect(speech.cancels, contains(captureId));
        // Late final transcript after cancel must be ignored.
        speech.emit(captureId, SpeechEventKind.finalResult, text: '取消后的迟到文本');
        await tester.pumpAndSettle();
        expect(container.read(todoListProvider).length, beforeCount);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 10));
      },
    );
  }

  testWidgets(
    'permission denial prevents recording, never auto-resumes on Settings return, and supports text fallback',
    (tester) async {
      speech.capabilities = SpeechCapabilities(
        available: true,
        authorized: false,
        locales: const ['zh-CN', 'en-US'],
        onDeviceSupported: true,
      );

      final container = await mountMainApp(tester);
      voiceBridge.emit(
        const VoiceShortcutRequest(
          requestId: 'ios_denied_flow',
          source: VoiceShortcutSource.iosAppIntent,
        ),
      );
      await tester.pumpAndSettle();

      // Permission denied: zero microphone starts.
      expect(speech.preparations, 1);
      expect(speech.starts, isEmpty);
      expect(
        find.byKey(const ValueKey('quick-capture-open-settings')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('quick-capture-open-settings')),
      );
      await tester.pumpAndSettle();
      expect(speech.settingsOpenCount, 1);

      // User goes to OS Settings, enables Microphone, and returns to ToWork.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.idle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      speech.capabilities = SpeechCapabilities(
        available: true,
        authorized: true,
        locales: const ['zh-CN', 'en-US'],
        onDeviceSupported: true,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      // Returning from OS Settings MUST NOT automatically start recording.
      expect(speech.starts, isEmpty);
      expect(
        find.byKey(const ValueKey('voice-shortcut-return-paused-notice')),
        findsOneWidget,
      );

      // User chooses manual text quick capture fallback and saves offline.
      await tester.enterText(
        find.byKey(const ValueKey('quick-capture-text-input')),
        '给客户回电话',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('quick-capture-save-text-btn')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('quick-capture-result-card')),
        findsOneWidget,
      );
      expect(
        container.read(todoListProvider).any((t) => t.title.contains('给客户回电话')),
        isTrue,
      );
      expect(speech.starts, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'degraded host without speech recognizer falls back to manual text quick capture',
    (tester) async {
      speech.capabilities = SpeechCapabilities(
        available: false,
        authorized: false,
        locales: const [],
        onDeviceSupported: false,
      );

      final container = await mountMainApp(tester);
      voiceBridge.emit(
        const VoiceShortcutRequest(
          requestId: 'degraded_host_1',
          source: VoiceShortcutSource.iosAppIntent,
        ),
      );
      await tester.pumpAndSettle();

      expect(speech.starts, isEmpty);
      expect(
        find.byKey(const ValueKey('voice-shortcut-unsupported-notice')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey('quick-capture-text-input')),
        '提交季度预算',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('quick-capture-save-text-btn')),
      );
      await tester.pumpAndSettle();

      expect(
        container.read(todoListProvider).any((t) => t.title.contains('提交季度预算')),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'Android voice capture widget starts one offline capture and ignores duplicate/rebuilt intents while Today still opens Today',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final host = _TestAssistHost(
        const AssistLaunch(
          source: AssistSource.captureWidget,
          voice: true,
          quickCapture: true,
          requestId: 'and_widget_1',
        ),
      );
      addTearDown(host.again.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assistHostProvider.overrideWithValue(host),
            speechInputProvider.overrideWithValue(speech),
            captureTimeZoneProvider.overrideWithValue(
              () async => 'Asia/Shanghai',
            ),
            voiceShortcutEntryBridgeProvider.overrideWithValue(voiceBridge),
          ],
          child: const QuickAssistApp(),
        ),
      );
      await tester.pumpAndSettle();

      // One-tap Android widget opens QuickCaptureSheet and starts mic once.
      expect(speech.starts, hasLength(1));
      expect(host.acknowledged, ['and_widget_1']);
      expect(
        find.byKey(const ValueKey('quick-capture-recording-banner')),
        findsOneWidget,
      );

      // Duplicate relaunch or recreated Activity carrying the same requestId is ignored.
      host.again.add(
        const AssistLaunch(
          source: AssistSource.captureWidget,
          voice: true,
          quickCapture: true,
          requestId: 'and_widget_1',
        ),
      );
      host.again.add(
        const AssistLaunch(
          source: AssistSource.captureWidget,
          voice: false,
          quickCapture: true,
          requestId: 'and_widget_1',
          alreadyConsumed: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(speech.starts, hasLength(1));

      speech.emit(
        speech.starts.single,
        SpeechEventKind.finalResult,
        text: '买咖啡豆',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('quick-capture-result-card')),
        findsOneWidget,
      );

      // Tear down panel and verify Today widget still routes main app to Today list without touching mic.
      speech.starts.clear();
      Object? todayPending = true;
      for (final ch in [
        TodayWidgetEntry.androidChannel,
        TodayWidgetEntry.iosChannel,
      ]) {
        messenger.setMockMethodCallHandler(ch, (call) async {
          final next = todayPending;
          todayPending = false;
          return next;
        });
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await mountMainApp(tester);
      expect(find.byType(TodoListPage), findsOneWidget);
      expect(speech.starts, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'VoiceShortcutGuideCard renders localized guidance for iOS and Android',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
          home: const Scaffold(
            body: Column(
              children: [
                VoiceShortcutGuideCard(platformOverride: TargetPlatform.iOS),
                VoiceShortcutGuideCard(
                  platformOverride: TargetPlatform.android,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('voice-shortcut-guide-card')),
        findsNWidgets(2),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
