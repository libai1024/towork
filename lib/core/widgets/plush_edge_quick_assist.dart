part of 'plush_edge.dart';

/// Dense, tapered pile uses six shared draw calls: fuller strands at their
/// roots, lighter tips in distinct lengths/curves. No perimeter stroke or haze.
void _paintQuickAssistFeltExterior(
  Canvas canvas,
  _PileGeometry geometry,
  Color tone,
  Offset? contact,
  double pressure,
) {
  final roots = List.generate(3, (_) => Path());
  final tips = List.generate(3, (_) => Path());
  for (final fiber in geometry.fibers) {
    final tangent = fiber.tangent;
    final outward = Offset(tangent.dy, -tangent.dx);
    final delta = contact == null ? Offset.zero : fiber.rim - contact;
    final local = contact == null
        ? 1.0
        : 1 / (1 + delta.distanceSquared / 1600);
    final flatten = local * pressure;
    final tangentLean = (delta.dx * tangent.dx + delta.dy * tangent.dy).clamp(
      -34,
      34,
    );
    final length = fiber.extent * (1 - .70 * flatten);
    final lean =
        fiber.drift * 2.7 +
        fiber.curl * .90 +
        flatten * (fiber.curl + tangentLean * .095);
    final start = fiber.rim - outward * .38;
    final end = fiber.rim + outward * length + tangent * lean;
    final curve =
        start +
        outward * (length * .35) +
        tangent * (fiber.curl * .75 + lean * .76);
    final a = Offset.lerp(start, curve, .57)!;
    final b = Offset.lerp(curve, end, .57)!;
    final mid = Offset.lerp(a, b, .57)!;
    final bucket = ((fiber.strength - .28) * 3.6).floor().clamp(0, 2);
    roots[bucket]
      ..moveTo(start.dx, start.dy)
      ..quadraticBezierTo(a.dx, a.dy, mid.dx, mid.dy);
    tips[bucket]
      ..moveTo(mid.dx, mid.dy)
      ..quadraticBezierTo(b.dx, b.dy, end.dx, end.dy);
  }

  final line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  canvas.save();
  canvas.clipPath(geometry.band);
  for (var i = 0; i < roots.length; i++) {
    line
      ..color = tone.withValues(alpha: [.20, .30, .41][i])
      ..strokeWidth = [.74, .97, 1.20][i];
    canvas.drawPath(roots[i], line);
    line
      ..color = tone.withValues(alpha: [.052, .096, .15][i])
      ..strokeWidth = [.28, .39, .52][i];
    canvas.drawPath(tips[i], line);
  }
  canvas.restore();
}
