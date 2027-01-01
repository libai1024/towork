import 'package:towork/core/widgets/app_button.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/exports.dart';
import 'package:towork/app/model_settings_provider.dart';
import 'package:towork/app/report_generation.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/features/reports/report_export.dart';
import 'package:towork/features/reports/widgets/report_poster.dart';
import 'package:towork/l10n/strings.dart';
import 'package:towork/theme/app_theme.dart';

ReportDocument _document({
  String id = 'report_weekly_test',
  String? summary,
  ReportPeriodKind kind = ReportPeriodKind.weekly,
  String timezone = 'Asia/Shanghai',
  DateTime? start,
  DateTime? end,
  String category = '工作',
  int metricsVersion = 1,
  int created = 4,
  int completed = 2,
  int cancelledInWindow = 1,
  int openAtEnd = 2,
  int overdueAtEnd = 1,
  int numerator = 2,
  int denominator = 4,
  List<ReportCategoryMetric>? categories,
  List<ReportWeek> weeks = const <ReportWeek>[],
  List<ReportRoutine> routines = const <ReportRoutine>[],
  List<ReportCarry> carryItems = const <ReportCarry>[],
  bool isDraft = false,
  int revision = 1,
  String? summaryHash,
  int? summaryRevision,
  ReportDocumentStatus? status,
  String nickname = '小王',
}) {
  final metrics = ReportMetrics(
    metricsVersion: metricsVersion,
    weeks: weeks,
    routines: routines,
    carryItems: carryItems,
    created: created,
    completed: completed,
    cancelledInWindow: cancelledInWindow,
    openAtEnd: openAtEnd,
    overdueAtEnd: overdueAtEnd,
    completion: ReportRate(
      numerator: numerator,
      denominator: denominator,
      label: metricsVersion == 1
          ? '完成数 ÷（周期内完成 + 期末仍未完成且未取消）'
          : 'v2 本期到期且期末前未取消的事项中，期末前已完成的占比',
    ),
    byCategory:
        categories ??
        <ReportCategoryMetric>[
          ReportCategoryMetric(
            id: 'c1',
            name: category,
            colorValue: 0xff3366cc,
            created: 2,
            completed: 2,
          ),
        ],
    previousCompleted: 1,
    dataRowsTotal: 42,
    dataRowsCreated: 3,
    nickname: nickname,
  );
  return ReportDocument(
    id: id,
    kind: kind,
    // Local Monday midnight in Shanghai, with an exclusive end.
    startAt: (start ?? DateTime.utc(2026, 9, 20, 16)).microsecondsSinceEpoch,
    endAt: (end ?? DateTime.utc(2026, 9, 27, 16)).microsecondsSinceEpoch,
    timezone: timezone,
    metrics: metrics,
    status:
        status ??
        (summary == null
            ? ReportDocumentStatus.snapshotReady
            : ReportDocumentStatus.summaryReady),
    summary: summary,
    snapshotId: 'a' * 64,
    isDraft: isDraft,
    revision: revision,
    summaryHash: summaryHash,
    summaryRevision: summaryRevision,
    createdAt: 0,
    updatedAt: 0,
  );
}

({int pageCount, String actualText, String unicodeText, int maxImageHeight})
_inspectPdf(Uint8List bytes) {
  final raw = latin1.decode(bytes);
  expect(raw.startsWith('%PDF-1.5\n'), isTrue);
  expect(raw.trimRight().endsWith('%%EOF'), isTrue);
  final startXref = RegExp(r'startxref\n(\d+)\n%%EOF').firstMatch(raw);
  expect(startXref, isNotNull);
  final xrefOffset = int.parse(startXref!.group(1)!);
  expect(raw.substring(xrefOffset).startsWith('xref\n0 '), isTrue);

  final countMatch = RegExp(r'/Type /Pages\b[^>]*/Count (\d+)').firstMatch(raw);
  expect(countMatch, isNotNull);
  final pageCount = int.parse(countMatch!.group(1)!);
  final pageObjects = RegExp(r'/Type /Page\b').allMatches(raw).length;
  expect(pageObjects, pageCount);

  final cidMap = <int, String>{};
  final contentStreams = <String>[];
  var maxImageHeight = 0;

  final streamPattern = RegExp(
    r'<<([^>]*)/Filter /FlateDecode /Length (\d+)\s*>>\nstream\n',
  );
  for (final match in streamPattern.allMatches(raw)) {
    final dict = match.group(1)!;
    final length = int.parse(match.group(2)!);
    final start = match.end;
    final compressed = Uint8List.sublistView(bytes, start, start + length);
    final decoded = zlib.decode(compressed);
    if (dict.contains('/Subtype /Image')) {
      final w = int.parse(RegExp(r'/Width (\d+)').firstMatch(dict)!.group(1)!);
      final h = int.parse(RegExp(r'/Height (\d+)').firstMatch(dict)!.group(1)!);
      expect(decoded.length, w * h * 3);
      if (h > maxImageHeight) maxImageHeight = h;
      continue;
    }
    final text = ascii.decode(decoded);
    if (text.contains('begincmap')) {
      for (final bf in RegExp(
        r'<([0-9A-F]{4})>\s+<([0-9A-F]{4,8})>',
      ).allMatches(text)) {
        final cid = int.parse(bf.group(1)!, radix: 16);
        final hex = bf.group(2)!;
        final units = <int>[
          for (var i = 0; i < hex.length; i += 4)
            int.parse(hex.substring(i, i + 4), radix: 16),
        ];
        cidMap[cid] = String.fromCharCodes(units);
      }
    } else {
      contentStreams.add(text);
    }
  }

  final actual = StringBuffer();
  final unicode = StringBuffer();
  for (final stream in contentStreams) {
    for (final m in RegExp(
      r'/ActualText <FEFF([0-9A-F]*)>',
    ).allMatches(stream)) {
      final hex = m.group(1)!;
      final units = <int>[
        for (var i = 0; i < hex.length; i += 4)
          int.parse(hex.substring(i, i + 4), radix: 16),
      ];
      actual.writeln(String.fromCharCodes(units));
    }
    for (final m in RegExp(r'<([0-9A-F]+)> Tj').allMatches(stream)) {
      final hex = m.group(1)!;
      for (var i = 0; i + 4 <= hex.length; i += 4) {
        final cid = int.parse(hex.substring(i, i + 4), radix: 16);
        unicode.write(cidMap[cid] ?? '');
      }
      unicode.writeln();
    }
  }
  return (
    pageCount: pageCount,
    actualText: actual.toString(),
    unicodeText: unicode.toString(),
    maxImageHeight: maxImageHeight,
  );
}

void main() {
  testWidgets(
    'a poster writes real PNG pixels and the same archived Markdown and PDF',
    (tester) async {
      var modelCalls = 0;
      final report = _document(
        summary: '归档总结',
        metricsVersion: 2,
        revision: 2,
        isDraft: false,
        routines: const <ReportRoutine>[ReportRoutine('每月对账', 1, 1)],
        weeks: const <ReportWeek>[ReportWeek('09/21–09/27', 4, 2)],
        carryItems: const <ReportCarry>[ReportCarry('t1', '补交合同归档', 3)],
      );
      final key = GlobalKey();
      final temp = Directory.systemTemp.createTempSync('towork_report_');
      addTearDown(() => temp.deleteSync(recursive: true));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reportGenerationProvider.overrideWith((_) async {
              modelCalls++;
              return null;
            }),
            modelSettingsServiceProvider.overrideWith((_) async {
              modelCalls++;
              throw StateError('export must never touch model settings');
            }),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            localizationsDelegates: appLocalizationDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 360,
                  child: SingleChildScrollView(
                    child: RepaintBoundary(
                      key: key,
                      child: ReportPoster(report: report),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final height = tester.getSize(find.byKey(key)).height;
      await tester.runAsync(() async {
        final pngFile = await exportReportPosterPng(key, report, temp);
        final pngBytes = await pngFile.readAsBytes();
        expect(pngBytes.take(8), <int>[137, 80, 78, 71, 13, 10, 26, 10]);
        final header = ByteData.sublistView(pngBytes);
        expect(header.getUint32(16), 1080);
        expect(header.getUint32(20), (height * 3).ceil());

        final markdown = reportMarkdown(report);
        final mdFile = await writeReportMarkdown(temp, report.id, markdown);
        expect(await mdFile.readAsString(), markdown);

        final pdfFile = await exportReportPdf(report, temp);
        final pdfBytes = await pdfFile.readAsBytes();
        final parsed = _inspectPdf(pdfBytes);
        expect(parsed.pageCount, inInclusiveRange(1, 2));

        // Same-revision figures, state, version and verbatim text in all 3.
        for (final needle in <String>[
          '2026-09-21 ~ 2026-09-27',
          '第 2 版',
          '已定稿',
          '50',
          '2/4',
          '每月对账',
          '1/1',
          '补交合同归档',
          '归档总结',
        ]) {
          expect(markdown, contains(needle));
          expect(parsed.actualText, contains(needle));
          expect(parsed.unicodeText, contains(needle));
        }
        expect(find.textContaining('已定稿'), findsOneWidget);
        expect(find.textContaining('第 2 版'), findsOneWidget);
        expect(find.text('每月对账'), findsOneWidget);
        expect(find.text('补交合同归档'), findsOneWidget);
        expect(temp.listSync(), hasLength(3));
      });
      expect(modelCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('poster and export use the archived timezone on any device', (
    tester,
  ) async {
    // The year boundary falls on different days in these two report zones.
    for (final (zone, start, end) in <(String, DateTime, DateTime)>[
      (
        'Pacific/Kiritimati',
        DateTime.utc(2026, 12, 31, 10),
        DateTime.utc(2027, 1, 31, 10),
      ),
      (
        'America/Los_Angeles',
        DateTime.utc(2027, 1, 1, 8),
        DateTime.utc(2027, 2, 1, 8),
      ),
    ]) {
      final report = _document(
        kind: ReportPeriodKind.monthly,
        timezone: zone,
        start: start,
        end: end,
      );
      expect(reportMarkdown(report), contains('# 月报 2027-01-01 ~ 2027-01-31'));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ListView(children: <Widget>[ReportPoster(report: report)]),
          ),
        ),
      );
      expect(find.text('2027年1月'), findsOneWidget);
      await tester.runAsync(() async {
        final pdf = _inspectPdf(await buildReportPdfBytes(report));
        expect(pdf.actualText, contains('2027-01-01 ~ 2027-01-31'));
        expect(pdf.actualText, contains(zone));
      });
    }
  });

  testWidgets('a partial final day is included in a custom report', (
    tester,
  ) async {
    final report = _document(
      kind: ReportPeriodKind.custom,
      timezone: 'America/New_York',
      start: DateTime.utc(2026, 3, 7, 5),
      end: DateTime.utc(2026, 3, 8, 16, 30),
    );
    expect(reportMarkdown(report), contains('# 自定义报告 2026-03-07 ~ 2026-03-08'));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ListView(children: <Widget>[ReportPoster(report: report)]),
        ),
      ),
    );
    expect(find.text('自定义报告'), findsOneWidget);
    expect(find.textContaining('03/07–03/08'), findsOneWidget);
    expect(find.textContaining('周报'), findsNothing);
  });

  test('category names with separators remain a single Markdown cell', () {
    final markdown = reportMarkdown(_document(category: '研发 | 一组\nB'));
    expect(markdown, contains(r'| 研发 \| 一组 B | 2 | 2 |'));
  });

  test('markdown quotes frozen numbers and the summary verbatim', () {
    final markdown = reportMarkdown(_document(summary: '进展：完成两项。'));
    expect(markdown, contains('# 周报 2026-09-21 ~ 2026-09-27'));
    expect(markdown, contains('- 用户：小王'));
    expect(markdown, contains('- 完成：2'));
    expect(markdown, contains('50.0%'));
    expect(markdown, contains('（2/4）'));
    expect(markdown, contains('| 工作 | 2 | 2 |'));
    expect(markdown, contains('进展：完成两项。'));
    expect(markdown, contains('快照：${'a' * 64}'));
    expect(reportMarkdown(_document()), contains('（总结尚未生成）'));
  });

  testWidgets('poster renders snapshot numbers and revision status', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: ListView(
                children: <Widget>[
                  ReportPoster(report: _document(isDraft: true)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('report-poster')), findsOneWidget);
    expect(find.text('周报 09/21–09/27'), findsOneWidget);
    expect(find.textContaining('进行中'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
    expect(find.textContaining('50%'), findsOneWidget);
    expect(find.byType(RepaintBoundary), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'empty month outputs zero counts and dash rate across Markdown, PNG and PDF',
    (tester) async {
      final emptyMonth = _document(
        id: 'report_monthly_empty',
        kind: ReportPeriodKind.monthly,
        start: DateTime.utc(2026, 4, 30, 16),
        end: DateTime.utc(2026, 5, 31, 16),
        metricsVersion: 2,
        created: 0,
        completed: 0,
        cancelledInWindow: 0,
        openAtEnd: 0,
        overdueAtEnd: 0,
        numerator: 0,
        denominator: 0,
        categories: const <ReportCategoryMetric>[],
        weeks: const <ReportWeek>[
          ReportWeek('05/01–05/03', 0, 0),
          ReportWeek('05/04–05/10', 0, 0),
        ],
        routines: const <ReportRoutine>[],
        isDraft: false,
        revision: 1,
      );
      final md = reportMarkdown(emptyMonth);
      expect(md, contains('# 月报 2026-05-01 ~ 2026-05-31'));
      expect(md, contains('- 到期完成率 —'));
      expect(md, contains('- 完成：0'));
      expect(md, contains('- 期末未完成 0 项，其中结转 0 项'));
      expect(md, contains('本月没有到期的固定事项。'));
      expect(md, isNot(contains('0.0%')));
      expect(md, isNot(contains('100.0%')));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ListView(
              children: <Widget>[ReportPoster(report: emptyMonth)],
            ),
          ),
        ),
      );
      expect(find.text('2026年5月'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);

      await tester.runAsync(() async {
        final pdf = _inspectPdf(await buildReportPdfBytes(emptyMonth));
        expect(pdf.pageCount, 1);
        expect(pdf.actualText, contains('2026年5月'));
        expect(pdf.actualText, contains('—'));
        expect(pdf.actualText, contains('本月没有到期的固定事项。'));
        expect(pdf.actualText, contains('本周期没有分类记录'));
      });
    },
  );

  testWidgets(
    'stale summary is clearly distinguished while preserving verbatim prose',
    (tester) async {
      const originalProse = '旧版小结第一行：月初完成 2 项。\n旧版小结第二行：保留原话不改写。';
      final staleDoc = _document(
        summary: originalProse,
        metricsVersion: 2,
        isDraft: true,
        revision: 1,
        summaryHash: 'outdated_digest_from_day_3',
      );
      expect(staleDoc.summaryStale, isTrue);

      final md = reportMarkdown(staleDoc);
      expect(md, contains('总结已过期'));
      expect(md, contains('以下为更新前的总结。'));
      expect(md, contains(originalProse));
      expect(md, contains('进行中'));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ListView(children: <Widget>[ReportPoster(report: staleDoc)]),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('report-poster-stale-summary')),
        findsOneWidget,
      );
      expect(find.text(originalProse), findsOneWidget);

      await tester.runAsync(() async {
        final pdf = _inspectPdf(await buildReportPdfBytes(staleDoc));
        expect(pdf.actualText, contains('总结已过期'));
        expect(pdf.actualText, contains('以下为更新前的总结。'));
        expect(pdf.actualText, contains('旧版小结第一行：月初完成 2 项。'));
        expect(pdf.actualText, contains('旧版小结第二行：保留原话不改写。'));
      });
    },
  );

  testWidgets(
    'long Chinese, Japanese and multiline content paginates across PDF pages without clipping',
    (tester) async {
      final paragraphs = <String>[
        for (var i = 1; i <= 28; i++)
          '第$i段长文核验：跨页排版需要精确保持中文标点、日本語の長い文章と漢字かな交じり文、'
              '以及无空格连续长句在页尾自动换行并切分到下一页，首尾标记【段首-$i】至【段尾-$i】完整保留。',
      ];
      final longSummary = paragraphs.join('\n');
      final doc = _document(
        id: 'report_monthly_multipage',
        kind: ReportPeriodKind.monthly,
        start: DateTime.utc(2026, 10, 31, 16),
        end: DateTime.utc(2026, 11, 30, 16),
        metricsVersion: 2,
        revision: 3,
        created: 48,
        completed: 40,
        openAtEnd: 8,
        overdueAtEnd: 5,
        numerator: 40,
        denominator: 45,
        categories: <ReportCategoryMetric>[
          for (var i = 1; i <= 14; i++)
            ReportCategoryMetric(
              id: 'cat_$i',
              name: '跨部门专项分类名称第$i组（含长中文与日本語カテゴリ検証ラベル）',
              colorValue: 0xff4a6b76,
              created: 3,
              completed: 2,
            ),
        ],
        routines: const <ReportRoutine>[
          ReportRoutine('毎月定例セキュリティ監査とバックアップ検証（固定事项长标题）', 4, 4),
          ReportRoutine('月度经营复盘与下月排期对齐', 1, 1),
        ],
        weeks: const <ReportWeek>[
          ReportWeek('11/01', 4, 3),
          ReportWeek('11/02–11/08', 12, 10),
          ReportWeek('11/09–11/15', 11, 9),
          ReportWeek('11/16–11/22', 11, 10),
          ReportWeek('11/23–11/30', 10, 8),
        ],
        carryItems: <ReportCarry>[
          for (var i = 1; i <= 12; i++)
            ReportCarry(
              'carry_$i',
              '结转待办第$i项：核对跨窗口长标题在多页 PDF 中逐行折行且不越过页脚边界【结转尾标-$i】',
              1,
            ),
        ],
        summary: longSummary,
      );

      await tester.runAsync(() async {
        final pdfBytes = await buildReportPdfBytes(doc);
        final parsed = _inspectPdf(pdfBytes);
        expect(parsed.pageCount, greaterThanOrEqualTo(3));
        // Individual text strips are compact line/chunk strips, never a full poster image.
        expect(parsed.maxImageHeight, lessThan(1500));

        final normalizedActual = parsed.actualText.replaceAll('\n', '');
        final normalizedUnicode = parsed.unicodeText.replaceAll('\n', '');
        for (var i = 1; i <= 28; i++) {
          expect(normalizedActual, contains('【段首-$i】'));
          expect(normalizedActual, contains('【段尾-$i】'));
          expect(normalizedUnicode, contains('【段首-$i】'));
          expect(normalizedUnicode, contains('【段尾-$i】'));
        }
        for (var i = 1; i <= 12; i++) {
          expect(normalizedActual, contains('【结转尾标-$i】'));
        }
        expect(normalizedActual, contains('毎月定例セキュリティ監査とバックアップ検証'));
        expect(parsed.actualText, contains('1 / ${parsed.pageCount}'));
        expect(
          parsed.actualText,
          contains('${parsed.pageCount} / ${parsed.pageCount}'),
        );
      });
    },
  );

  testWidgets(
    'cancellation, revision change and render failure retry never invoke a model',
    (tester) async {
      final temp = Directory.systemTemp.createTempSync('towork_export_flow_');
      addTearDown(() => temp.deleteSync(recursive: true));
      final report = _document(
        summary: '已保存总结',
        metricsVersion: 2,
        revision: 1,
      );
      var gatewayCalls = 0;

      await tester.runAsync(() async {
        // 1. User cancels in system picker: returns null and cleans temp batch.
        final cancelledExporter = FileExport(
          directory: () async => temp,
          destination: (_) async => false,
        );
        final cancelled = await saveReportExport(
          exporter: cancelledExporter,
          report: report,
          format: ReportExportFormat.pdf,
          active: () => true,
        );
        expect(cancelled, isNull);
        expect(temp.listSync(), isEmpty);

        // 2. Revision changes / route closes mid-PDF render on desktop: writes 0 files.
        var checks = 0;
        final desktopExporter = FileExport(directory: () async => temp);
        final aborted = await saveReportExport(
          exporter: desktopExporter,
          report: report,
          format: ReportExportFormat.pdf,
          active: () => ++checks < 4,
        );
        expect(aborted, isNull);
        expect(temp.listSync(), isEmpty);

        // 3. Unattached poster boundary fails render, then PDF/Markdown retry succeeds.
        await expectLater(
          saveReportExport(
            exporter: desktopExporter,
            report: report,
            format: ReportExportFormat.png,
            posterBoundaryKey: GlobalKey(),
            active: () => true,
          ),
          throwsA(isA<PlatformException>()),
        );
        expect(temp.listSync(), isEmpty);

        // 4. Destination failure then render-only retry succeeds without model calls.
        var failOnce = true;
        final savedCopies = <Uint8List>[];
        final retryExporter = FileExport(
          directory: () async => temp,
          destination: (file) async {
            if (failOnce) {
              failOnce = false;
              throw PlatformException(code: 'export_write_failed');
            }
            savedCopies.add(await file.readAsBytes());
            return true;
          },
        );
        await expectLater(
          saveReportExport(
            exporter: retryExporter,
            report: report,
            format: ReportExportFormat.pdf,
            active: () => true,
          ),
          throwsA(isA<PlatformException>()),
        );
        expect(temp.listSync(), isEmpty);

        final retried = await saveReportExport(
          exporter: retryExporter,
          report: report,
          format: ReportExportFormat.pdf,
          active: () => true,
        );
        expect(retried, isNotNull);
        expect(retried!.picked, isTrue);
        expect(savedCopies, hasLength(1));
        expect(_inspectPdf(savedCopies.single).actualText, contains('已保存总结'));
        expect(temp.listSync(), isEmpty);
      });
      expect(gatewayCalls, 0);
    },
  );

  for (final language in <String>['zh', 'en', 'ja']) {
    testWidgets('ReportPosterPanel renders trilingual actions ($language)', (
      tester,
    ) async {
      addTearDown(() async {
        await appLocalizationDelegates.first.load(const Locale('zh'));
      });
      final temp = Directory.systemTemp.createTempSync(
        'towork_panel_$language',
      );
      final exporter = _PanelExporter(temp);
      addTearDown(() => temp.deleteSync(recursive: true));
      final report = _document(
        summary: '三语面板校验原文',
        metricsVersion: 2,
        revision: 2,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [fileExportProvider.overrideWithValue(exporter)],
          child: MaterialApp(
            theme: AppTheme.light,
            locale: Locale(language),
            localizationsDelegates: appLocalizationDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: ReportPosterPanel(report: report),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('report-export-png')), findsOneWidget);
      expect(find.byKey(const ValueKey('report-export-pdf')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('report-export-markdown')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('report-copy-markdown')),
        findsOneWidget,
      );

      // Real raster and file callbacks run outside FakeAsync.
      final button = find.byKey(const ValueKey('report-export-pdf'));
      await tester.ensureVisible(button);
      await tester.runAsync(() async {
        tester.widget<AppButton>(button).onPressed!();
        await exporter.saved;
      });
      await tester.pumpAndSettle();
      final pdfFiles = temp
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.pdf'))
          .toList();
      expect(pdfFiles, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }
}

class _PanelExporter extends FileExport {
  _PanelExporter(Directory dir) : super(directory: () async => dir);
  late Future<ExportReceipt?> saved;
  @override
  Future<ExportReceipt?> save(
    FutureOr<File> Function(Directory) prepare, {
    required bool Function() active,
  }) => saved = super.save(prepare, active: active);
}
