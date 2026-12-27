import 'package:flutter/material.dart';

import '../../../core/widgets/plush_edge.dart';

/// The hold area is pressed into the composer's continuous felt grain. It has
/// no opaque fill, separate fringe, drop shadow or pointer handling.
class WinterVoiceInset extends StatelessWidget {
  const WinterVoiceInset({
    super.key,
    required this.radius,
    required this.interaction,
    required this.child,
  });

  final BorderRadius radius;
  final PlushInteraction interaction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: interaction.pressure),
      duration: reduced
          ? Duration.zero
          : Duration(milliseconds: interaction.pressed ? 90 : 185),
      curve: Curves.easeOutCubic,
      builder: (_, pressure, content) => CustomPaint(
        painter: _InsetPainter(
          radius,
          dark,
          pressure,
          reduced ? null : interaction.contact,
        ),
        child: content,
      ),
      child: child,
    );
  }
}

class _InsetPainter extends CustomPainter {
  const _InsetPainter(this.radius, this.dark, this.pressure, this.contact);

  final BorderRadius radius;
  final bool dark;
  final double pressure;
  final Offset? contact;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final bounds = Offset.zero & size;
    final outline = RoundedSuperellipseBorder(borderRadius: radius)
        .getOuterPath(bounds);
    final shade = dark ? Colors.black : const Color(0xFF815C39);
    final light = dark ? const Color(0xFFF4DDC6) : Colors.white;
    canvas.save();
    canvas.clipPath(outline);
    canvas.drawColor(
      shade.withValues(alpha: (dark ? .20 : .065) + pressure * .05),
      BlendMode.srcOver,
    );

    // Light falls into the upper seam and grazes the lower lip. Only the
    // blurred inner half of each edge is visible inside the control.
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(bounds.inflate(16))
      ..addPath(outline, Offset.zero);
    void rim(double y, double blur, Color color) {
      canvas.drawPath(
        outside.shift(Offset(0, y)),
        Paint()
          ..color = color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
      );
    }

    rim(1.2 + pressure, 2.1, shade.withValues(alpha: dark ? .56 : .21));
    rim(-1, 1.25, light.withValues(alpha: dark ? .12 : .55));
    if (pressure > 0 && contact != null) {
      canvas.drawCircle(
        contact!,
        75,
        Paint()
          ..shader = RadialGradient(
            colors: [
              shade.withValues(alpha: pressure * (dark ? .42 : .16)),
              shade.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: contact!, radius: 75)),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InsetPainter old) =>
      old.radius != radius ||
      old.dark != dark ||
      old.pressure != pressure ||
      old.contact != contact;
}
