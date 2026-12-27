part of 'plush_edge.dart';

/// Wrap a soft textured undercoat strip plus crisp, tapered procedural guard
/// hairs around the real control's outline. Layout and hit testing stay
/// untouched; press interaction deforms both layers together.
void _paintFeltExterior(
  Canvas canvas,
  _PileGeometry geometry,
  ui.Image texture,
  Color tone,
  double loft,
  Offset? contact,
  double pressure,
) {
  final dark = tone.computeLuminance() < .42;
  final isComposer = loft > 13;
  final positions = <Offset>[];
  final uv = <Offset>[];
  final shading = <Color>[];
  final indices = <int>[];
  for (final rim in geometry.feltRim.computeMetrics()) {
    final count = math.min(1150, (rim.length / 1.9).ceil());
    if (count < 2) continue;
    final first = positions.length;
    for (var i = 0; i <= count; i++) {
      final d = rim.length * i / count;
      final at = rim.getTangentForOffset(i == count ? 0 : d);
      if (at == null) return;
      final direction = at.vector;
      final n = Offset(direction.dy, -direction.dx);
      final delta = contact == null ? Offset.zero : at.position - contact;
      final local = contact == null
          ? 1.0
          : 1 / (1 + delta.distanceSquared / 2300);
      final lean = (delta.dx * direction.dx + delta.dy * direction.dy).clamp(
        -25.0,
        25.0,
      );
      final flatten = local * pressure;
      // Full wrap-around plush depth: sunlit upper rim is loftiest while
      // curved sides and underside retain tactile undercoat fluff.
      final topFactor = ((-n.dy).clamp(-1.0, 1.0) + 1.0) * .5;
      final brushedLoft = loft * (.64 + .36 * topFactor);
      final Color rootTint;
      final Color tipTint;
      if (dark) {
        final v = (.44 + .56 * topFactor);
        final a = (.68 + .30 * topFactor);
        rootTint = Color.fromRGBO(
          (255 * v).round(),
          (248 * v).round(),
          (240 * v).round(),
          a,
        );
        tipTint = Color.fromRGBO(
          (236 * v).round(),
          (228 * v).round(),
          (220 * v).round(),
          a * .82,
        );
      } else {
        final railGain = isComposer ? 1.0 : .68;
        final a = (.76 + .20 * topFactor) * railGain;
        rootTint = Colors.white.withValues(alpha: a);
        tipTint = Colors.white.withValues(alpha: a * .85);
      }
      shading
        ..add(rootTint)
        ..add(tipTint);
      positions
        ..add(at.position - n * 1.1)
        ..add(
          at.position +
              n * (brushedLoft * (1 - flatten * .70)) +
              direction * (lean * flatten * .11),
        );
      uv
        ..add(Offset(d * .95, 0))
        ..add(Offset(d * .95, (texture.height - 1).toDouble()));
      if (i > 0) {
        final j = first + 2 * i;
        indices.addAll([j - 2, j - 1, j, j, j - 1, j + 1]);
      }
    }
  }
  if (positions.isEmpty) return;

  final undercoat = Paint()
    ..filterQuality = FilterQuality.medium
    ..shader = ui.ImageShader(
      texture,
      TileMode.repeated,
      TileMode.clamp,
      Matrix4.identity().storage,
    );

  // Batch crisp individual tapered angora/cashmere strands into 3 lighting tiers.
  final roots = List.generate(3, (_) => Path());
  final tips = List.generate(3, (_) => Path());
  for (final fiber in geometry.fibers) {
    final tangent = fiber.tangent;
    final outward = Offset(tangent.dy, -tangent.dx);
    final topFactor = ((-outward.dy).clamp(-1.0, 1.0) + 1.0) * .5;
    final delta = contact == null ? Offset.zero : fiber.rim - contact;
    final local = contact == null
        ? 1.0
        : 1 / (1 + delta.distanceSquared / 2100);
    final flatten = local * pressure;
    final tangentLean = (delta.dx * tangent.dx + delta.dy * tangent.dy).clamp(
      -28.0,
      28.0,
    );
    final dirScale = .68 + .32 * topFactor;
    final length = fiber.extent * dirScale * (1 - .68 * flatten);
    final drift = fiber.drift + flatten * (fiber.curl * .5 + tangentLean * .10);
    final root = fiber.rim - outward * .85;
    final end = fiber.rim + outward * length + tangent * drift;
    final control =
        root +
        outward * (length * .54) +
        tangent * (drift * .46 + fiber.curl * .48);
    final midA = Offset.lerp(root, control, .52)!;
    final midB = Offset.lerp(control, end, .52)!;
    final mid = Offset.lerp(midA, midB, .52)!;

    // Assign bucket by directional lighting + intrinsic hair brightness.
    final litScore = topFactor * .74 + (fiber.pale ? .26 : .0) * fiber.strength;
    final bucket = litScore < .36
        ? 0
        : litScore < .72
        ? 1
        : 2;
    roots[bucket]
      ..moveTo(root.dx, root.dy)
      ..quadraticBezierTo(midA.dx, midA.dy, mid.dx, mid.dy);
    tips[bucket]
      ..moveTo(mid.dx, mid.dy)
      ..quadraticBezierTo(midB.dx, midB.dy, end.dx, end.dy);
  }

  final strandPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  final List<Color> rootColors;
  final List<Color> tipColors;
  final List<double> rootWidths;
  final List<double> tipWidths;
  if (dark) {
    final gain = isComposer ? 1.0 : .90;
    rootColors = [
      const Color(0xFF3C3836).withValues(alpha: .54 * gain),
      const Color(0xFF5A544F).withValues(alpha: .56 * gain),
      const Color(0xFF7A726B).withValues(alpha: .56 * gain),
    ];
    tipColors = [
      const Color(0xFF524D49).withValues(alpha: .22 * gain),
      const Color(0xFF726B64).withValues(alpha: .26 * gain),
      const Color(0xFF91887F).withValues(alpha: .29 * gain),
    ];
    rootWidths = isComposer ? const [1.00, .80, .64] : const [.86, .70, .54];
    tipWidths = isComposer ? const [.33, .27, .21] : const [.29, .24, .18];
  } else {
    final gain = isComposer ? 1.0 : .36;
    rootColors = [
      const Color(0xFFE0D2C2).withValues(alpha: .46 * gain),
      const Color(0xFFEAE0D4).withValues(alpha: .54 * gain),
      const Color(0xFFF3EADF).withValues(alpha: .60 * gain),
    ];
    tipColors = [
      const Color(0xFFE8DDD0).withValues(alpha: .26 * gain),
      const Color(0xFFF0E6DC).withValues(alpha: .30 * gain),
      const Color(0xFFF6EFE6).withValues(alpha: .34 * gain),
    ];
    rootWidths = isComposer ? const [1.30, 1.04, .82] : const [1.05, .86, .68];
    tipWidths = isComposer ? const [.66, .52, .40] : const [.54, .42, .32];
  }

  canvas.save();
  canvas.clipPath(geometry.band);
  canvas.drawVertices(
    ui.Vertices(
      VertexMode.triangles,
      positions,
      textureCoordinates: uv,
      colors: shading,
      indices: indices,
    ),
    BlendMode.modulate,
    undercoat,
  );
  final rootBlur = MaskFilter.blur(BlurStyle.normal, dark ? .55 : 1.15);
  final tipBlur = dark ? null : const MaskFilter.blur(BlurStyle.normal, .65);
  for (var i = 0; i < 3; i++) {
    strandPaint
      ..color = rootColors[i]
      ..strokeWidth = rootWidths[i]
      ..maskFilter = rootBlur;
    canvas.drawPath(roots[i], strandPaint);
    strandPaint
      ..color = tipColors[i]
      ..strokeWidth = tipWidths[i]
      ..maskFilter = tipBlur;
    canvas.drawPath(tips[i], strandPaint);
  }
  canvas.restore();
}
