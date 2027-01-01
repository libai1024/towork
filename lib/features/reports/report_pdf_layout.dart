import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';

import '../../theme/app_colors.dart';
import 'report_pdf_text.dart';
import 'report_pdf_writer.dart';

class PdfMetricCardSpec {
  const PdfMetricCardSpec({
    required this.label,
    required this.value,
    required this.sub,
    this.emphasized = false,
  });

  final String label, value, sub;
  final bool emphasized;
}

/// Manages A4 page pagination, section spacing, table rows, metric cards and
/// running page footers over [PdfTextLayouter] and [PdfPageCanvas].
class ReportPdfFlowCanvas {
  ReportPdfFlowCanvas({bool Function()? active})
    : _text = PdfTextLayouter(active: active) {
    newPage();
  }

  static const double pageWidth = 595.0;
  static const double pageHeight = 842.0;
  static const double marginX = 44.0;
  static const double contentWidth = pageWidth - marginX * 2;
  static const double topMargin = 44.0;
  static const double maxContentBottom = 786.0;
  static const double _footerRuleY = 800.0;
  static const double _footerTextY = 808.0;

  final PdfTextLayouter _text;
  final AppColors palette = AppColors.light;
  final PdfUnicodeFont _font = PdfUnicodeFont();
  final List<PdfPageCanvas> _pages = <PdfPageCanvas>[];

  late PdfPageCanvas _page;
  double _y = topMargin;

  double get _fullHeight => maxContentBottom - topMargin;
  double get _remainingHeight => maxContentBottom - _y;
  bool get _atPageTop => (_y - topMargin).abs() < 0.5;

  void addGap(double points) => _y += points;

  void newPage() {
    _text.checkActive();
    _page = PdfPageCanvas(widthPt: pageWidth, heightPt: pageHeight);
    _pages.add(_page);
    _y = topMargin;
  }

  void ensureSpace(double neededPt) {
    if (!_atPageTop && _y + neededPt > maxContentBottom) newPage();
  }

  TextStyle style(double size, double lineHeight, FontWeight weight, Color c) =>
      TextStyle(
        fontFamily: 'Inter',
        fontSize: size,
        height: lineHeight / size,
        fontWeight: weight,
        color: c,
      );

  void drawDivider() => _page.drawHLine(
    left: marginX,
    top: _y,
    width: contentWidth,
    color: PdfRgb.fromColor(palette.separator),
  );

  Future<void> drawSectionHeading(String title) async {
    // Keep each heading with at least one row or the first paragraph.
    ensureSpace(86);
    await drawFlowingText(
      title,
      textStyle: style(12.5, 18, FontWeight.w600, palette.labelPrimary),
      background: palette.bgPrimary,
    );
    _y += 6;
  }

  Future<void> drawMetricCardsGrid(List<PdfMetricCardSpec> specs) async {
    const gap = 10.0;
    final cardW = (contentWidth - gap) / 2;
    for (var row = 0; row < specs.length; row += 2) {
      final left = await _prepareMetricCard(specs[row], cardW);
      final right = await _prepareMetricCard(specs[row + 1], cardW);
      final rowH = math.max(left.height, right.height);
      ensureSpace(rowH);
      _paintMetricCard(left, marginX, _y, cardW, rowH);
      _paintMetricCard(right, marginX + cardW + gap, _y, cardW, rowH);
      _y += rowH + gap;
    }
  }

  Future<_PreparedCard> _prepareMetricCard(
    PdfMetricCardSpec spec,
    double width,
  ) async {
    final bg = spec.emphasized ? palette.overdueSurface : palette.bgGround;
    final border = spec.emphasized
        ? palette.overdueForeground
        : palette.separator;
    final innerW = width - 24;
    final val = await _text.rasterizeBlock(
      spec.value,
      style: style(
        18,
        23,
        FontWeight.w600,
        spec.emphasized ? palette.overdueForeground : palette.labelPrimary,
      ),
      maxWidth: innerW,
      background: bg,
    );
    final lbl = await _text.rasterizeBlock(
      spec.label,
      style: style(10.5, 15, FontWeight.w500, palette.labelSecondary),
      maxWidth: innerW,
      background: bg,
    );
    final sub = spec.sub.isEmpty
        ? null
        : await _text.rasterizeBlock(
            spec.sub,
            style: style(9.5, 13.5, FontWeight.w400, palette.labelTertiary),
            maxWidth: innerW,
            background: bg,
          );
    return _PreparedCard(
      fill: PdfRgb.fromColor(bg),
      stroke: PdfRgb.fromColor(border),
      valueStrip: val,
      labelStrip: lbl,
      subStrip: sub,
      height:
          18 +
          val.heightPt +
          2 +
          lbl.heightPt +
          (sub == null ? 0 : 2 + sub.heightPt),
    );
  }

  void _paintMetricCard(
    _PreparedCard card,
    double left,
    double top,
    double width,
    double height,
  ) {
    _page.drawRect(
      left: left,
      top: top,
      width: width,
      height: height,
      fill: card.fill,
      stroke: card.stroke,
    );
    var cy = top + 8;
    for (final strip in <PdfRasterTextStrip>[
      card.valueStrip,
      card.labelStrip,
      if (card.subStrip != null) card.subStrip!,
    ]) {
      _page.drawTextStrip(left: left + 10, top: cy, strip: strip, font: _font);
      cy += strip.heightPt + 2;
    }
  }

  Future<void> drawAccentCallout(String text) async {
    final bg = palette.accentSoft;
    final strip = await _text.rasterizeBlock(
      text,
      style: style(10, 15, FontWeight.w500, palette.accentText),
      maxWidth: contentWidth - 24,
      background: bg,
    );
    final boxH = strip.heightPt + 12;
    ensureSpace(boxH);
    final accent = PdfRgb.fromColor(palette.accent);
    _page
      ..drawRect(
        left: marginX,
        top: _y,
        width: contentWidth,
        height: boxH,
        fill: PdfRgb.fromColor(bg),
        stroke: accent,
      )
      ..drawRect(left: marginX, top: _y, width: 3, height: boxH, fill: accent)
      ..drawTextStrip(
        left: marginX + 12,
        top: _y + 6,
        strip: strip,
        font: _font,
      );
    _y += boxH;
  }

  Future<void> drawTwoColumnRow({
    required String leftText,
    required String rightText,
    bool header = false,
  }) => _drawTableRow(
    primary: leftText,
    trailing: <String>[rightText],
    header: header,
  );

  Future<void> drawThreeColumnRow({
    required String name,
    required String col2,
    required String col3,
    Color? dotColor,
    bool header = false,
  }) => _drawTableRow(
    primary: name,
    trailing: <String>[col2, col3],
    dotColor: dotColor,
    header: header,
  );

  Future<void> _drawTableRow({
    required String primary,
    required List<String> trailing,
    Color? dotColor,
    bool header = false,
  }) async {
    final bg = header ? palette.bgTertiary : palette.bgPrimary;
    final rowStyle = style(
      10,
      14.5,
      header ? FontWeight.w600 : FontWeight.w400,
      header ? palette.labelSecondary : palette.labelPrimary,
    );
    if (primary.length > 400) {
      return drawBoxedParagraph(
        '$primary  ${trailing.join(' / ')}',
        textStyle: rowStyle,
        fill: bg,
        border: palette.separator,
      );
    }
    final twoCols = trailing.length == 1;
    final col1W = twoCols ? 340.0 : 310.0;
    final trailW = twoCols ? (contentWidth - col1W - 28) : 80.0;
    final nameOffset = dotColor == null ? 8.0 : 20.0;
    final nStrip = await _text.rasterizeBlock(
      primary,
      style: rowStyle,
      maxWidth: col1W - nameOffset,
      background: bg,
    );
    final tStrips = <PdfRasterTextStrip>[
      for (final cell in trailing)
        await _text.rasterizeBlock(
          cell,
          style: rowStyle,
          maxWidth: trailW,
          background: bg,
        ),
    ];
    var maxH = nStrip.heightPt;
    for (final s in tStrips) {
      maxH = math.max(maxH, s.heightPt);
    }
    final rowH = maxH + 10;
    ensureSpace(rowH);
    _page.drawRect(
      left: marginX,
      top: _y,
      width: contentWidth,
      height: rowH,
      fill: PdfRgb.fromColor(bg),
      stroke: PdfRgb.fromColor(palette.separator),
    );
    if (dotColor != null) {
      _page.drawCircle(
        centerX: marginX + 12,
        centerY: _y + 5 + math.min(9.0, nStrip.heightPt / 2),
        radius: 3.2,
        fill: PdfRgb.fromColor(dotColor),
      );
    }
    _page.drawTextStrip(
      left: marginX + nameOffset,
      top: _y + 5,
      strip: nStrip,
      font: _font,
    );
    if (twoCols) {
      _page.drawTextStrip(
        left: marginX + contentWidth - 8 - tStrips.single.widthPt,
        top: _y + 5,
        strip: tStrips.single,
        font: _font,
      );
    } else {
      _page
        ..drawTextStrip(
          left: marginX + col1W + 12,
          top: _y + 5,
          strip: tStrips[0],
          font: _font,
        )
        ..drawTextStrip(
          left: marginX + contentWidth - 8 - tStrips[1].widthPt,
          top: _y + 5,
          strip: tStrips[1],
          font: _font,
        );
    }
    _y += rowH;
  }

  Future<void> drawBoxedParagraph(
    String text, {
    required TextStyle textStyle,
    required Color fill,
    required Color border,
    double padX = 10,
    double padY = 6,
  }) => _drawFlowingChunks(
    text,
    textStyle: textStyle,
    maxWidth: contentWidth - padX * 2,
    background: fill,
    boxPadX: padX,
    boxPadY: padY,
    border: border,
  );

  Future<void> drawFlowingText(
    String text, {
    required TextStyle textStyle,
    required Color background,
  }) => _drawFlowingChunks(
    text,
    textStyle: textStyle,
    maxWidth: contentWidth,
    background: background,
  );

  Future<void> _drawFlowingChunks(
    String text, {
    required TextStyle textStyle,
    required double maxWidth,
    required Color background,
    double boxPadX = 0,
    double boxPadY = 0,
    Color? border,
  }) async {
    for (final raw in text.split('\n')) {
      var remaining = raw.endsWith('\r')
          ? raw.substring(0, raw.length - 1)
          : raw;
      if (remaining.isEmpty) {
        if (_y + 8 > maxContentBottom) {
          newPage();
        } else {
          _y += 6;
        }
        continue;
      }
      while (remaining.isNotEmpty) {
        _text.checkActive();
        final overhead = boxPadY * 2 + PdfTextLayouter.stripPad * 2;
        if (_remainingHeight - overhead < (textStyle.fontSize ?? 11) * 1.4 &&
            !_atPageTop) {
          newPage();
          continue;
        }
        final maxChunkH = math.max(
          (textStyle.fontSize ?? 11) * 1.6,
          (_atPageTop ? _fullHeight : _remainingHeight) - overhead,
        );
        final splitEnd = _text.measureFittingPrefix(
          remaining,
          style: textStyle,
          maxWidth: maxWidth,
          availableHeight: maxChunkH,
          allowZero: !_atPageTop,
        );
        if (splitEnd == 0) {
          newPage();
          continue;
        }
        final head = remaining.substring(0, splitEnd);
        remaining = remaining.substring(splitEnd);
        final strip = await _text.rasterizeBlock(
          head,
          style: textStyle,
          maxWidth: maxWidth,
          background: background,
        );
        final totalH = strip.heightPt + boxPadY * 2;
        if (!_atPageTop && _y + totalH > maxContentBottom + 0.5) newPage();
        if (border != null) {
          _page.drawRect(
            left: marginX,
            top: _y,
            width: contentWidth,
            height: totalH,
            fill: PdfRgb.fromColor(background),
            stroke: PdfRgb.fromColor(border),
          );
        }
        _page.drawTextStrip(
          left: marginX + boxPadX,
          top: _y + boxPadY,
          strip: strip,
          font: _font,
        );
        _y += totalH + (remaining.isNotEmpty ? 0 : 2);
        if (remaining.isNotEmpty) newPage();
      }
    }
  }

  Future<Uint8List> finalize({required String footerLeftLabel}) async {
    final total = _pages.length;
    final footerStyle = style(8.5, 12, FontWeight.w400, palette.labelTertiary);
    final leftStrip = await _text.rasterizeBlock(
      footerLeftLabel,
      style: footerStyle,
      maxWidth: contentWidth - 80,
      background: palette.bgPrimary,
    );
    final lineRgb = PdfRgb.fromColor(palette.separator);
    for (var i = 0; i < total; i++) {
      final pageStrip = await _text.rasterizeBlock(
        '${i + 1} / $total',
        style: footerStyle,
        maxWidth: 72,
        background: palette.bgPrimary,
      );
      _pages[i]
        ..drawHLine(
          left: marginX,
          top: _footerRuleY,
          width: contentWidth,
          color: lineRgb,
        )
        ..drawTextStrip(
          left: marginX,
          top: _footerTextY,
          strip: leftStrip,
          font: _font,
        )
        ..drawTextStrip(
          left: marginX + contentWidth - pageStrip.widthPt,
          top: _footerTextY,
          strip: pageStrip,
          font: _font,
        );
    }
    _text.checkActive();
    return writePdfDocument(pages: _pages, font: _font);
  }
}

class _PreparedCard {
  const _PreparedCard({
    required this.fill,
    required this.stroke,
    required this.valueStrip,
    required this.labelStrip,
    required this.subStrip,
    required this.height,
  });

  final PdfRgb fill, stroke;
  final PdfRasterTextStrip valueStrip, labelStrip;
  final PdfRasterTextStrip? subStrip;
  final double height;
}
