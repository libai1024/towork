part of 'plush_edge.dart';

/// Wrap one glyph-free alpha strip around the real control's outline. The
/// original path, layout, and hit testing are untouched. Motion deforms only
/// the outer mesh, not the control content or its label.
void _paintFeltExterior(
  Canvas canvas,
  _PileGeometry geometry,
  ui.Image texture,
  double loft,
  Offset? contact,
  double pressure,
) {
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
      // A single softly lit shoulder, not a ring: the sides and underside
      // keep much shorter, darker nap than the upper edge.
      final upper = math.max(0.0, -n.dy);
      final brushedLoft = loft * (.62 + .38 * upper);
      final light = Colors.white.withValues(alpha: .28 + .72 * upper);
      shading
        ..add(light)
        ..add(light);
      positions
        ..add(at.position - n * .70)
        ..add(
          at.position +
              n * (brushedLoft * (1 - flatten * .70)) +
              direction * (lean * flatten * .11),
        );
      uv
        ..add(Offset(d * .92, 0))
        ..add(Offset(d * .92, (texture.height - 1).toDouble()));
      if (i > 0) {
        final j = first + 2 * i;
        indices.addAll([j - 2, j - 1, j, j, j - 1, j + 1]);
      }
    }
  }
  if (positions.isEmpty) return;
  final paint = Paint()
    ..filterQuality = FilterQuality.low
    ..shader = ui.ImageShader(
      texture,
      TileMode.repeated,
      TileMode.clamp,
      Matrix4.identity().storage,
    );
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
    paint,
  );
  canvas.restore();
}
