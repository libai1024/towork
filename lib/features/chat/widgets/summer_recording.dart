import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../theme/summer_surf_palette.dart';
import 'voice_gesture_geometry.dart';

/// A stationary shoreline behind the recording controls. Moving between drag
/// targets repaints the wings. Microphone events repaint only the level meter.
class SummerRecordingBackdrop extends StatelessWidget {
  const SummerRecordingBackdrop({
    super.key,
    required this.surf,
    required this.zone,
    required this.cancel,
  });

  final SummerSurfPalette surf;
  final VoiceZone zone;
  final Color cancel;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: surf.veil),
        child: CustomPaint(painter: _ShorePainter(surf, zone, cancel)),
      ),
    ),
  );
}

class _ShorePainter extends CustomPainter {
  const _ShorePainter(this.surf, this.zone, this.cancel);
  final SummerSurfPalette surf;
  final VoiceZone zone;
  final Color cancel;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final g = VoiceGestureGeometry(size);
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .9;
    for (final left in [true, false]) {
      final active = zone == (left ? VoiceZone.cancel : VoiceZone.revise);
      final shape = g.wing(left);
      final fill = Paint();
      if (active && left) {
        fill.color = cancel;
      } else {
        fill.shader = (active ? surf.revise : surf.wing).createShader(
          shape.getBounds(),
        );
      }
      canvas.drawPath(shape, fill);
      edge.color = active ? surf.foam : surf.rim;
      canvas.drawPath(shape, edge);
    }

    final water = g.base;
    canvas.drawPath(
      water,
      Paint()..shader = surf.base.createShader(water.getBounds()),
    );
    canvas.save();
    canvas.clipPath(water);
    final cap = math.min(1.0, (size.height - g.crest) / 62);
    edge
      ..color = surf.foam.withValues(alpha: surf.dark ? .12 : .50)
      ..strokeWidth = 9 * cap;
    final crest = g.crestLine;
    canvas.drawPath(crest, edge);
    _paintBreak(canvas, crest, size.width, cap);
    canvas.restore();
  }

  void _paintBreak(Canvas canvas, Path water, double width, double scale) {
    // Follow the cubic at the top of VoiceGestureGeometry.base. Its left
    // and right slopes meet at the center directly above the sound meter.
    final edge = water.computeMetrics().first;
    final line = Path(), lace = Path(), drops = Path(), cells = Path();
    final random = math.Random(29);
    final phase = width / 51;
    final step = math.max(2.0, width / 280);
    for (double s = 0; s < edge.length; s += step) {
      final point = edge.getTangentForOffset(s)!.position;
      if (point.dx >= width - .1) break;
      final gain = .42 + .58 * math.pow(2 * point.dx / width - 1, 2);
      final swell = math.sin(s * .052 + phase) + .45 * math.sin(s * .107);
      final y = point.dy + (3 + gain * (2 + swell * 2.4)) * scale;
      final tail = y + (3.3 - 2.2 * math.cos(s * .078)) * scale;
      if (s == 0) {
        line.moveTo(point.dx, y);
        lace.moveTo(point.dx, tail);
      } else {
        line.lineTo(point.dx, y);
        lace.lineTo(point.dx, tail);
      }
      if (random.nextDouble() > .22 * gain) continue;
      for (var n = 0; n < 4; n++) {
        final radius = (n == 0 ? 1.15 : .24) + random.nextDouble() * .93;
        final bubble = Offset(
          point.dx + (random.nextDouble() - .5) * 15,
          y + (random.nextDouble() * 7 - 1) * scale,
        );
        (n == 0 ? cells : drops).addOval(
          Rect.fromCircle(center: bubble, radius: radius * scale),
        );
      }
    }
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = surf.wave.withValues(alpha: surf.dark ? .2 : .13)
      ..strokeWidth = 2.7 * scale;
    canvas.drawPath(line, stroke);
    stroke
      ..color = surf.foam
      ..strokeWidth = 1.45 * scale;
    canvas.drawPath(line, stroke);
    stroke.strokeWidth = .72 * scale;
    canvas.drawPath(cells, stroke);
    canvas.drawPath(drops, Paint()..color = surf.foam);
    stroke.color = surf.foam.withValues(alpha: surf.dark ? .22 : .72);
    canvas.drawPath(lace, stroke);
  }

  @override
  bool shouldRepaint(_ShorePainter old) =>
      old.surf != surf || old.zone != zone || old.cancel != cancel;
}
