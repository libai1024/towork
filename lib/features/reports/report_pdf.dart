import 'dart:typed_data';

import 'package:flutter/painting.dart';

import '../../domain/reports/report_documents.dart';
import '../../l10n/strings.dart';
import 'report_pdf_layout.dart';
import 'report_pdf_model.dart';

/// Offline paginated A4 PDF built directly from [ReportDocument] without
/// poster screenshot stitching, network requests or model invocations.
Future<Uint8List> buildReportPdfBytes(
  ReportDocument report, {
  bool Function()? active,
}) => buildStructuredReportPdfBytes(
  StructuredReportView.from(report),
  active: active,
);

Future<Uint8List> buildStructuredReportPdfBytes(
  StructuredReportView view, {
  bool Function()? active,
}) async {
  final doc = ReportPdfFlowCanvas(active: active);
  final p = doc.palette;

  // 1. Header & revision/state metadata
  await doc.drawFlowingText(
    '${view.kindLabel}  ${view.isoPeriodRange}  ${view.timezone}',
    textStyle: doc.style(10.5, 15, FontWeight.w500, p.labelTertiary),
    background: p.bgPrimary,
  );
  doc.addGap(4);
  await doc.drawFlowingText(
    view.periodLabel,
    textStyle: doc.style(20, 27, FontWeight.w600, p.labelPrimary),
    background: p.bgPrimary,
  );
  doc.addGap(8);
  final metaParts = <String>[
    '${strings.status}: ${view.periodStateText}',
    view.revisionLabel,
    view.summaryStatusText,
    if (view.nickname.trim().isNotEmpty)
      strings.user(view.nickname).replaceFirst(RegExp(r'^-\s*'), ''),
  ];
  await doc.drawBoxedParagraph(
    metaParts.join('    '),
    textStyle: doc.style(10.5, 16, FontWeight.w500, p.labelSecondary),
    fill: p.bgGround,
    border: p.separator,
    padX: 10,
    padY: 7,
  );
  doc.addGap(14);

  // 2. Core four metrics + basis
  final rateDetail = view.rateValue == null
      ? view.rateComparison
      : '${view.rateFraction}  ${view.rateComparison}';
  await doc.drawMetricCardsGrid(<PdfMetricCardSpec>[
    PdfMetricCardSpec(
      label: strings.complete,
      value: '${view.completed}',
      sub: view.countComparison,
    ),
    PdfMetricCardSpec(
      label: view.rateTitle,
      value: view.rateRoundedLabel,
      sub: rateDetail,
    ),
    PdfMetricCardSpec(
      label: view.carryTitle,
      value: '${view.carried}',
      sub: view.metricsVersion == 1 ? '' : strings.reportCarryBasis,
      emphasized: view.carried > 0,
    ),
    PdfMetricCardSpec(
      label: strings.add,
      value: '${view.created}',
      sub: '${strings.unfinishedAtPeriodEnd}: ${view.openAtEnd}',
    ),
  ]);
  await doc.drawFlowingText(
    '${view.rateBasis}  '
    '${strings.totalRows(view.dataRowsTotal)} / '
    '${strings.rowsAddedThisPeriod(view.dataRowsCreated)}',
    textStyle: doc.style(9.5, 14, FontWeight.w400, p.labelTertiary),
    background: p.bgPrimary,
  );
  doc.addGap(14);

  // 3. Monthly routines
  if (view.showRoutinesSection) {
    await doc.drawSectionHeading(strings.reportMonthlyRoutines);
    if (view.routines.isEmpty) {
      await doc.drawBoxedParagraph(
        strings.reportNoRoutines,
        textStyle: doc.style(10.5, 15, FontWeight.w400, p.labelSecondary),
        fill: p.bgGround,
        border: p.separator,
      );
    } else {
      await doc.drawTwoColumnRow(
        leftText: strings.reportMonthlyRoutines,
        rightText: strings.reportRoutineCompletedColumn,
        header: true,
      );
      for (final item in view.routines) {
        await doc.drawTwoColumnRow(
          leftText: item.title,
          rightText: '${item.completed}/${item.total}',
        );
      }
    }
    doc.addGap(12);
  }

  // 4. Weekly breakdown
  if (view.weeks.isNotEmpty) {
    await doc.drawSectionHeading(strings.reportWeekBreakdown);
    for (final week in view.weeks) {
      await doc.drawTwoColumnRow(
        leftText: week.label,
        rightText: strings.reportWeekFigures(week.created, week.completed),
      );
    }
    doc.addGap(12);
  }

  // 5. Categories
  await doc.drawSectionHeading(strings.byCategory);
  if (view.categories.isEmpty) {
    await doc.drawBoxedParagraph(
      strings.noCategoryRecordsThisPeriod,
      textStyle: doc.style(10.5, 15, FontWeight.w400, p.labelSecondary),
      fill: p.bgGround,
      border: p.separator,
    );
  } else {
    await doc.drawThreeColumnRow(
      name: strings.category,
      col2: strings.add,
      col3: strings.complete,
      header: true,
    );
    for (final cat in view.categories) {
      await doc.drawThreeColumnRow(
        name: cat.name,
        col2: '${cat.created}',
        col3: '${cat.completed}',
        dotColor: p.categoryAccent(Color(cat.colorValue)),
      );
    }
  }
  doc.addGap(12);

  // 6. Carried-over tasks
  if (view.carryItems.isNotEmpty) {
    await doc.drawSectionHeading(
      '${strings.reportCarryList} (${view.carryItems.length})',
    );
    for (final item in view.carryItems) {
      await doc.drawBoxedParagraph(
        item.title,
        textStyle: doc.style(10.5, 15.5, FontWeight.w400, p.labelPrimary),
        fill: p.bgGround,
        border: p.separator,
        padX: 10,
        padY: 6,
      );
      doc.addGap(4);
    }
    doc.addGap(8);
  }

  // 7. Summary (clearly distinguishing stale summary while keeping verbatim text)
  await doc.drawSectionHeading(strings.summaryBuild);
  if (view.summaryStale) {
    await doc.drawAccentCallout(strings.reportSummaryOutdatedNote);
    doc.addGap(6);
  }
  if (view.summary case final prose?) {
    await doc.drawFlowingText(
      prose,
      textStyle: doc.style(
        11,
        17.5,
        FontWeight.w400,
        view.summaryStale ? p.labelSecondary : p.labelPrimary,
      ),
      background: p.bgPrimary,
    );
  } else {
    await doc.drawFlowingText(
      view.summaryFailed
          ? strings.summaryFailedSnapshotRetained
          : strings.reportSummaryEmpty,
      textStyle: doc.style(10.5, 16, FontWeight.w400, p.labelTertiary),
      background: p.bgPrimary,
    );
  }
  doc.addGap(14);

  // 8. Audit footer
  doc.ensureSpace(67);
  doc.drawDivider();
  doc.addGap(8);
  final footerStyle = doc.style(9, 13.5, FontWeight.w400, p.labelTertiary);
  for (final line in <String>[
    strings.method(view.rateBasis),
    strings.periodUsesTheTimeZone(view.timezone),
    strings.snapshot(view.snapshotId),
  ]) {
    await doc.drawFlowingText(
      line,
      textStyle: footerStyle,
      background: p.bgPrimary,
    );
  }

  return doc.finalize(
    footerLeftLabel:
        '${view.kindLabel} ${view.isoPeriodRange}  '
        '${view.periodStateText} v${view.revision}',
  );
}
