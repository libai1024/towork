import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_skin_theme.dart';

/// Short, static fibers clipped to the existing contour. An inactive skin has
/// no foreground painter; its child element stays mounted across skin changes.
class PlushEdge extends StatelessWidget {
  const PlushEdge._({
    required this.ink,
    required this.outline,
    required this.child,
  });

  final Color? ink;
  final ShapeBorder outline;
  final Widget child;

  static Widget around(
    BuildContext context, {
    required BorderRadius radius,
    required Widget child,
    ShapeBorder? outline,
  }) {
    final skin = AppSkinTheme.edgeOf(context);
    return PlushEdge._(
      ink: skin == null
          ? null
          : AppColors.of(context).labelSecondary
                .withValues(alpha: skin.edgeOpacity),
      outline: outline ?? RoundedRectangleBorder(borderRadius: radius),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: ink == null ? null : _PilePainter(outline, ink!),
    child: child,
  );
}

class _PilePainter extends CustomPainter {
  const _PilePainter(this.outline, this.ink);

  final ShapeBorder outline;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide < 16) return;
    final bounds = Offset.zero & size;
    final edge = outline.getOuterPath(bounds.deflate(1.3));
    final line = Paint()
      ..color = ink
      ..strokeWidth = .58
      ..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.clipPath(outline.getOuterPath(bounds));
    for (final rim in edge.computeMetrics()) {
      final count = math.min(128, math.max(12, (rim.length / 7).floor()));
      for (var i = 0; i < count; i++) {
        final offset = ((i * 37) % 19) / 19;
        final point = rim.getTangentForOffset(
          (i + offset) * rim.length / count,
        );
        if (point == null) continue;
        final normal = Offset(point.vector.dy, -point.vector.dx);
        final fiber = .55 + ((i * 7) % 11) / 14;
        canvas.drawLine(
          point.position - normal * .65,
          point.position + normal * fiber + point.vector * .65,
          line,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(covariant _PilePainter oldDelegate) =>
      oldDelegate.ink != ink || oldDelegate.outline != outline;
}
