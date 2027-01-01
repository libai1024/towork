import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/exports.dart';
import 'package:towork/app/period_reports.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/features/reports/report_export.dart';
import 'package:towork/features/reports/widgets/report_poster.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  testWidgets('两连接定稿、发布、重启，从原链接导出所选修订的三种格式', (tester) async {
    final prior = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    addTearDown(
      () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = prior,
    );
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('revision-'),
    ))!;
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/data.sqlite');
    AppDatabase connect() => AppDatabase(NativeDatabase(file));
    final a = connect(), b = connect();
    var now = DateTime.utc(2026, 11, 20);
    PeriodReports service(AppDatabase db) =>
        PeriodReports(db, () => now, () async => 'Asia/Shanghai');
    Future<void> seed(String operation, List<String> ids) =>
        SqliteWorkspaceCommandStore(
          a,
          clock: () => DateTime.utc(2026, 11, 2),
        ).execute(
          WorkspaceCommand(
            operationId: operation,
            actions: [
              for (final id in ids)
                WorkspaceMutation(
                  actionId: id,
                  kind: WorkspaceEntityKind.todo,
                  entityId: id,
                  mutation: WorkspaceMutationKind.create,
                  patch: {
                    'title': id == 'rent' ? '核对房租' : '整理月报',
                    'due_at': '2026-11-15T10:00:00Z',
                    if (id != 'rent') ...{
                      'status': 'done',
                      'completed_at': '2026-11-12T12:12:00Z',
                    },
                  },
                ),
            ],
          ),
        );
    await seed('november', ['rent', 'report']);
    final draft = await service(a).open(ReportPeriodKind.monthly);
    expect(draft.isDraft, isTrue);
    now = DateTime.utc(2026, 12, 2);
    final first = await service(b).reopen(draft.id);
    expect(first.isDraft, isFalse);
    final withText = await SqliteReportStore(a)
        .saveSummary(first.id, expected: first, summary: '已完成月报。下月核对房租。');
    await seed('late', ['extra']);
    final second = await service(b).revise(withText, 'correct');
    expect(second.summaryStale, isTrue);
    await b.close();
    await a.close();
    final reopened = connect();
    final latest = await service(reopened).reopen(first.id);
    final old = await SqliteReportStore(reopened).revision(first.id, 1);
    await reopened.close();
    expect(latest.revision, 2);
    expect(old!.metricsHash, first.metricsHash);
    expect(latest.metricsHash, second.metricsHash);
    expect(old.summary, '已完成月报。下月核对房租。');
    const font = String.fromEnvironment('REPORT_REVIEW_FONT');
    const proof = String.fromEnvironment('REPORT_REVIEW_DIRECTORY');
    if (font.isNotEmpty) {
      await tester.runAsync(() async {
        final bytes = ByteData.sublistView(await File(font).readAsBytes());
        for (final name in ['Inter', 'Roboto']) {
          await (FontLoader(name)..addFont(Future.value(bytes))).load();
        }
      });
    }
    tester.view.physicalSize = const Size(440, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final doc in [old, latest]) {
      final key = GlobalKey();
      final view = StructuredReportView.from(doc);
      expect(view.completed, doc.revision);
      expect(view.carried, 1);
      expect(view.rateFraction, '${doc.revision}/${doc.revision + 1}');
      final md = reportMarkdown(doc);
      expect(md, contains(view.rateFraction));
      expect(view.rateRoundedLabel, doc.revision == 1 ? '50%' : '66.7%');
      expect(md, contains(view.rateRoundedLabel));
      expect(md, contains(view.revisionLabel));
      expect(md, contains(doc.metricsHash));
      expect(md, contains('核对房租'));
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationDelegates,
            theme: AppTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: RepaintBoundary(
                  key: key,
                  child: ReportPoster(report: doc),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(view.revisionLabel), findsWidgets);
      expect(find.textContaining(view.rateRoundedLabel), findsWidgets);
      expect(
        find.byKey(const ValueKey('report-poster-stale-summary')),
        doc.revision == 2 ? findsOneWidget : findsNothing,
      );
      await tester.runAsync(() async {
        final out = await Directory('${dir.path}/v${doc.revision}').create();
        final png = await exportReportPosterPng(key, doc, out);
        final pdf = await exportReportPdf(doc, out);
        final markdown = await writeReportMarkdown(out, doc.id, md);
        expect((await png.readAsBytes()).take(4), [137, 80, 78, 71]);
        expect(
          String.fromCharCodes((await pdf.readAsBytes()).take(5)),
          '%PDF-',
        );
        expect(out.listSync(), hasLength(3));
        if (proof.isNotEmpty) {
          await Directory(proof).create(recursive: true);
          for (final file in [png, pdf, markdown]) {
            await file.copy(
              '$proof/v${doc.revision}.${file.path.split('.').last}',
            );
          }
        }
      });
      expect(tester.takeException(), isNull);
    }
  });
}
