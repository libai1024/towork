import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Color;

/// RGB triple for PDF vector operators and opaque raster strip backgrounds.
class PdfRgb {
  const PdfRgb(this.r, this.g, this.b);

  factory PdfRgb.fromColor(Color color) => PdfRgb(
    (color.r * 255).round().clamp(0, 255),
    (color.g * 255).round().clamp(0, 255),
    (color.b * 255).round().clamp(0, 255),
  );

  final int r;
  final int g;
  final int b;

  String get floats => '${_num(r / 255)} ${_num(g / 255)} ${_num(b / 255)}';
}

/// Visual line slice within a laid-out paragraph strip for invisible PDF text.
class PdfVisualLine {
  const PdfVisualLine({
    required this.text,
    required this.baselineOffsetPt,
    required this.widthPt,
  });

  final String text;
  final double baselineOffsetPt;
  final double widthPt;
}

/// Flate-compressed RGB strip of a single laid-out text chunk plus line slices.
class PdfRasterTextStrip {
  const PdfRasterTextStrip({
    required this.text,
    required this.widthPt,
    required this.heightPt,
    required this.padPt,
    required this.fontSizePt,
    required this.pixelWidth,
    required this.pixelHeight,
    required this.flateRgbBytes,
    required this.lines,
  });

  final String text;
  final double widthPt;
  final double heightPt;
  final double padPt;
  final double fontSizePt;
  final int pixelWidth;
  final int pixelHeight;
  final Uint8List flateRgbBytes;
  final List<PdfVisualLine> lines;
}

/// Assigns 16-bit Identity-H CIDs to Unicode scalar values and builds a
/// standard ToUnicode CMap so CJK, Japanese kana, Latin and emoji text remain
/// selectable and extractable offline without bundling a multi-MB CJK font.
class PdfUnicodeFont {
  PdfUnicodeFont() {
    cidForRune(0x20);
  }

  final Map<int, int> _runeToCid = <int, int>{};
  final List<int> _cidToRune = <int>[0];

  int cidForRune(int rune) {
    final existing = _runeToCid[rune];
    if (existing != null) return existing;
    if (_cidToRune.length >= 0xFFFF) return 1;
    final next = _cidToRune.length;
    _runeToCid[rune] = next;
    _cidToRune.add(rune);
    return next;
  }

  static bool _isHalfWidth(int rune) => rune >= 0x20 && rune <= 0x7E;

  ({String hex, double unscaledEm}) encodeLine(String text) {
    final hex = StringBuffer();
    var em = 0.0;
    for (final rune in text.runes) {
      if (rune == 0x0A || rune == 0x0D) continue;
      final cid = cidForRune(rune);
      hex.write(_hex4(cid));
      em += _isHalfWidth(rune) ? 0.5 : 1.0;
    }
    return (hex: hex.toString(), unscaledEm: em);
  }

  String buildWidthsArray() {
    final halfWidthCids = <int>[];
    for (var cid = 1; cid < _cidToRune.length; cid++) {
      if (_isHalfWidth(_cidToRune[cid])) halfWidthCids.add(cid);
    }
    if (halfWidthCids.isEmpty) return '[]';
    final out = StringBuffer('[');
    for (final cid in halfWidthCids) {
      out.write(' $cid [500]');
    }
    out.write(' ]');
    return out.toString();
  }

  Uint8List buildToUnicodeFlate() {
    final total = _cidToRune.length - 1;
    final out = StringBuffer()
      ..writeln('/CIDInit /ProcSet findresource begin')
      ..writeln('12 dict begin')
      ..writeln('begincmap')
      ..writeln(
        '/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def',
      )
      ..writeln('/CMapName /Adobe-Identity-UCS def')
      ..writeln('/CMapType 2 def')
      ..writeln('1 begincodespacerange')
      ..writeln('<0001> <FFFF>')
      ..writeln('endcodespacerange');
    for (var start = 1; start <= total; start += 100) {
      final end = start + 99 <= total ? start + 99 : total;
      out.writeln('${end - start + 1} beginbfchar');
      for (var cid = start; cid <= end; cid++) {
        out.writeln('<${_hex4(cid)}> <${_utf16BeHexForRune(_cidToRune[cid])}>');
      }
      out.writeln('endbfchar');
    }
    out
      ..writeln('endcmap')
      ..writeln('CMapName currentdict /CMap defineresource pop')
      ..writeln('end')
      ..writeln('end');
    return Uint8List.fromList(zlib.encode(ascii.encode(out.toString())));
  }
}

/// Top-down A4 page builder (`(0, 0)` at top-left, converted to PDF bottom-up).
class PdfPageCanvas {
  PdfPageCanvas({this.widthPt = 595.0, this.heightPt = 842.0});

  final double widthPt;
  final double heightPt;
  final StringBuffer _commands = StringBuffer();
  final List<PdfRasterTextStrip> images = <PdfRasterTextStrip>[];

  void drawRect({
    required double left,
    required double top,
    required double width,
    required double height,
    PdfRgb? fill,
    PdfRgb? stroke,
    double strokeWidth = 0.6,
  }) {
    if (fill == null && stroke == null) return;
    final pdfY = heightPt - top - height;
    _commands.writeln('q');
    if (fill != null) _commands.writeln('${fill.floats} rg');
    if (stroke != null) {
      _commands
        ..writeln('${stroke.floats} RG')
        ..writeln('${_num(strokeWidth)} w');
    }
    final op = switch ((fill != null, stroke != null)) {
      (true, true) => 'B',
      (true, false) => 'f',
      _ => 'S',
    };
    _commands
      ..writeln(
        '${_num(left)} ${_num(pdfY)} ${_num(width)} ${_num(height)} re $op',
      )
      ..writeln('Q');
  }

  void drawHLine({
    required double left,
    required double top,
    required double width,
    required PdfRgb color,
    double strokeWidth = 0.6,
  }) {
    final pdfY = heightPt - top;
    _commands
      ..writeln('q')
      ..writeln('${color.floats} RG')
      ..writeln('${_num(strokeWidth)} w')
      ..writeln(
        '${_num(left)} ${_num(pdfY)} m ${_num(left + width)} ${_num(pdfY)} l S',
      )
      ..writeln('Q');
  }

  void drawCircle({
    required double centerX,
    required double centerY,
    required double radius,
    required PdfRgb fill,
  }) {
    const kappa = 0.55228475;
    final cx = centerX;
    final cy = heightPt - centerY;
    final r = radius;
    final k = r * kappa;
    _commands
      ..writeln('q')
      ..writeln('${fill.floats} rg')
      ..writeln('${_num(cx + r)} ${_num(cy)} m')
      ..writeln(
        '${_num(cx + r)} ${_num(cy + k)} ${_num(cx + k)} ${_num(cy + r)} ${_num(cx)} ${_num(cy + r)} c',
      )
      ..writeln(
        '${_num(cx - k)} ${_num(cy + r)} ${_num(cx - r)} ${_num(cy + k)} ${_num(cx - r)} ${_num(cy)} c',
      )
      ..writeln(
        '${_num(cx - r)} ${_num(cy - k)} ${_num(cx - k)} ${_num(cy - r)} ${_num(cx)} ${_num(cy - r)} c',
      )
      ..writeln(
        '${_num(cx + k)} ${_num(cy - r)} ${_num(cx + r)} ${_num(cy - k)} ${_num(cx + r)} ${_num(cy)} c',
      )
      ..writeln('f')
      ..writeln('Q');
  }

  void drawTextStrip({
    required double left,
    required double top,
    required PdfRasterTextStrip strip,
    required PdfUnicodeFont font,
  }) {
    final index = images.length;
    images.add(strip);
    final pdfY = heightPt - top - strip.heightPt;
    final actualHex = _utf16BeWithBomHex(strip.text);
    _commands
      ..writeln('/Span << /ActualText <$actualHex> >> BDC')
      ..writeln(
        'q ${_num(strip.widthPt)} 0 0 ${_num(strip.heightPt)} '
        '${_num(left)} ${_num(pdfY)} cm /Im$index Do Q',
      )
      ..writeln('BT 3 Tr /F0 ${_num(strip.fontSizePt)} Tf');
    var emitted = false;
    final lineX = left + strip.padPt;
    for (final line in strip.lines) {
      final encoded = font.encodeLine(line.text);
      if (encoded.hex.isEmpty) continue;
      final unscaledPt = encoded.unscaledEm * strip.fontSizePt;
      final tz = unscaledPt > 0.1 && line.widthPt > 0.1
          ? ((line.widthPt / unscaledPt) * 100.0).clamp(25.0, 400.0)
          : 100.0;
      final baselineY = heightPt - (top + strip.padPt + line.baselineOffsetPt);
      _commands.writeln(
        '1 0 0 1 ${_num(lineX)} ${_num(baselineY)} Tm '
        '${_num(tz)} Tz <${encoded.hex}> Tj',
      );
      emitted = true;
    }
    if (!emitted) {
      _commands.writeln('1 0 0 1 ${_num(lineX)} ${_num(pdfY)} Tm <0001> Tj');
    }
    _commands
      ..writeln('ET')
      ..writeln('EMC');
  }

  Uint8List buildContentFlate() =>
      Uint8List.fromList(zlib.encode(ascii.encode(_commands.toString())));
}

/// Serializes pages, shared Type0/ToUnicode font and Flate streams into PDF 1.5.
Uint8List writePdfDocument({
  required List<PdfPageCanvas> pages,
  required PdfUnicodeFont font,
}) {
  final out = BytesBuilder(copy: false);
  final offsets = <int>[0];
  void writeAscii(String text) => out.add(ascii.encode(text));

  int beginObject() {
    final id = offsets.length;
    offsets.add(out.length);
    writeAscii('$id 0 obj\n');
    return id;
  }

  void endObject() => writeAscii('endobj\n');

  void writeStreamObject(String dictEntries, Uint8List flateBytes) {
    beginObject();
    writeAscii(
      '<< $dictEntries /Filter /FlateDecode /Length ${flateBytes.length} >>\n'
      'stream\n',
    );
    out.add(flateBytes);
    writeAscii('\nendstream\n');
    endObject();
  }

  out.add(const <int>[
    0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x35, 0x0A, // %PDF-1.5\n
    0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A, // binary marker
  ]);

  // Pre-allocate fixed IDs 1..6 for Catalog, Pages, and Type0 font graph.
  final pageStartId = 7;
  final pageObjectIds = <int>[];
  var nextId = pageStartId;
  for (final page in pages) {
    nextId += page.images.length + 1; // image XObjects + content stream
    pageObjectIds.add(nextId);
    nextId++;
  }

  // 1: Catalog
  beginObject();
  writeAscii(
    '<< /Type /Catalog /Pages 2 0 R /MarkInfo << /Marked true >> >>\n',
  );
  endObject();

  // 2: Pages
  beginObject();
  final kids = [for (final id in pageObjectIds) '$id 0 R'].join(' ');
  writeAscii('<< /Type /Pages /Kids [ $kids ] /Count ${pages.length} >>\n');
  endObject();

  // 3: Type0 font
  beginObject();
  writeAscii(
    '<< /Type /Font /Subtype /Type0 /BaseFont /ToWorkSans-Identity-H '
    '/Encoding /Identity-H /DescendantFonts [ 4 0 R ] /ToUnicode 6 0 R >>\n',
  );
  endObject();

  // 4: CIDFontType2
  beginObject();
  writeAscii(
    '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /ToWorkSans '
    '/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> '
    '/FontDescriptor 5 0 R /DW 1000 /W ${font.buildWidthsArray()} >>\n',
  );
  endObject();

  // 5: FontDescriptor
  beginObject();
  writeAscii(
    '<< /Type /FontDescriptor /FontName /ToWorkSans /Flags 4 '
    '/FontBBox [ 0 -250 1000 850 ] /ItalicAngle 0 /Ascent 850 '
    '/Descent -250 /CapHeight 720 /StemV 80 >>\n',
  );
  endObject();

  // 6: ToUnicode CMap stream
  writeStreamObject('', font.buildToUnicodeFlate());

  // Pages and their XObjects + Content streams
  for (var p = 0; p < pages.length; p++) {
    final page = pages[p];
    final xObjects = StringBuffer();
    for (var i = 0; i < page.images.length; i++) {
      final strip = page.images[i];
      final imgId = offsets.length;
      writeStreamObject(
        '/Type /XObject /Subtype /Image '
        '/Width ${strip.pixelWidth} /Height ${strip.pixelHeight} '
        '/ColorSpace /DeviceRGB /BitsPerComponent 8',
        strip.flateRgbBytes,
      );
      xObjects.write('/Im$i $imgId 0 R ');
    }
    final contentId = offsets.length;
    writeStreamObject('', page.buildContentFlate());

    final pageId = beginObject();
    assert(pageId == pageObjectIds[p]);
    writeAscii(
      '<< /Type /Page /Parent 2 0 R '
      '/MediaBox [ 0 0 ${_num(page.widthPt)} ${_num(page.heightPt)} ] '
      '/Resources << /Font << /F0 3 0 R >> '
      '/XObject << $xObjects>> >> '
      '/Contents $contentId 0 R >>\n',
    );
    endObject();
  }

  final xrefOffset = out.length;
  writeAscii('xref\n0 ${offsets.length}\n0000000000 65535 f \n');
  for (var i = 1; i < offsets.length; i++) {
    writeAscii('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
  }
  writeAscii(
    'trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\n'
    'startxref\n$xrefOffset\n%%EOF\n',
  );
  return out.takeBytes();
}

String _num(double value) {
  final fixed = value.toStringAsFixed(2);
  if (!fixed.contains('.')) return fixed;
  return fixed
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

String _hex4(int unit) =>
    unit.clamp(0, 0xFFFF).toRadixString(16).toUpperCase().padLeft(4, '0');

String _utf16BeWithBomHex(String text) {
  final out = StringBuffer('FEFF');
  for (final unit in text.codeUnits) {
    out.write(_hex4(unit));
  }
  return out.toString();
}

String _utf16BeHexForRune(int rune) {
  if (rune <= 0xFFFF) return _hex4(rune);
  final adjusted = rune - 0x10000;
  final high = 0xD800 + (adjusted >> 10);
  final low = 0xDC00 + (adjusted & 0x3FF);
  return '${_hex4(high)}${_hex4(low)}';
}
