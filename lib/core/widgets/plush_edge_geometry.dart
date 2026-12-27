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
    final legacyFelt = !textured && loft > 0;
    final random = math.Random(562109);
    for (final contour in rim.computeMetrics()) {
      final cap = textured
          ? 1750
          : legacyFelt
          ? 1100
          : 384;
      final spacing = textured
          ? .92
          : legacyFelt
          ? 1.05
          : 1.40;
      final count = math.min(
        cap - fibers.length,
        (contour.length / spacing).ceil(),
      );
      if (count <= 0) continue;
      for (var i = 0; i < count; i++) {
        final at = (i + random.nextDouble()) * contour.length / count;
        final tangent = contour.getTangentForOffset(at);
        if (tangent == null) continue;
        final longer = random.nextDouble();
        final spread = random.nextDouble();
        if (textured) {
          // Natural tuft grouping via smooth harmonic wave along perimeter so
          // fibers form organic cashmere clusters rather than uniform noise.
          final phase = at * .085;
          final tuft =
              math.sin(phase) * .55 + math.sin(phase * 2.3 + 1.1) * .45;
          final tier = random.nextDouble();
          final double extent;
          final double width;
          if (tier < .58) {
            // Dense soft undercoat tufts
            extent = loft * (.28 + .32 * spread) * (.86 + .20 * tuft);
            width = .56 + random.nextDouble() * .38;
          } else if (tier < .90) {
            // Mid-length gently swept interlacing guard hairs
            extent = loft * (.50 + .32 * spread) * (.90 + .16 * tuft);
            width = .36 + random.nextDouble() * .26;
          } else {
            // Sparse delicate silky stray mohair fibers
            extent = loft * (.73 + .21 * math.pow(spread, 1.35));
            width = .22 + random.nextDouble() * .18;
          }
          final drift =
              (random.nextDouble() - .5) * (extent * 1.1) +
              tuft * 2.3 +
              extent * .2;
          final curl = (random.nextDouble() - .5) * (extent * .70);
          fibers.add((
            rim: tangent.position,
            tangent: tangent.vector,
            depth: tier,
            extent: extent,
            drift: drift,
            curl: curl,
            width: width,
            strength: .30 + random.nextDouble() * .70,
            pale: tier >= .72 || random.nextDouble() < .42,
          ));
          continue;
        }
        final depth = 1.18 + 2.50 * longer;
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
