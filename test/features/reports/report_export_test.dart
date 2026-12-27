import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/exports.dart';
import 'package:towork/domain/reports/report_documents.dart';
import 'package:towork/features/reports/report_export.dart';
import 'package:towork/features/reports/widgets/report_poster.dart';
import 'package:towork/theme/app_theme.dart';

ReportDocument _document({
  String? summary,
  ReportPeriodKind kind = ReportPeriodKind.weekly,
  String timezone = 'Asia/Shanghai',
  DateTime? start,
  DateTime? end,
  String category = '工作',
}) {
  final metrics = ReportMetrics(
    created: 4,
    completed: 2,
    cancelledInWindow: 1,
    openAtEnd: 2,
    overdueAtEnd: 1,
    completion: const ReportRate(
      numerator: 2,
      denominator: 4,
      label: '完成数 ÷（周期内完成 + 期末仍未完成且未取消）',
    ),
    byCategory: [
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
    nickname: '小王',
  );
  return ReportDocument(
    id: 'report_weekly_test',
    kind: kind,
    // Local Monday midnight in Shanghai, with an exclusive end.
    startAt: (start ?? DateTime.utc(2026, 9, 20, 16)).microsecondsSinceEpoch,
    endAt: (end ?? DateTime.utc(2026, 9, 27, 16)).microsecondsSinceEpoch,
    timezone: timezone,
    metrics: metrics,
    status: summary == null
        ? ReportDocumentStatus.snapshotReady
        : ReportDocumentStatus.summaryReady,
    summary: summary,
    snapshotId: 'a' * 64,
    createdAt: 0,
    updatedAt: 0,
  );
}

void main() {
  testWidgets(
    'a poster writes real PNG pixels and the same archived Markdown',
    (tester) async {
      final report = _document(summary: '归档总结');
      final key = GlobalKey();
      final temp = Directory.systemTemp.createTempSync('towork_report_');
      addTearDown(() => temp.deleteSync(recursive: true));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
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
      );
      await tester.pumpAndSettle();
      final height = tester.getSize(find.byKey(key)).height;
      await tester.runAsync(() async {
        final file = await exportReportPosterPng(key, report, temp);
        final bytes = await file.readAsBytes();
        expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
        final header = ByteData.sublistView(bytes);
        expect(header.getUint32(16), 1080);
        expect(header.getUint32(20), (height * 3).ceil());
        final markdown = reportMarkdown(report);
        final text = await writeReportMarkdown(temp, report.id, markdown);
        expect(await text.readAsString(), markdown);
        expect(temp.listSync(), hasLength(2));
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('poster and export use the archived timezone on any device', (
    tester,
  ) async {
    // The year boundary falls on different days in these two report zones.
    for (final (zone, start, end) in [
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
            body: ListView(children: [ReportPoster(report: report)]),
          ),
        ),
      );
      expect(find.text('2027年1月'), findsOneWidget);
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
          body: ListView(children: [ReportPoster(report: report)]),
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

  testWidgets('poster renders snapshot numbers and snapshot id', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: ListView(children: [ReportPoster(report: _document())]),
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('report-poster')), findsOneWidget);
    expect(find.text('周报 09/21–09/27'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
    expect(find.textContaining('50%'), findsOneWidget);
    expect(find.byType(RepaintBoundary), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
