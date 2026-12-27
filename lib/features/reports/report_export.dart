import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../app/exports.dart';
import '../../domain/reports/report_documents.dart';
import '../../l10n/strings.dart';
import 'report_production.dart';

String _cell(String text) => text
    .replaceAll(r'\', r'\\')
    .replaceAll('|', r'\|')
    .replaceAll(RegExp(r'[\r\n]+'), ' ');

/// Deterministic Markdown of a report. Numbers come from the frozen snapshot;
/// the summary paragraph is quoted verbatim when present.
String reportMarkdown(ReportDocument report) {
  final metrics = report.metrics;
  final (:start, :lastDay) = productionPeriodDays(report);
  String two(int n) => n.toString().padLeft(2, '0');
  final period =
      '${start.year}-${two(start.month)}-${two(start.day)} ~ '
      '${lastDay.year}-${two(lastDay.month)}-${two(lastDay.day)}';
  final rate = metrics.completion.value;
  final buffer = StringBuffer()
    ..writeln('# ${productionKindLabel(report)} $period')
    ..writeln()
    ..writeln(strings.user(metrics.nickname))
    ..writeln(strings.added(metrics.created))
    ..writeln(strings.completedReportmarkdown(metrics.completed))
    ..writeln(
      '${strings.completionRate(rate == null ? '—' : '${rate.toStringAsFixed(1)}%')}'
      '（${metrics.completion.numerator}/${metrics.completion.denominator}）',
    )
    ..writeln(
      strings.unfinishedAtPeriodEndIncludingOverdue(
        metrics.openAtEnd,
        metrics.overdueAtEnd,
      ),
    )
    ..writeln(
      strings.tableRecordsIncludingAddedThisPeriod(
        metrics.dataRowsTotal,
        metrics.dataRowsCreated,
      ),
    );
  if (metrics.previousCompleted != null) {
    buffer.writeln(
      strings.completedLastPeriod(metrics.previousCompleted.toString()),
    );
  }
  buffer
    ..writeln()
    ..writeln(strings.categories)
    ..writeln()
    ..writeln(strings.categoryAddedCompleted)
    ..writeln('|---|---|---|');
  for (final category in metrics.byCategory) {
    buffer.writeln(
      '| ${_cell(category.name)} | ${category.created} | ${category.completed} |',
    );
  }
  buffer
    ..writeln()
    ..writeln(strings.summaryReportmarkdown)
    ..writeln()
    ..writeln(report.summary ?? strings.noSummaryYet)
    ..writeln()
    ..writeln('---')
    ..writeln(strings.method(metrics.completion.label))
    ..writeln(strings.snapshot(report.snapshotId));
  return buffer.toString();
}

/// Prefer 3x output. Cap the raster size of tall large-print reports to
/// avoid holding an oversized RGBA image alongside its encoded PNG.
Future<File> exportReportPosterPng(
  GlobalKey boundaryKey,
  ReportDocument report,
  Directory directory,
) async {
  final boundary =
      boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null ||
      !boundary.attached ||
      !boundary.hasSize ||
      boundary.size.isEmpty ||
      boundary.debugNeedsPaint) {
    throw PlatformException(code: 'poster_not_ready');
  }
  final size = boundary.size;
  final ratio = math.min(
    3.0,
    math.min(
      8192 / size.longestSide,
      math.sqrt(8000000 / (size.width * size.height)),
    ),
  );
  final image = await boundary.toImage(pixelRatio: ratio);
  final ByteData? data;
  try {
    data = await image.toByteData(format: ui.ImageByteFormat.png);
  } finally {
    image.dispose();
  }
  if (data == null) {
    throw PlatformException(code: 'poster_encode_failed');
  }
  return writeReportPng(directory, report.id, Uint8List.sublistView(data));
}
