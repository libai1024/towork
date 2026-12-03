part of 'plush_edge.dart';

typedef _Fiber = ({
  Offset rim,
  Offset tangent,
  double depth,
  double extent,
  double drift,
  double curl,
  double width,
  double strength,
  bool pale,
});

class _PileGeometry {
  Size? _size;
  ShapeBorder? _outline;
  bool? _outside, _textured;
  double? _bleed, _loft;
  late Path band;
  late Path feltRim;
  late Path halo;
  final fibers = <_Fiber>[];

  void update(
    Size size,
    ShapeBorder outline,
    bool outside,
    double bleed,
    double loft,
    bool textured,
  ) {
    if (size == _size &&
        outline == _outline &&
        outside == _outside &&
        bleed == _bleed &&
        loft == _loft &&
        textured == _textured) {
      return;
    }
    _size = size;
    _outline = outline;
    _outside = outside;
    _bleed = bleed;
    _loft = loft;
    _textured = textured;
    final canvas = Offset.zero & size;
    final box = canvas.deflate(bleed);
    final rim = outline.getOuterPath(box);
    feltRim = rim;
    band = Path.combine(
      PathOperation.difference,
      outside ? (Path()..addRect(canvas)) : rim,
      outside
          // Keep the original antialiased fringe byte-identical. Roots still
          // use the exact rim below; this half pixel only guards compositing.
          ? outline.getOuterPath(box.inflate(loft > 0 ? 0 : .46))
          : outline.getOuterPath(box.deflate(4.2)),
    );
    halo = outline.getOuterPath(box.inflate(outside ? 1.05 : -1.05));
    fibers.clear();
    if (textured) return;
    final legacyFelt = loft > 0;
    final random = math.Random(562109);
    for (final contour in rim.computeMetrics()) {
      final count = math.min(
        (legacyFelt ? 1100 : 384) - fibers.length,
        (contour.length / (legacyFelt ? 1.05 : 1.40)).ceil(),
      );
      for (var i = 0; i < count; i++) {
        final at = (i + random.nextDouble()) * contour.length / count;
        final tangent = contour.getTangentForOffset(at);
        if (tangent == null) continue;
        final longer = random.nextDouble();
        final depth = 1.18 + 2.50 * longer;
        final spread = random.nextDouble();
        final length = legacyFelt
            ? loft * (.16 + .84 * math.pow(longer, 4)) * (.72 + .27 * spread)
            : depth * (.56 + .53 * spread) + (outside ? .41 : 0);
        fibers.add((
          rim: tangent.position,
          tangent: tangent.vector,
          depth: depth,
          extent: length,
          drift: (random.nextDouble() - .5) * 2.6,
          curl: (random.nextDouble() - .5) * 2.9,
          width: .30 + random.nextDouble() * .46,
          strength: .28 + random.nextDouble() * .86,
          pale: random.nextDouble() < .61,
        ));
      }
    }
  }
}
