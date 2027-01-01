import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/summer_surf_palette.dart';

/// A single outward glint on entering voice mode. A pointer touching the
/// prompt never restarts it. The label takes priority on narrow screens.
class VoicePromptWave extends StatelessWidget {
  const VoicePromptWave({super.key, required this.color, required this.label});

  final Color color;
  final Widget label;

  @override
  Widget build(BuildContext context) {
    final accent =
        SummerSurfPalette.maybeOf(context)?.wave ??
        AppColors.of(context).accentText;
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    return LayoutBuilder(
      builder: (context, constraints) => TweenAnimationBuilder<double>(
        duration: still ? Duration.zero : const Duration(milliseconds: 580),
        tween: Tween(begin: still ? 1.0 : 0.0, end: 1.0),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: constraints.maxWidth),
          child: label,
        ),
        builder: (context, phase, text) {
          Widget strokes(bool left) => Expanded(
            child: Align(
              heightFactor: 1,
              alignment: left ? Alignment.centerRight : Alignment.centerLeft,
              child: CustomPaint(
                size: const Size(36, 20),
                painter: _PromptPainter(color, accent, left, still ? 1 : phase),
              ),
            ),
          );
          return Row(
            textDirection: TextDirection.ltr,
            children: [strokes(true), text!, strokes(false)],
          );
        },
      ),
    );
  }
}

class _PromptPainter extends CustomPainter {
  const _PromptPainter(this.ink, this.accent, this.left, this.phase);
  final Color ink, accent;
  final bool left;
  final double phase;
  static const _heights = [4.0, 9.0, 13.0, 7.0, 4.0, 2.0, 1.0];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 19) return;
    final pen = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    for (var i = 0; i < _heights.length; i++) {
      final d = 10 + i * 3.9;
      if (d > size.width - 1) break;
      final x = left ? size.width - d : d;
      final crest = math.max(0.0, 1 - (phase * 10 - 2 - i).abs() / 2);
      final half = _heights[i] * .5 + crest * 1.8;
      pen.color = Color.lerp(
        ink,
        accent,
        crest,
      )!.withValues(alpha: .78 - .09 * i + .18 * crest);
      canvas.drawLine(Offset(x, y - half), Offset(x, y + half), pen);
    }
  }

  @override
  bool shouldRepaint(_PromptPainter old) =>
      old.phase != phase ||
      old.left != left ||
      old.ink != ink ||
      old.accent != accent;
}
