import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../app/exports.dart';
import '../../domain/reports/report_documents.dart';
import '../../l10n/strings.dart';
import 'report_pdf.dart';
import 'report_pdf_model.dart';

export 'report_pdf.dart'
    show buildReportPdfBytes, buildStructuredReportPdfBytes;
export 'report_pdf_model.dart' show ReportExportCancelled, StructuredReportView;

enum ReportExportFormat { png, pdf, markdown }

String _cell(String text) => text
    .replaceAll(r'\', r'\\')
    .replaceAll('|', r'\|')
    .replaceAll(RegExp(r'[\r\n]+'), ' ');

/// Deterministic Markdown rendered from the shared [StructuredReportView].
/// Numbers come from the frozen snapshot and summary prose is quoted verbatim.
String reportMarkdown(ReportDocument report) {
  final view = StructuredReportView.from(report);
  final buffer = StringBuffer()
    ..writeln('# ${view.kindLabel} ${view.isoPeriodRange}')
    ..writeln()
    ..writeln(strings.user(view.nickname))
    ..writeln('- ${view.revisionLabel}')
    ..writeln(
      '- ${strings.status}：${view.periodStateText} / ${view.summaryStatusText}',
    )
    ..writeln(strings.added(view.created))
    ..writeln(strings.completedReportmarkdown(view.completed))
    ..writeln(
      view.rateDecimalLabel == null
          ? '- ${view.rateTitle} —'
          : strings.reportRateLine(
              view.rateTitle,
              view.rateDecimalLabel!,
              view.rateFraction,
            ),
    )
    ..writeln(
      view.metricsVersion == 1
          ? strings.unfinishedAtPeriodEndIncludingOverdue(
              view.openAtEnd,
              view.overdueAtEnd,
            )
          : strings.reportEndCounts(view.openAtEnd, view.carried),
    )
    ..writeln(
      strings.tableRecordsIncludingAddedThisPeriod(
        view.dataRowsTotal,
        view.dataRowsCreated,
      ),
    );
  if (view.changePoints != null) {
    buffer.writeln('- ${view.rateComparison}');
  }
  if (view.previousCompleted != null) {
    buffer.writeln(
      strings.completedLastPeriod(view.previousCompleted.toString()),
    );
  }
  if (view.showRoutinesSection) {
    buffer
      ..writeln()
      ..writeln('## ${strings.reportMonthlyRoutines}')
      ..writeln();
    if (view.routines.isEmpty) {
      buffer.writeln(strings.reportNoRoutines);
    } else {
      buffer
        ..writeln(
          '| ${strings.reportMonthlyRoutines} | ${strings.reportRoutineCompletedColumn} |',
        )
        ..writeln('|---|---|');
      for (final item in view.routines) {
        buffer.writeln(
          '| ${_cell(item.title)} | ${item.completed}/${item.total} |',
        );
      }
    }
  }
  if (view.weeks.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('## ${strings.reportWeekBreakdown}')
      ..writeln()
      ..writeln('| ${strings.period} | ${strings.add} | ${strings.complete} |')
      ..writeln('|---|---|---|');
    for (final week in view.weeks) {
      buffer.writeln(
        '| ${_cell(week.label)} | ${week.created} | ${week.completed} |',
      );
    }
  }
  buffer
    ..writeln()
    ..writeln(strings.categories)
    ..writeln()
    ..writeln(strings.categoryAddedCompleted)
    ..writeln('|---|---|---|');
  for (final category in view.categories) {
    buffer.writeln(
      '| ${_cell(category.name)} | ${category.created} | ${category.completed} |',
    );
  }
  if (view.carryItems.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('## ${strings.reportCarryList}')
      ..writeln();
    for (final item in view.carryItems) {
      buffer.writeln('- ${item.title}');
    }
  }
  buffer
    ..writeln()
    ..writeln(strings.summaryReportmarkdown)
    ..writeln();
  if (view.summaryStale) {
    buffer
      ..writeln('> ${strings.reportSummaryOutdatedNote}')
      ..writeln();
  }
  if (view.summary case final prose?) {
    buffer.writeln(prose);
  } else if (view.summaryFailed) {
    buffer.writeln(strings.summaryFailedSnapshotRetained);
  } else {
    buffer.writeln(strings.noSummaryYet);
  }
  buffer
    ..writeln()
    ..writeln('---')
    ..writeln(strings.method(view.rateBasis))
    ..writeln(strings.periodUsesTheTimeZone(view.timezone))
    ..writeln(strings.snapshot(view.snapshotId));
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

/// Offline multi-page PDF export from the frozen [ReportDocument].
Future<File> exportReportPdf(
  ReportDocument report,
  Directory directory, {
  bool Function()? active,
}) async {
  final bytes = await buildReportPdfBytes(report, active: active);
  if (active != null && !active()) throw const ReportExportCancelled();
  return writeReportPdf(directory, report.id, bytes);
}

/// Atomic `.pdf` writer matching desktop and mobile export directory rules.
Future<File> writeReportPdf(Directory directory, String id, Uint8List bytes) {
  final stem = _safeExportStem(id, fallback: 'snapshot');
  final file = File(
    '${directory.path}/report_${stem}_${DateTime.now().microsecondsSinceEpoch}.pdf',
  );
  return Isolate.run(() => _writeAtomicPdfSync(file, bytes));
}

/// Verifies the visible [current] document still matches the [target] revision,
/// digest and summary state captured when the user initiated an export.
bool isSameReportExportTarget(ReportDocument current, ReportDocument target) =>
    current.id == target.id &&
    current.revision == target.revision &&
    current.metricsHash == target.metricsHash &&
    current.snapshotId == target.snapshotId &&
    current.updatedAt == target.updatedAt &&
    current.status == target.status &&
    current.summaryStale == target.summaryStale;

/// Unified entry point for detail-page PNG, PDF and Markdown export buttons.
/// Never invokes a model; returns `null` when busy, cancelled or inactive.
Future<ExportReceipt?> saveReportExport({
  required FileExport exporter,
  required ReportDocument report,
  required ReportExportFormat format,
  required bool Function() active,
  GlobalKey? posterBoundaryKey,
}) async {
  try {
    return await exporter.save((directory) async {
      if (!active()) throw const ReportExportCancelled();
      return switch (format) {
        ReportExportFormat.png => exportReportPosterPng(
          posterBoundaryKey ??
              (throw ArgumentError.notNull('posterBoundaryKey')),
          report,
          directory,
        ),
        ReportExportFormat.pdf => exportReportPdf(
          report,
          directory,
          active: active,
        ),
        ReportExportFormat.markdown => writeReportMarkdown(
          directory,
          report.id,
          reportMarkdown(report),
        ),
      };
    }, active: active);
  } on ReportExportCancelled {
    return null;
  }
}

String reportExportSavedMessage(
  AppLocalizations l10n,
  ReportExportFormat format,
  ExportReceipt receipt,
) => switch ((format, receipt.picked)) {
  (ReportExportFormat.png, true) => l10n.exportPosterSaved,
  (ReportExportFormat.png, false) => l10n.posterSaved(receipt.desktopPath!),
  (ReportExportFormat.pdf, true) => l10n.exportPdfSaved,
  (ReportExportFormat.pdf, false) => l10n.exported(receipt.name),
  (ReportExportFormat.markdown, true) => l10n.exportFileSaved,
  (ReportExportFormat.markdown, false) => l10n.exported(receipt.name),
};

String reportExportFailedMessage(
  AppLocalizations l10n,
  ReportExportFormat format,
) => switch (format) {
  ReportExportFormat.png => l10n.posterExportFailedTryAgain,
  ReportExportFormat.pdf => l10n.pdfExportFailedTryAgain,
  ReportExportFormat.markdown => l10n.exportFailedTryAgain,
};

String _safeExportStem(String name, {required String fallback}) {
  final safe = name
      .replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001F\u007F]'), '_')
      .trim()
      .replaceFirst(RegExp(r'^[. ]+'), '');
  final stem = StringBuffer();
  var remaining = 180;
  for (final character in safe.characters) {
    remaining -= utf8.encode(character).length;
    if (remaining < 0) break;
    stem.write(character);
  }
  final built = stem.toString().trimRight();
  return built.isEmpty ? fallback : built;
}

File _writeAtomicPdfSync(File file, Uint8List bytes) {
  if (bytes.length < 16 ||
      bytes[0] != 0x25 ||
      bytes[1] != 0x50 ||
      bytes[2] != 0x44 ||
      bytes[3] != 0x46) {
    throw const FileSystemException('Invalid PDF header');
  }
  final draft = File('${file.path}.part')..createSync(exclusive: true);
  try {
    if (file.existsSync()) {
      throw const FileSystemException('Export already exists');
    }
    final writer = draft.openSync(mode: FileMode.writeOnly);
    try {
      writer.writeFromSync(bytes);
      writer.flushSync();
    } finally {
      writer.closeSync();
    }
    return draft.renameSync(file.path);
  } finally {
    if (draft.existsSync()) draft.deleteSync();
  }
}
