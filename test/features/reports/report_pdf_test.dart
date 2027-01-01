import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:towork/domain/recurrence/recurrence_plans.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;
import 'package:towork/app/exports.dart';
import 'package:towork/app/report_generation.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/report_store.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/domain/settings/model_settings_service.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import 'package:towork/features/reports/report_export.dart';
import 'package:towork/features/reports/widgets/report_poster.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

import '../../support/free/fake_model_gateway.dart';

class _CountingSummaryGateway implements ModelGateway {
  _CountingSummaryGateway(this.reply);
  String reply;
  int calls = 0;

  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  }) async* {
    calls++;
    yield ModelCompleted(
      assistantMessage: <String, Object?>{
        'role': 'assistant',
        'content': reply,
      },
      finishReason: 'stop',
    );
  }
}

({int pageCount, String actualText, String unicodeText}) _extractPdf(
  Uint8List bytes,
) {
  final raw = latin1.decode(bytes);
  expect(raw.startsWith('%PDF-1.5\n'), isTrue);
  final pageCount = int.parse(
    RegExp(r'/Type /Pages\b[^>]*/Count (\d+)').firstMatch(raw)!.group(1)!,
  );
  final cidMap = <int, String>{};
  final streams = <String>[];
  for (final match in RegExp(
    r'<<([^>]*)/Filter /FlateDecode /Length (\d+)\s*>>\nstream\n',
  ).allMatches(raw)) {
    final dict = match.group(1)!;
    final length = int.parse(match.group(2)!);
    if (dict.contains('/Subtype /Image')) continue;
    final decoded = ascii.decode(
      zlib.decode(Uint8List.sublistView(bytes, match.end, match.end + length)),
    );
    if (decoded.contains('begincmap')) {
      for (final bf in RegExp(
        r'<([0-9A-F]{4})>\s+<([0-9A-F]{4,8})>',
      ).allMatches(decoded)) {
        final cid = int.parse(bf.group(1)!, radix: 16);
        final hex = bf.group(2)!;
        cidMap[cid] = String.fromCharCodes(<int>[
          for (var i = 0; i < hex.length; i += 4)
            int.parse(hex.substring(i, i + 4), radix: 16),
        ]);
      }
    } else {
      streams.add(decoded);
    }
  }
  final actual = StringBuffer();
  final unicode = StringBuffer();
  for (final s in streams) {
    for (final m in RegExp(r'/ActualText <FEFF([0-9A-F]*)>').allMatches(s)) {
      final hex = m.group(1)!;
      actual.writeln(
        String.fromCharCodes(<int>[
          for (var i = 0; i < hex.length; i += 4)
            int.parse(hex.substring(i, i + 4), radix: 16),
        ]),
      );
    }
    for (final m in RegExp(r'<([0-9A-F]+)> Tj').allMatches(s)) {
      final hex = m.group(1)!;
      for (var i = 0; i + 4 <= hex.length; i += 4) {
        unicode.write(
          cidMap[int.parse(hex.substring(i, i + 4), radix: 16)] ?? '',
        );
      }
      unicode.writeln();
    }
  }
  return (
    pageCount: pageCount,
    actualText: actual.toString(),
    unicodeText: unicode.toString(),
  );
}

Future<({File md, File png, File pdf, String markdown, String pdfText})>
_exportAllThree(
  WidgetTester tester,
  ReportDocument report,
  Directory outDir,
  String stem,
) async {
  final posterKey = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh'),
      theme: AppTheme.light,
      localizationsDelegates: appLocalizationDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: RepaintBoundary(
                key: posterKey,
                child: ReportPoster(report: report),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  late File mdFile;
  late File pngFile;
  late File pdfFile;
  late String markdown;
  late String pdfText;
  await tester.runAsync(() async {
    markdown = reportMarkdown(report);
    final rawMd = await writeReportMarkdown(outDir, report.id, markdown);
    mdFile = await rawMd.rename('${outDir.path}/$stem.md');

    final rawPng = await exportReportPosterPng(posterKey, report, outDir);
    pngFile = await rawPng.rename('${outDir.path}/$stem.png');

    final rawPdf = await exportReportPdf(report, outDir);
    pdfFile = await rawPdf.rename('${outDir.path}/$stem.pdf');
    pdfText = _extractPdf(await pdfFile.readAsBytes()).actualText;
  });
  return (
    md: mdFile,
    png: pngFile,
    pdf: pdfFile,
    markdown: markdown,
    pdfText: pdfText,
  );
}

Map<String, Object?> _auditRecord(
  ReportDocument doc,
  String markdown,
  String pdfText,
  File mdFile,
  File pngFile,
  File pdfFile,
) {
  final view = StructuredReportView.from(doc);
  return <String, Object?>{
    'id': doc.id,
    'period': view.isoPeriodRange,
    'timezone': view.timezone,
    'revision': view.revision,
    'is_draft': view.isDraft,
    'period_state': view.periodStateText,
    'summary_status': view.summaryStatusText,
    'summary_stale': view.summaryStale,
    'completed': view.completed,
    'created': view.created,
    'due_rate_rounded': view.rateRoundedLabel,
    'due_rate_fraction': view.rateFraction,
    'carried': view.carried,
    'routines_count': view.routines.length,
    'weeks_count': view.weeks.length,
    'categories_count': view.categories.length,
    'carry_items_count': view.carryItems.length,
    'metrics_hash': view.metricsHash,
    'markdown_matches_core':
        markdown.contains(view.isoPeriodRange) &&
        markdown.contains(view.revisionLabel) &&
        markdown.contains(view.periodStateText) &&
        markdown.contains('${view.completed}') &&
        markdown.contains('${view.carried}'),
    'pdf_matches_core':
        pdfText.contains(view.isoPeriodRange) &&
        pdfText.contains(view.revisionLabel) &&
        pdfText.contains(view.periodStateText) &&
        pdfText.contains('${view.completed}') &&
        pdfText.contains('${view.carried}'),
    'files': <String, Object?>{
      'md': mdFile.path,
      'md_bytes': mdFile.lengthSync(),
      'png': pngFile.path,
      'png_bytes': pngFile.lengthSync(),
      'pdf': pdfFile.path,
      'pdf_bytes': pdfFile.lengthSync(),
    },
  };
}

void main() {
  testWidgets(
    '3.5 two isolated connections upgrade v13, draft -> finalize -> revise -> restart -> legacy link and export 3 formats with review samples',
    (tester) async {
      late Directory tempDir;
      late File dbFile;
      final prior = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      addTearDown(
        () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = prior,
      );
      const output = String.fromEnvironment('REPORT_REVIEW_DIRECTORY');
      const font = String.fromEnvironment('REPORT_REVIEW_FONT');
      late Directory reviewDir;
      final gateway = _CountingSummaryGateway('十一月总结原文：按期推进核心交付，保留两项结转下月处理。');
      var now = DateTime.utc(2026, 11, 10, 4);

      late ReportDocument legacyExportDoc;
      late ReportDocument staleDraftDoc;
      late ReportDocument rev1Doc;
      late ReportDocument rev2Doc;
      late ReportDocument emptyMonthDoc;

      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('towork_m2_35_');
        addTearDown(() => tempDir.delete(recursive: true));
        reviewDir = Directory(
          output.isEmpty ? '${tempDir.path}/review' : output,
        );
        reviewDir.createSync(recursive: true);
        if (font.isNotEmpty) {
          final data = ByteData.sublistView(await File(font).readAsBytes());
          for (final name in ['Inter', 'Roboto']) {
            await (FontLoader(name)..addFont(Future.value(data))).load();
          }
        }
        dbFile = File('${tempDir.path}/workspace.sqlite');

        // Seed schema 13 database with a legacy v13 October report link.
        final raw = sqlite3.sqlite3.open(dbFile.path);
        raw.execute(
          File('test/fixtures/local/schema_v13.sql').readAsStringSync(),
        );
        raw.execute('PRAGMA user_version = 13');
        raw.execute(
          "INSERT INTO local_profiles VALUES(1,'u1','林工',1,1700000000)",
        );
        final legacySnapshot = <String, Object?>{
          'schema_version': 1,
          'period': <String, Object?>{
            'start': '2026-09-30T16:00:00.000Z',
            'end_exclusive': '2026-10-31T16:00:00.000Z',
            'timezone': 'Asia/Shanghai',
          },
          'metrics': <String, Object?>{
            'created': 6,
            'completed': 5,
            'cancelled_in_window': 0,
            'open_at_end': 1,
            'overdue_at_end': 1,
            'completion': <String, Object?>{
              'numerator': 5,
              'denominator': 6,
              'label': '完成数 ÷（周期内完成 + 期末仍未完成且未取消）',
            },
            'by_category': <Map<String, Object?>>[
              <String, Object?>{
                'id': 'cat_core',
                'name': '架构演进',
                'color_value': 0xff3366cc,
                'created': 6,
                'completed': 5,
              },
            ],
            'data_rows_total': 10,
            'data_rows_created': 2,
            'nickname': '林工（旧称）',
          },
        };
        raw.execute(
          'INSERT INTO local_reports '
          '(id, kind, start_at, end_at, timezone, snapshot, status, summary, template_id, created_at, updated_at) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          <Object?>[
            'legacy_oct_v13_link',
            'monthly',
            DateTime.utc(2026, 9, 30, 16).microsecondsSinceEpoch,
            DateTime.utc(2026, 10, 31, 16).microsecondsSinceEpoch,
            'Asia/Shanghai',
            jsonEncode(legacySnapshot),
            'summaryReady',
            '十月旧归档原文：schema 13 升级后原样可读。',
            'monthly-simple',
            1700000100,
            1700000200,
          ],
        );
        raw.close();

        // Open TWO isolated connections concurrently against the upgraded DB.
        final connA = AppDatabase.background(dbFile);
        final connB = AppDatabase.background(dbFile);
        try {
          final vault = FakeKeyVault();
          final settingsA = ModelSettingsService(connA, vault, gateway);
          final settingsB = ModelSettingsService(connB, vault, gateway);
          await settingsA.save(
            profile: ModelProfile(
              model: 'm2-fixture',
              product: ProviderKind.kimiCode,
            ),
            expectedVersion: 0,
            newKey: 'synthetic-key',
          );

          final serviceA = ReportGenerationService(
            connA,
            settingsA,
            gateway: gateway,
            deviceTimezone: () async => 'Asia/Shanghai',
            clock: () => now,
          );
          final serviceB = ReportGenerationService(
            connB,
            settingsB,
            gateway: gateway,
            deviceTimezone: () async => 'Asia/Shanghai',
            clock: () => now,
          );

          final storeA = SqliteWorkspaceCommandStore(connA, clock: () => now);
          final storeB = SqliteWorkspaceCommandStore(connB, clock: () => now);

          // Seed initial November tasks on connection A (2 completed, 2 due & open).
          await storeA.execute(
            WorkspaceCommand(
              operationId: 'seed_nov_initial',
              actions: <WorkspaceMutation>[
                WorkspaceMutation(
                  actionId: 'cat1',
                  kind: WorkspaceEntityKind.category,
                  entityId: 'cat_prod',
                  mutation: WorkspaceMutationKind.create,
                  patch: const <String, Object?>{
                    'name': '产品交付',
                    'color_value': 0xff4e6e56,
                    'icon_key': 'briefcase',
                  },
                ),
                WorkspaceMutation(
                  actionId: 'todo_routine_done',
                  kind: WorkspaceEntityKind.todo,
                  entityId: 'todo_routine_nov',
                  mutation: WorkspaceMutationKind.create,
                  patch: const <String, Object?>{
                    'title': '每月账单核对',
                    'due_at': '2026-11-05T10:00:00Z',
                    'category_id': 'cat_prod',
                    'status': 'done',
                    'completed_at': '2026-11-05T09:00:00Z',
                  },
                ),
                WorkspaceMutation(
                  actionId: 'todo_done_1',
                  kind: WorkspaceEntityKind.todo,
                  entityId: 'todo_done_1',
                  mutation: WorkspaceMutationKind.create,
                  patch: const <String, Object?>{
                    'title': '完成双端报告契约',
                    'due_at': '2026-11-08T10:00:00Z',
                    'category_id': 'cat_prod',
                    'status': 'done',
                    'completed_at': '2026-11-08T08:00:00Z',
                  },
                ),
                WorkspaceMutation(
                  actionId: 'todo_carry_1',
                  kind: WorkspaceEntityKind.todo,
                  entityId: 'todo_carry_1',
                  mutation: WorkspaceMutationKind.create,
                  patch: const <String, Object?>{
                    'title': '离线 PDF 分页回归验收',
                    'due_at': '2026-11-25T10:00:00Z',
                    'category_id': 'cat_prod',
                  },
                ),
                WorkspaceMutation(
                  actionId: 'todo_carry_2',
                  kind: WorkspaceEntityKind.todo,
                  entityId: 'todo_carry_2',
                  mutation: WorkspaceMutationKind.create,
                  patch: const <String, Object?>{
                    'title': '历史月份跨年选择核查',
                    'due_at': '2026-11-28T10:00:00Z',
                    'category_id': 'cat_prod',
                  },
                ),
              ],
            ),
          );

          await storeA.execute(
            RecurrencePlans(await storeA.load(), now: now).start(
              'todo_routine_nov',
              rule: 'FREQ=MONTHLY;BYMONTHDAY=5',
              timezone: 'Asia/Shanghai',
              operationId: 'monthly',
              through: DateTime.utc(2026, 11, 30),
            ),
          );
          // 1. Generate November in-progress draft on connection A (0 model calls).
          final draft1 = await serviceA.generate(
            kind: ReportPeriodKind.monthly,
            timezone: 'Asia/Shanghai',
          );
          expect(draft1.isDraft, isTrue);
          expect(draft1.revision, 1);
          expect(draft1.metrics.completed, 2);
          expect(draft1.metrics.routines.single.title, '每月账单核对');
          expect(gateway.calls, 0);

          // Summarize draft explicitly (1 model call).
          final summarizedDraft = await serviceA.summarize(draft1);
          expect(summarizedDraft.summaryStale, isFalse);
          expect(gateway.calls, 1);

          // Connection B completes a new task mid-month; reopening marks summary stale.
          now = DateTime.utc(2026, 11, 20, 4);
          await storeB.execute(
            WorkspaceCommand(
              operationId: 'conn_b_mid_nov',
              actions: <WorkspaceMutation>[
                WorkspaceMutation(
                  actionId: 'todo_done_2',
                  kind: WorkspaceEntityKind.todo,
                  entityId: 'todo_done_2',
                  mutation: WorkspaceMutationKind.create,
                  patch: const <String, Object?>{
                    'title': '快问窗口补记完成项',
                    'due_at': '2026-11-19T10:00:00Z',
                    'category_id': 'cat_prod',
                    'status': 'done',
                    'completed_at': '2026-11-19T11:00:00Z',
                  },
                ),
              ],
            ),
          );
          staleDraftDoc = await serviceB.reopen(draft1.id);
          expect(staleDraftDoc.isDraft, isTrue);
          expect(staleDraftDoc.metrics.completed, 3);
          expect(staleDraftDoc.summaryStale, isTrue);
          expect(staleDraftDoc.summary, gateway.reply);
          expect(gateway.calls, 1);

          // Also open an empty historical month (May 2026) via connection A.
          emptyMonthDoc = await serviceA.generate(
            kind: ReportPeriodKind.monthly,
            timezone: 'Asia/Shanghai',
            date: DateTime(2026, 5, 10),
          );
          expect(emptyMonthDoc.isDraft, isFalse);
          expect(emptyMonthDoc.metrics.completed, 0);
          expect(emptyMonthDoc.metrics.completion.value, isNull);

          // 2. Advance past November end -> first open on connection B finalizes rev 1.
          now = DateTime.utc(2026, 12, 2, 4);
          final finalized1 = await serviceB.generate(
            kind: ReportPeriodKind.monthly,
            timezone: 'Asia/Shanghai',
            previous: true,
          );
          expect(finalized1.id, draft1.id);
          expect(finalized1.isDraft, isFalse);
          expect(finalized1.revision, 1);
          expect(finalized1.metrics.completed, 3);
          expect(finalized1.metrics.carried, 2);

          // Refresh summary for finalized rev 1 (2nd explicit model call).
          gateway.reply = '十一月定稿第1版总结：完成 3 项，结转 2 项。';
          final finalized1WithSummary = await serviceA.summarize(finalized1);
          expect(finalized1WithSummary.summaryStale, isFalse);
          expect(gateway.calls, 2);

          // 3. Backfill / edit data on connection B, then publish revision 2 on connection A.
          await storeB.execute(
            WorkspaceCommand(
              operationId: 'backfill_nov_task',
              actions: <WorkspaceMutation>[
                WorkspaceMutation(
                  actionId: 'backfill_complete',
                  kind: WorkspaceEntityKind.todo,
                  entityId: 'todo_carry_1',
                  expectedVersion: 1,
                  mutation: WorkspaceMutationKind.update,
                  patch: const <String, Object?>{
                    'status': 'done',
                    'completed_at': '2026-11-29T10:00:00Z',
                  },
                ),
              ],
            ),
          );
          // Reading finalized rev 1 before revising keeps frozen figures (3 completed, 2 carried).
          final untouched = await serviceB.reopen(draft1.id);
          expect(untouched.revision, 1);
          expect(untouched.metrics.completed, 3);
          expect(untouched.metrics.carried, 2);

          // Explicit revision increments to revision 2 (4 completed, 1 carried, summary now stale).
          final publishedRev2 = await serviceA.revise(
            finalized1WithSummary,
            'op_publish_nov_rev2',
          );
          expect(publishedRev2.revision, 2);
          expect(publishedRev2.isDraft, isFalse);
          expect(publishedRev2.metrics.completed, 4);
          // The November 5th routine was entered on November 10th.
          // Weekly buckets must reconcile both backfilled totals with the month.
          final totals = publishedRev2.metrics;
          expect(
            totals.weeks.fold(0, (n, w) => n + w.completed),
            totals.completed,
          );
          expect(totals.weeks.fold(0, (n, w) => n + w.created), totals.created);
          expect(publishedRev2.metrics.carried, 1);
          expect(publishedRev2.summaryStale, isTrue);

          // Refresh summary for revision 2 (3rd explicit model call).
          gateway.reply = '十一月定稿第2版总结：补录核实后完成 4 项，到期完成率 80%（4/5），结转 1 项。';
          await serviceA.summarize(publishedRev2);
          expect(gateway.calls, 3);
        } finally {
          await connA.close();
          await connB.close();
        }

        // 4. Cold restart: reopen fresh connection and read legacy link, rev 1 and rev 2.
        final reopenedDb = AppDatabase.background(dbFile);
        try {
          final store = SqliteReportStore(reopenedDb);
          legacyExportDoc = (await store.read('legacy_oct_v13_link'))!;
          expect(legacyExportDoc.metrics.metricsVersion, 1);
          expect(legacyExportDoc.metrics.nickname, '林工（旧称）');
          expect(legacyExportDoc.summary, '十月旧归档原文：schema 13 升级后原样可读。');

          final currentList = await store.list();
          final currentNov = currentList.firstWhere(
            (d) =>
                d.kind == ReportPeriodKind.monthly &&
                d.id != 'legacy_oct_v13_link' &&
                d.id != emptyMonthDoc.id,
          );
          rev2Doc = (await store.revision(currentNov.id, 2))!;
          rev1Doc = (await store.revision(currentNov.id, 1))!;
          expect(rev1Doc.revision, 1);
          expect(rev1Doc.metrics.completed, 3);
          expect(rev1Doc.metrics.carried, 2);
          expect(rev2Doc.revision, 2);
          expect(rev2Doc.metrics.completed, 4);
          expect(rev2Doc.metrics.carried, 1);
        } finally {
          await reopenedDb.close();
        }
      });

      final callsBeforeExport = gateway.calls;

      // 5. Export all 3 formats for rev 2, rev 1, stale draft, empty month & legacy v1,
      //    plus multi-page long CJK PDF into build/review/m2/.
      final rev2Out = await _exportAllThree(
        tester,
        rev2Doc,
        reviewDir,
        'november-rev2',
      );
      final rev1Out = await _exportAllThree(
        tester,
        rev1Doc,
        reviewDir,
        'november-rev1',
      );
      final staleOut = await _exportAllThree(
        tester,
        staleDraftDoc,
        reviewDir,
        'november-draft-stale-summary',
      );
      final emptyOut = await _exportAllThree(
        tester,
        emptyMonthDoc,
        reviewDir,
        'may-empty-month',
      );
      final legacyOut = await _exportAllThree(
        tester,
        legacyExportDoc,
        reviewDir,
        'october-legacy-v13',
      );

      // Also save a 3+ page long CJK + Japanese sample PDF in build/review/m2/.
      late File multiPagePdfFile;
      late int multiPageCount;
      await tester.runAsync(() async {
        final longSummary = <String>[
          for (var i = 1; i <= 32; i++)
            '第$i节月度详述：本段用于离线多页 PDF 排版留样核验，包含长中文句子、'
                '日本語の月次レビュー記録（定例タスク達成率と繰越項目の確認）、'
                '以及编号锚点【M2-P$i】确保跨页折行无裁切。',
        ].join('\n');
        final multiPageDoc = ReportDocument(
          id: rev2Doc.id,
          kind: rev2Doc.kind,
          startAt: rev2Doc.startAt,
          endAt: rev2Doc.endAt,
          timezone: rev2Doc.timezone,
          metrics: rev2Doc.metrics,
          status: ReportDocumentStatus.summaryReady,
          summary: longSummary,
          snapshotId: rev2Doc.snapshotId,
          isDraft: false,
          revision: rev2Doc.revision,
          summaryHash: rev2Doc.metricsHash,
          summaryRevision: rev2Doc.revision,
          createdAt: rev2Doc.createdAt,
          updatedAt: rev2Doc.updatedAt,
        );
        final bytes = await buildReportPdfBytes(multiPageDoc);
        final parsed = _extractPdf(bytes);
        multiPageCount = parsed.pageCount;
        expect(multiPageCount, greaterThanOrEqualTo(3));
        multiPagePdfFile = File(
          '${reviewDir.path}/november-long-cjk-multipage.pdf',
        )..writeAsBytesSync(bytes, flush: true);

        final comparison = <String, Object?>{
          'generated_by': 'test/features/reports/report_pdf_test.dart',
          'model_calls_during_all_exports': gateway.calls - callsBeforeExport,
          'multipage_sample': <String, Object?>{
            'pdf': multiPagePdfFile.path,
            'pages': multiPageCount,
            'bytes': multiPagePdfFile.lengthSync(),
          },
          'revisions_and_cases': <String, Object?>{
            'november_rev2_current': _auditRecord(
              rev2Doc,
              rev2Out.markdown,
              rev2Out.pdfText,
              rev2Out.md,
              rev2Out.png,
              rev2Out.pdf,
            ),
            'november_rev1_historical': _auditRecord(
              rev1Doc,
              rev1Out.markdown,
              rev1Out.pdfText,
              rev1Out.md,
              rev1Out.png,
              rev1Out.pdf,
            ),
            'november_draft_stale_summary': _auditRecord(
              staleDraftDoc,
              staleOut.markdown,
              staleOut.pdfText,
              staleOut.md,
              staleOut.png,
              staleOut.pdf,
            ),
            'may_empty_month': _auditRecord(
              emptyMonthDoc,
              emptyOut.markdown,
              emptyOut.pdfText,
              emptyOut.md,
              emptyOut.png,
              emptyOut.pdf,
            ),
            'october_legacy_v13': _auditRecord(
              legacyExportDoc,
              legacyOut.markdown,
              legacyOut.pdfText,
              legacyOut.md,
              legacyOut.png,
              legacyOut.pdf,
            ),
          },
        };
        File('${reviewDir.path}/same-revision-comparison.json')
            .writeAsStringSync(
              const JsonEncoder.withIndent('  ').convert(comparison),
              flush: true,
            );
      });

      // Exports never triggered a single model request.
      expect(gateway.calls, callsBeforeExport);

      // Verify Revision 1 vs Revision 2 stay strictly distinct across exports.
      expect(rev1Out.markdown, contains('第 1 版'));
      expect(rev1Out.markdown, contains('- 完成：3'));
      expect(rev1Out.markdown, contains('结转 2 项'));
      expect(rev1Out.pdfText, contains('第 1 版'));
      expect(rev1Out.pdfText, contains('十一月定稿第1版总结：完成 3 项，结转 2 项。'));

      expect(rev2Out.markdown, contains('第 2 版'));
      expect(rev2Out.markdown, contains('- 完成：4'));
      expect(rev2Out.markdown, contains('80%（4/5）'));
      expect(rev2Out.markdown, contains('结转 1 项'));
      expect(rev2Out.pdfText, contains('第 2 版'));
      expect(rev2Out.pdfText, contains('4/5'));
      expect(rev2Out.pdfText, contains('每月账单核对'));
      expect(
        rev2Out.pdfText,
        contains('十一月定稿第2版总结：补录核实后完成 4 项，到期完成率 80%（4/5），结转 1 项。'),
      );

      // Stale summary clearly marked in both Markdown and PDF.
      expect(staleOut.markdown, contains('总结已过期'));
      expect(staleOut.pdfText, contains('总结已过期'));
      expect(staleOut.pdfText, contains('十一月总结原文：按期推进核心交付，保留两项结转下月处理。'));

      // Legacy v13 report keeps v1 basis and original nickname/prose.
      expect(legacyOut.markdown, contains('旧口径 v1'));
      expect(legacyOut.markdown, contains('林工（旧称）'));
      expect(legacyOut.pdfText, contains('十月旧归档原文：schema 13 升级后原样可读。'));
    },
  );
}
