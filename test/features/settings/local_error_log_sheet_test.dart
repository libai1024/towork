import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/exports.dart';
import 'package:towork/app/local_error_log_provider.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/core/widgets/app_button.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/data/diagnostics/local_error_log_store.dart';
import 'package:towork/domain/diagnostics/error_log_sanitizer.dart';
import 'package:towork/domain/diagnostics/local_error_log.dart';
import 'package:towork/features/settings/settings_page.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

Future<AppLocalizations> _openErrorLogSheet(
  WidgetTester tester, {
  required LocalErrorLogRepository store,
  required FileExport files,
}) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(AppToast.dismiss);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localErrorLogStoreProvider.overrideWithValue(store),
        fileExportProvider.overrideWithValue(files),
        appVersionProvider.overrideWithValue('1.3.2+28'),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationDelegates,
        home: const SettingsPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();

  final l10n = tester.element(find.byType(SettingsPage)).strings;
  await tester.enterText(find.byType(TextField), '错误');
  await tester.pumpAndSettle();
  await tester.tap(find.text(l10n.localErrorLog));
  await tester.pumpAndSettle();
  return l10n;
}

void main() {
  late Directory logDir;
  late Directory exportDir;

  setUp(() {
    logDir = Directory.systemTemp.createTempSync('towork_log_sheet_');
    exportDir = Directory.systemTemp.createTempSync('towork_log_sheet_exp_');
  });

  tearDown(() {
    if (logDir.existsSync()) logDir.deleteSync(recursive: true);
    if (exportDir.existsSync()) exportDir.deleteSync(recursive: true);
  });

  Future<LocalErrorLogStore> seedStore() async {
    final store = LocalErrorLogStore(directory: logDir);
    await store.append(
      ErrorLogSanitizer.buildRecord(
        entrypoint: ErrorLogEntrypoint.main,
        source: ErrorLogSource.startup,
        error: StateError('sk-ui-secret-key 待办标题私密内容'),
        stackTrace: StackTrace.fromString(
          '#0 boot (package:towork/main.dart:33:5)',
        ),
        appVersion: '1.3.2+28',
        recordedAt: DateTime.utc(2026, 12, 29, 8, 30),
      ),
    );
    await store.append(
      ErrorLogSanitizer.buildRecord(
        entrypoint: ErrorLogEntrypoint.quickAssist,
        source: ErrorLogSource.platformAsync,
        error: const FormatException('/Users/alice/secret.sqlite 语音转写内容'),
        stackTrace: StackTrace.fromString(
          '#0 assist (package:towork/shell/quick_assist_panel.dart:44:3)',
        ),
        appVersion: '1.3.2+28',
        recordedAt: DateTime.utc(2026, 12, 29, 8, 35),
      ),
    );
    return store;
  }

  testWidgets(
    'views sanitized logs with scope notice, exports on confirm, and leaves no artifact on cancel',
    (tester) async {
      final store = await seedStore();
      var pickerAnswer = false;
      final savedCopies = <String>[];
      final files = FileExport(
        directory: () async => exportDir,
        destination: (source) async {
          if (!pickerAnswer) return false;
          savedCopies.add(source.readAsStringSync());
          return true;
        },
      );

      final l10n = await _openErrorLogSheet(tester, store: store, files: files);

      expect(find.text(l10n.localErrorLogScopeNotice), findsOneWidget);
      expect(find.text('StateError'), findsOneWidget);
      expect(find.text('FormatException'), findsOneWidget);
      expect(find.textContaining(l10n.localErrorLogEntryMain), findsOneWidget);
      expect(
        find.textContaining(l10n.localErrorLogEntryQuickAssist),
        findsOneWidget,
      );
      expect(find.textContaining('sk-ui-secret-key'), findsNothing);
      expect(find.textContaining('待办标题私密内容'), findsNothing);
      expect(find.textContaining('语音转写内容'), findsNothing);
      expect(find.textContaining('/Users/alice'), findsNothing);

      // Cancel in system save picker leaves zero exported files or toasts.
      final exportBtn = find.byKey(const ValueKey('local-error-log-export'));
      Future<void> export() async {
        await tester.tap(exportBtn);
        await tester.pump();
        // FileExport creates and removes a real temporary directory. Let
        // native IO progress while the widget clock is under test control.
        for (
          var i = 0;
          i < 100 && tester.widget<AppButton>(exportBtn).loading;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
      }

      await export();
      expect(savedCopies, isEmpty);
      expect(exportDir.listSync(), isEmpty);
      expect(find.text(l10n.exportFileSaved), findsNothing);
      expect(find.text(l10n.exportFailedTryAgain), findsNothing);

      // Confirm export produces a sanitized JSON payload and cleans temp batch.
      pickerAnswer = true;
      await export();
      expect(savedCopies, hasLength(1));
      expect(exportDir.listSync(), isEmpty);
      final decoded = jsonDecode(savedCopies.single) as Map<String, Object?>;
      expect(decoded['format'], 'towork_local_error_log');
      expect(decoded['count'], 2);
      expect(savedCopies.single, isNot(contains('sk-ui-secret-key')));
      expect(savedCopies.single, isNot(contains('待办标题私密内容')));
      expect(savedCopies.single, isNot(contains('语音转写内容')));
      expect(find.text(l10n.exportFileSaved), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('日志列表优先显示最新记录，按可见范围构建', (tester) async {
    final store = await seedStore();
    for (var i = 0; i < 90; i++) {
      await store.append(
        ErrorLogRecord(
          recordedAt: DateTime.utc(2026, 12, 30, 1, i),
          entrypoint: ErrorLogEntrypoint.main,
          source: ErrorLogSource.platformAsync,
          appVersion: '1.3.2+28',
          errorType: 'StateError',
          stackFrames: const [],
        ),
      );
    }
    await _openErrorLogSheet(
      tester,
      store: store,
      files: FileExport(directory: () async => exportDir),
    );
    expect(find.text('StateError'), findsWidgets);
    expect(find.text('StateError').evaluate().length, lessThan(90));
    expect(find.text('FormatException'), findsNothing);
    final list = find.byKey(const ValueKey('local-error-log-list'));
    await tester.scrollUntilVisible(
      find.text('FormatException'),
      500,
      scrollable: find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('FormatException'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('只剩损坏的日志时仍可清空，不能导出空文件', (tester) async {
    final store = LocalErrorLogStore(directory: logDir);
    final damagedFile = LocalErrorLogStore.activeFile(
      logDir,
      ErrorLogEntrypoint.main,
    );
    damagedFile.writeAsStringSync('{"schema":1,');
    final copy = await _openErrorLogSheet(
      tester,
      store: store,
      files: FileExport(directory: () async => exportDir),
    );
    expect(
      tester
          .widget<AppButton>(
            find.byKey(const ValueKey('local-error-log-export')),
          )
          .enabled,
      isFalse,
    );
    await tester.tap(find.byKey(const ValueKey('local-error-log-clear')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(AppButton, copy.localErrorLogClear).last,
    );
    await tester.pumpAndSettle();
    expect(damagedFile.existsSync(), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'clearing logs persists empty state after reopening a fresh store',
    (tester) async {
      final store = await seedStore();
      final files = FileExport(directory: () async => exportDir);
      final l10n = await _openErrorLogSheet(tester, store: store, files: files);

      final clearBtn = find.byKey(const ValueKey('local-error-log-clear'));
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();
      expect(find.text(l10n.localErrorLogClearTitle), findsOneWidget);

      await tester.tap(
        find.widgetWithText(AppButton, l10n.localErrorLogClear).last,
      );
      await tester.pumpAndSettle();

      expect(find.text(l10n.localErrorLogEmpty), findsOneWidget);
      expect(
        tester
            .widget<AppButton>(
              find.byKey(const ValueKey('local-error-log-export')),
            )
            .enabled,
        isFalse,
      );

      // Unmount and reopen with a brand-new store on the same directory.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      final reopenedStore = LocalErrorLogStore(directory: logDir);
      expect(await reopenedStore.readAll(), isEmpty);
      final reopenedL10n = await _openErrorLogSheet(
        tester,
        store: reopenedStore,
        files: files,
      );
      expect(find.text(reopenedL10n.localErrorLogEmpty), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
