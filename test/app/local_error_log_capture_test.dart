import 'dart:io';
import 'dart:ui' show ErrorCallback;

import 'package:flutter/foundation.dart' show FlutterExceptionHandler;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/bootstrap.dart';
import 'package:towork/app/free_workspace_bootstrap.dart';
import 'package:towork/app/local_error_log_capture.dart';
import 'package:towork/app/local_error_log_provider.dart';
import 'package:towork/app/local_profile_provider.dart';
import 'package:towork/core/widgets/app_button.dart';
import 'package:towork/data/diagnostics/local_error_log_store.dart';
import 'package:towork/data/services/input_preferences_service.dart';
import 'package:towork/domain/diagnostics/local_error_log.dart';
import 'package:towork/l10n/strings.dart';

class _FakeHookBindings {
  FlutterExceptionHandler? flutterOnError;
  ErrorCallback? platformOnError;

  ErrorLogHookBindings toBindings() => ErrorLogHookBindings(
    getFlutterOnError: () => flutterOnError,
    setFlutterOnError: (handler) => flutterOnError = handler,
    getPlatformOnError: () => platformOnError,
    setPlatformOnError: (handler) => platformOnError = handler,
  );
}

class _ThrowingInputPreferences implements InputPreferencesService {
  @override
  Future<String?> read() async => throw StateError('sk-secret-startup-pref');

  @override
  Future<void> write(String value) async {}
}

class _RecursiveFaultyRepo implements LocalErrorLogRepository {
  _RecursiveFaultyRepo({required this.onAppend, this.throwAsync = false});

  final void Function() onAppend;
  final bool throwAsync;
  int appendAttempts = 0;

  @override
  LocalErrorLogPolicy get policy => LocalErrorLogPolicy.defaults;

  @override
  bool get isDegraded => false;

  @override
  int get degradationCount => 0;

  @override
  Future<bool> append(ErrorLogRecord record) {
    appendAttempts++;
    onAppend();
    if (throwAsync) {
      return Future<bool>.error(StateError('async logger fault'));
    }
    throw StateError('sync logger fault');
  }

  @override
  Future<void> clear() async {}

  @override
  Future<void> flush() async {}

  @override
  Future<LocalErrorLogSummary> loadSummary() async => LocalErrorLogSummary(
    records: const <ErrorLogRecord>[],
    totalBytes: 0,
    maxTotalBytes: policy.maxTotalBytes,
    degraded: true,
  );

  @override
  Future<List<ErrorLogRecord>> readAll() async => const <ErrorLogRecord>[];
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('towork_capture_test_');
  });

  tearDown(() {
    LocalErrorLogCapture.active?.uninstall();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('captures framework, async, and startup errors across both entrypoints once and preserves delegates', () async {
    final mainBindings = _FakeHookBindings();
    final presentedMain = <FlutterErrorDetails>[];
    final platformMainCalls = <Object>[];
    final originalMainFlutter = presentedMain.add;
    mainBindings.flutterOnError = originalMainFlutter;
    mainBindings.platformOnError = (error, stack) {
      platformMainCalls.add(error);
      return true;
    };

    var tick = 0;
    DateTime nextTime() => DateTime.utc(2026, 12, 29, 13, 0, tick++);

    final mainCapture = LocalErrorLogCapture(
      entrypoint: ErrorLogEntrypoint.main,
      store: LocalErrorLogStore(directory: tempDir),
      appVersion: '1.3.2+28',
      clock: nextTime,
      bindings: mainBindings.toBindings(),
    );
    // Installing twice must stay idempotent and never duplicate records.
    mainCapture.install();
    mainCapture.install();

    final frameworkDetails = FlutterErrorDetails(
      exception: const FormatException('Bearer sk-secret-framework-token'),
      stack: StackTrace.fromString(
        '#0 WidgetBuild (package:towork/features/chat/chat_page.dart:77:9)',
      ),
      context: ErrorDescription('todo title: 机密汇报'),
      informationCollector: () => <DiagnosticsNode>[
        ErrorDescription('/Users/alice/private/secret.db'),
      ],
    );
    mainBindings.flutterOnError!(frameworkDetails);
    expect(presentedMain, <FlutterErrorDetails>[frameworkDetails]);

    final startup = await loadInputPreference(_ThrowingInputPreferences());
    expect(startup.error, isA<StateError>());
    expect(
      await mainCapture.recordStartupError(startup.error!, startup.stackTrace),
      isTrue,
    );
    await mainCapture.flush();
    mainCapture.uninstall();

    // Original hooks are restored cleanly after uninstall.
    expect(mainBindings.flutterOnError, same(originalMainFlutter));

    // Quick Assist engine records an unhandled async error into same dir.
    final assistBindings = _FakeHookBindings();
    final assistPlatformCalls = <Object>[];
    assistBindings.platformOnError = (error, stack) {
      assistPlatformCalls.add(error);
      return false;
    };
    final assistCapture = LocalErrorLogCapture(
      entrypoint: ErrorLogEntrypoint.quickAssist,
      store: LocalErrorLogStore(directory: tempDir),
      appVersion: '1.3.2+28',
      clock: nextTime,
      bindings: assistBindings.toBindings(),
    )..install();

    final handled = assistBindings.platformOnError!(
      RangeError('voice transcript: 帮我买机密礼物'),
      StackTrace.fromString(
        '#0 QuickAssist.run (package:towork/shell/quick_assist_panel.dart:91:7)',
      ),
    );
    expect(handled, isFalse);
    expect(assistPlatformCalls, hasLength(1));
    await assistCapture.flush();
    assistCapture.uninstall();

    // Simulate restart with a fresh store reading the same directory.
    final reopened = LocalErrorLogStore(directory: tempDir);
    final records = await reopened.readAll();
    expect(records, hasLength(3));

    expect(records[0].entrypoint, ErrorLogEntrypoint.main);
    expect(records[0].source, ErrorLogSource.flutterFramework);
    expect(records[0].errorType, 'FormatException');
    expect(
      records[0].stackFrames,
      contains(
        '#0 WidgetBuild (package:towork/features/chat/chat_page.dart:77:9)',
      ),
    );

    expect(records[1].entrypoint, ErrorLogEntrypoint.main);
    expect(records[1].source, ErrorLogSource.startup);
    expect(records[1].errorType, 'StateError');

    expect(records[2].entrypoint, ErrorLogEntrypoint.quickAssist);
    expect(records[2].source, ErrorLogSource.platformAsync);
    expect(records[2].errorType, 'RangeError');
    expect(
      records[2].stackFrames,
      contains(
        '#0 QuickAssist.run (package:towork/shell/quick_assist_panel.dart:91:7)',
      ),
    );

    final allDiskContent = tempDir
        .listSync()
        .whereType<File>()
        .map((f) => f.readAsStringSync())
        .join('\n');
    for (final secret in const <String>[
      'sk-secret-framework-token',
      'sk-secret-startup-pref',
      '机密汇报',
      '/Users/alice/private/secret.db',
      '帮我买机密礼物',
    ]) {
      expect(allDiskContent, isNot(contains(secret)));
    }
  });

  testWidgets(
    'records workspace startup failure once while keeping retry UI intact',
    (tester) async {
      final store = LocalErrorLogStore(directory: tempDir);
      final capture = LocalErrorLogCapture(
        entrypoint: ErrorLogEntrypoint.main,
        store: store,
        appVersion: '1.3.2+28',
        bindings: _FakeHookBindings().toBindings(),
      )..install();
      addTearDown(capture.uninstall);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localErrorLogCaptureProvider.overrideWithValue(capture),
            localErrorLogStoreProvider.overrideWithValue(store),
            localProfileStoreProvider.overrideWith(
              (ref) async => throw const FileSystemException(
                'cannot open /Users/alice/towork-free.sqlite',
              ),
            ),
          ],
          child: const FreeWorkspaceBootstrap(child: SizedBox()),
        ),
      );
      await tester.pumpAndSettle();

      // Retry recovery UI remains available when workspace fails to open.
      final retryBtn = find.byType(AppButton);
      expect(retryBtn, findsOneWidget);
      final retryL10n = tester.element(retryBtn).strings;
      expect(find.text(retryL10n.reopen), findsOneWidget);

      await capture.flush();
      final reopened = LocalErrorLogStore(directory: tempDir);
      final records = await reopened.readAll();
      expect(records, hasLength(1));
      expect(records.single.entrypoint, ErrorLogEntrypoint.main);
      expect(records.single.source, ErrorLogSource.startup);
      expect(records.single.errorType, 'FileSystemException');
      expect(
        LocalErrorLogStore.activeFile(
          tempDir,
          ErrorLogEntrypoint.main,
        ).readAsStringSync(),
        isNot(contains('/Users/alice/towork-free.sqlite')),
      );
    },
  );

  test('prevents recursive logging, degrades once on hook faults, never blocks warmUp, and makes zero network requests', () async {
    await HttpOverrides.runZoned(() async {
      final bindings = _FakeHookBindings();
      var upstreamFrameworkCalls = 0;
      var upstreamPlatformCalls = 0;
      bindings.flutterOnError = (_) => upstreamFrameworkCalls++;
      bindings.platformOnError = (_, _) {
        upstreamPlatformCalls++;
        return true;
      };

      late _RecursiveFaultyRepo faultyRepo;
      faultyRepo = _RecursiveFaultyRepo(
        onAppend: () {
          // Re-enter both hooks synchronously while already inside capture.
          bindings.flutterOnError?.call(
            FlutterErrorDetails(exception: StateError('recursive framework')),
          );
          bindings.platformOnError?.call(
            StateError('recursive async'),
            StackTrace.current,
          );
        },
      );

      final capture = LocalErrorLogCapture(
        entrypoint: ErrorLogEntrypoint.main,
        store: faultyRepo,
        bindings: bindings.toBindings(),
      )..install();

      bindings.flutterOnError!(
        FlutterErrorDetails(exception: StateError('initial fault')),
      );
      // Subsequent error after hook degradation must not call append again.
      bindings.platformOnError!(StateError('second fault'), StackTrace.current);

      expect(faultyRepo.appendAttempts, 1);
      expect(capture.isHookDegraded, isTrue);
      expect(capture.hookDegradationCount, 1);
      expect(upstreamFrameworkCalls, greaterThanOrEqualTo(1));
      expect(upstreamPlatformCalls, greaterThanOrEqualTo(1));
      capture.uninstall();

      // Async store rejection also degrades once without unhandled errors.
      final asyncBindings = _FakeHookBindings();
      final asyncFaultRepo = _RecursiveFaultyRepo(
        onAppend: () {},
        throwAsync: true,
      );
      final asyncCapture = LocalErrorLogCapture(
        entrypoint: ErrorLogEntrypoint.quickAssist,
        store: asyncFaultRepo,
        bindings: asyncBindings.toBindings(),
      )..install();

      asyncBindings.platformOnError!(
        StateError('async boom'),
        StackTrace.current,
      );
      await Future<void>.delayed(Duration.zero);
      expect(asyncCapture.isHookDegraded, isTrue);
      expect(asyncCapture.hookDegradationCount, 1);
      asyncCapture.uninstall();

      // Failing directory/version warmUp never throws or blocks startup.
      final failingStore = LocalErrorLogStore(
        directoryProvider: () async =>
            throw const FileSystemException('denied'),
      );
      final warmCapture = LocalErrorLogCapture(
        entrypoint: ErrorLogEntrypoint.main,
        store: failingStore,
        bindings: _FakeHookBindings().toBindings(),
      );
      await warmCapture.warmUp(
        loadVersion: () async => throw StateError('channel unavailable'),
      );
      expect(warmCapture.appVersion, 'unknown');
    }, createHttpClient: (_) => throw StateError('Unexpected network call'));
  });
}
