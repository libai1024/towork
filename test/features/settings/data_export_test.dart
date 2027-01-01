import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/app_preferences_provider.dart';
import 'package:towork/app/backup_export.dart';
import 'package:towork/app/exports.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/core/widgets/app_button.dart';
import 'package:towork/core/widgets/app_toast.dart';
import 'package:towork/domain/workspace/export_section.dart';
import 'package:towork/features/settings/settings_page.dart';
import 'package:towork/theme/app_theme.dart';

class _DismissedExport extends FileExport {
  _DismissedExport() : super(directory: () => throw StateError('no dialog'));

  var calls = 0;

  @override
  Future<ExportReceipt?> save(
    FutureOr<File> Function(Directory) prepare, {
    required bool Function() active,
  }) async {
    expect(active(), isTrue);
    calls++;
    return null;
  }
}

Future<ProviderContainer> _open(
  WidgetTester tester,
  WorkspaceExportWriter writer, {
  double scale = 1,
  FileExport? files,
}) async {
  tester.view.physicalSize = const Size(320, 590);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
  addTearDown(AppToast.dismiss);
  final dir = Directory.systemTemp.createTempSync('towork_export_ui_');
  addTearDown(() => dir.deleteSync(recursive: true));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        workspaceExportWriterProvider.overrideWithValue(writer),
        if (files != null) fileExportProvider.overrideWithValue(files),
        exportsDirectoryProvider.overrideWith((ref) async => dir),
        reportListProvider.overrideWith(
          (ref) => throw StateError('read demo reports'),
        ),
        memoryListProvider.overrideWith(
          (ref) => throw StateError('read demo memories'),
        ),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const SettingsPage()),
    ),
  );
  await tester.pump();
  final scope = ProviderScope.containerOf(
    tester.element(find.byType(SettingsPage)),
  );
  // The legacy search term still finds the renamed production control.
  await tester.enterText(find.byType(TextField), '数据备份');
  await tester.pumpAndSettle();
  await tester.tap(find.text('导出工作区数据'));
  await tester.pumpAndSettle();
  expect(find.textContaining('未加密'), findsOneWidget);
  return scope;
}

Finder _section(ExportSection section) => find.byKey(ValueKey(section));
Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('private content is off by default and cancel does no work', (
    tester,
  ) async {
    final scope = await _open(
      tester,
      (directory, sections) async => throw StateError('must not start'),
    );
    for (final section in ExportSection.values) {
      final tile = tester.widget<CheckboxListTile>(_section(section));
      expect(tile.value, ExportSection.defaults.contains(section));
    }
    await _tap(tester, _section(ExportSection.memories));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(scope.read(appPreferencesSnapshotProvider).lastExportAt, 0);
    expect(find.text('导出失败，请重试'), findsNothing);
    await _tap(tester, find.text('导出工作区数据'));
    expect(
      tester.widget<CheckboxListTile>(_section(ExportSection.memories)).value,
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('only confirmed data is written, then export time advances', (
    tester,
  ) async {
    final selected = <Set<ExportSection>>[];
    final pending = Completer<File>();
    final scope = await _open(tester, (directory, sections) {
      selected.add(sections);
      return pending.future;
    }, scale: 2);
    for (final section in ExportSection.defaults) {
      await _tap(tester, _section(section));
    }
    final action = find.widgetWithText(AppButton, '导出 JSON');
    expect(tester.widget<AppButton>(action).enabled, isFalse);
    await _tap(tester, _section(ExportSection.chatTitles));
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(selected, [
      {ExportSection.chatTitles},
    ]);
    expect(scope.read(appPreferencesSnapshotProvider).lastExportAt, 0);
    pending.complete(File('sample.json'));
    await tester.pumpAndSettle();
    expect(
      scope.read(appPreferencesSnapshotProvider).lastExportAt,
      greaterThan(0),
    );
    expect(find.text('已导出 sample.json'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dismissing the save dialog leaves export time unchanged', (
    tester,
  ) async {
    final files = _DismissedExport();
    final scope = await _open(
      tester,
      (_, _) => throw StateError('handled by the picker'),
      files: files,
    );
    await _tap(tester, find.widgetWithText(AppButton, '导出 JSON'));
    expect(files.calls, 1);
    expect(scope.read(appPreferencesSnapshotProvider).lastExportAt, 0);
    expect(find.text('文件已保存'), findsNothing);
    expect(find.textContaining('导出失败'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a read error never silently falls back to sample data', (
    tester,
  ) async {
    final scope = await _open(
      tester,
      (directory, sections) async =>
          throw const FileSystemException('private details'),
    );
    await _tap(tester, find.text('导出 JSON'));
    expect(scope.read(appPreferencesSnapshotProvider).lastExportAt, 0);
    expect(find.textContaining('导出失败'), findsOneWidget);
    expect(find.textContaining('private details'), findsNothing);
    expect(find.textContaining('towork_backup_'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
