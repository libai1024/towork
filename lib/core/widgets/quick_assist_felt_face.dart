import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The established procedural material for Quick Ask, independent of the
/// reference-textured Chat home treatment.
class QuickAssistFeltFacePainter extends CustomPainter {
  const QuickAssistFeltFacePainter(
    this.ink, {
    required this.outline,
    required this.full,
  });

  final Color ink;
  final ShapeBorder outline;
  final bool full;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final random = math.Random(67803);
    final grain = [Path(), Path(), Path()];
    final count = math.min(1900, (size.width * size.height / 39).round());
    for (var i = 0; i < count; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      final amt = random.nextDouble();
      final length = 1.25 + 6.3 * amt * amt;
      final angle = random.nextDouble() * math.pi * 2;
      final dx = math.cos(angle) * length;
      final dy = math.sin(angle) * length;
      final curl = (random.nextDouble() - .5) * 1.5;
      grain[random.nextInt(grain.length)]
        ..moveTo(x, y)
        ..quadraticBezierTo(
          x + dx * .45 + dy * curl,
          y + dy * .45 - dx * curl,
          x + dx,
          y + dy,
        );
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    // Sparse, softly lit roots blend from the fabric inside into the tufted
    // contour. No solid line and the nearby controls paint over this layer.
    final shoulder = Path();
    for (final rim
        in outline.getOuterPath(Offset.zero & size).computeMetrics()) {
      final steps = math.min(650, (rim.length / 1.85).round());
      for (var i = 0; i < steps; i++) {
        final p = rim.getTangentForOffset(
          (i + random.nextDouble()) * rim.length / steps,
        );
        if (p == null) continue;
        final t = p.vector;
        final n = Offset(t.dy, -t.dx);
        final root = p.position - n * (.7 + random.nextDouble() * 4.6);
        final tip =
            p.position -
            n * (random.nextDouble() * .65) +
            t * ((random.nextDouble() - .5) * 4);
        final turn =
            Offset.lerp(root, tip, .68)! +
            t * ((random.nextDouble() - .5) * 2.8);
        shoulder
          ..moveTo(root.dx, root.dy)
          ..quadraticBezierTo(turn.dx, turn.dy, tip.dx, tip.dy);
      }
    }
    paint
      ..color = ink.withValues(alpha: full ? .085 : .061)
      ..strokeWidth = .54;
    canvas.drawPath(shoulder, paint);
    for (var i = 0; i < grain.length; i++) {
      paint
        ..color = ink.withValues(
          alpha: [.032, .050, .075][i] * (full ? 1 : .68),
        )
        ..strokeWidth = [.34, .44, .54][i];
      canvas.drawPath(grain[i], paint);
    }
  }

  @override
  bool shouldRepaint(covariant QuickAssistFeltFacePainter oldDelegate) =>
      ink != oldDelegate.ink ||
      outline != oldDelegate.outline ||
      full != oldDelegate.full;
}
