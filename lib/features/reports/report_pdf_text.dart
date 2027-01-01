import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:characters/characters.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import 'report_pdf_model.dart';
import 'report_pdf_writer.dart';

/// Offline text measurement, grapheme-safe multi-page CJK line splitting and
/// compressed RGB strip rasterization with deterministic resource disposal.
class PdfTextLayouter {
  const PdfTextLayouter({this.active});

  static const double rasterScale = 2.0;
  static const double stripPad = 1.5;

  final bool Function()? active;

  void checkActive() {
    if (active != null && !active!()) throw const ReportExportCancelled();
  }

  /// Returns the UTF-16 prefix length of [text] that fits within
  /// [availableHeight] at [maxWidth], snapped to a grapheme cluster boundary.
  /// Returns `0` only when [allowZero] is true and not a single line fits.
  int measureFittingPrefix(
    String text, {
    required TextStyle style,
    required double maxWidth,
    required double availableHeight,
    required bool allowZero,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    );
    try {
      painter.layout(maxWidth: maxWidth);
      final lines = painter.computeLineMetrics();
      if (painter.height <= availableHeight + 0.5 || lines.length <= 1) {
        if (painter.height > availableHeight + 0.5 && allowZero) return 0;
        return text.length;
      }
      var fit = 0;
      for (final line in lines) {
        if (line.baseline + line.descent <= availableHeight + 0.5) {
          fit++;
        } else {
          break;
        }
      }
      if (fit == 0) return allowZero ? 0 : _firstClusterLength(text);
      if (fit >= lines.length) return text.length;
      var cursor = 0;
      for (var i = 0; i < fit; i++) {
        final range = painter.getLineBoundary(
          TextPosition(offset: cursor, affinity: TextAffinity.downstream),
        );
        var next = range.end;
        if (next <= cursor || next > text.length) {
          final lm = lines[i];
          next = painter
              .getPositionForOffset(
                Offset(maxWidth + 4, lm.baseline - lm.ascent * 0.45),
              )
              .offset;
        }
        cursor = _snapGrapheme(text, cursor, next);
        if (cursor >= text.length) return text.length;
      }
      return cursor > 0 ? cursor : _firstClusterLength(text);
    } finally {
      painter.dispose();
    }
  }

  /// Lays out [text] within [maxWidth], paints it over opaque [background],
  /// disposes [TextPainter], [ui.Picture] and [ui.Image] immediately, and
  /// compresses the RGB pixels with zlib so raw pixels never accumulate.
  Future<PdfRasterTextStrip> rasterizeBlock(
    String text, {
    required TextStyle style,
    required double maxWidth,
    required Color background,
  }) async {
    checkActive();
    final safeText = text.isEmpty ? ' ' : text;
    final painter = TextPainter(
      text: TextSpan(text: safeText, style: style),
      textDirection: TextDirection.ltr,
    );
    try {
      painter.layout(maxWidth: maxWidth);
      final metrics = painter.computeLineMetrics();
      final visualLines = _sliceVisualLines(safeText, painter, metrics);
      final rawW = math.min(maxWidth + 2, painter.width.ceilToDouble() + 1);
      final boxWPt = math.max(4.0, rawW + stripPad * 2);
      final boxHPt = math.max(
        4.0,
        painter.height.ceilToDouble() + stripPad * 2,
      );
      final pxW = math.max(1, (boxWPt * rasterScale).ceil());
      final pxH = math.max(1, (boxHPt * rasterScale).ceil());

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(
        recorder,
        Rect.fromLTWH(0, 0, pxW.toDouble(), pxH.toDouble()),
      );
      canvas.drawRect(
        Rect.fromLTWH(0, 0, pxW.toDouble(), pxH.toDouble()),
        Paint()..color = background,
      );
      canvas.scale(rasterScale, rasterScale);
      painter.paint(canvas, const Offset(stripPad, stripPad));
      final picture = recorder.endRecording();
      ui.Image? image;
      ByteData? rgbaData;
      try {
        image = await picture.toImage(pxW, pxH);
        rgbaData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      } finally {
        image?.dispose();
        picture.dispose();
      }
      if (rgbaData == null) {
        throw PlatformException(code: 'pdf_encode_failed');
      }
      return PdfRasterTextStrip(
        text: text,
        widthPt: pxW / rasterScale,
        heightPt: pxH / rasterScale,
        padPt: stripPad,
        fontSizePt: style.fontSize ?? 11,
        pixelWidth: pxW,
        pixelHeight: pxH,
        flateRgbBytes: _compressRgbaToRgbFlate(rgbaData, pxW * pxH),
        lines: visualLines,
      );
    } finally {
      painter.dispose();
    }
  }
}

List<PdfVisualLine> _sliceVisualLines(
  String text,
  TextPainter painter,
  List<ui.LineMetrics> metrics,
) {
  if (metrics.isEmpty) {
    return <PdfVisualLine>[
      PdfVisualLine(text: text, baselineOffsetPt: 11, widthPt: painter.width),
    ];
  }
  if (metrics.length == 1) {
    return <PdfVisualLine>[
      PdfVisualLine(
        text: text,
        baselineOffsetPt: metrics.first.baseline,
        widthPt: metrics.first.width,
      ),
    ];
  }
  final result = <PdfVisualLine>[];
  var start = 0;
  for (var i = 0; i < metrics.length; i++) {
    if (start >= text.length) break;
    final lm = metrics[i];
    if (i == metrics.length - 1) {
      result.add(
        PdfVisualLine(
          text: text.substring(start),
          baselineOffsetPt: lm.baseline,
          widthPt: lm.width,
        ),
      );
      break;
    }
    final range = painter.getLineBoundary(
      TextPosition(offset: start, affinity: TextAffinity.downstream),
    );
    var end = range.end;
    if (end <= start || end > text.length) {
      end = painter
          .getPositionForOffset(
            Offset(painter.width + 4, lm.baseline - lm.ascent * 0.45),
          )
          .offset;
    }
    end = _snapGrapheme(text, start, end);
    result.add(
      PdfVisualLine(
        text: text.substring(start, end),
        baselineOffsetPt: lm.baseline,
        widthPt: lm.width,
      ),
    );
    start = end;
  }
  return result;
}

int _firstClusterLength(String text) =>
    text.isEmpty ? 0 : text.characters.first.length;

int _snapGrapheme(String text, int minExclusive, int target) {
  if (minExclusive >= text.length) return text.length;
  var index = 0;
  var bestAfterMin = text.length;
  for (final cluster in text.characters) {
    final next = index + cluster.length;
    if (next > minExclusive) {
      bestAfterMin = next;
      if (next >= target) return next;
    }
    index = next;
  }
  return bestAfterMin;
}

Uint8List _compressRgbaToRgbFlate(ByteData rgba, int pixelCount) {
  final src = Uint8List.sublistView(rgba);
  final rgb = Uint8List(pixelCount * 3);
  for (var p = 0, s = 0, d = 0; p < pixelCount; p++, s += 4, d += 3) {
    rgb[d] = src[s];
    rgb[d + 1] = src[s + 1];
    rgb[d + 2] = src[s + 2];
  }
  return Uint8List.fromList(zlib.encode(rgb));
}
