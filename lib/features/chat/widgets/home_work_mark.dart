import 'package:flutter/material.dart';

import '../../../theme/app_colors.dart';

/// The rising W from the ToWork mark, drawn as one ink stroke. This is
/// decorative next to the greeting and has no launcher tile or tap target.
class HomeWorkMark extends StatelessWidget {
  const HomeWorkMark({super.key, required this.width});
  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final ink = MediaQuery.highContrastOf(context)
        ? colors.labelPrimary
        : colors.accent;
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(width, width * .8),
        painter: _SignaturePainter(ink),
      ),
    );
  }
}

class _SignaturePainter extends CustomPainter {
  const _SignaturePainter(this.ink);
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 40, size.height / 32);
    final stroke = Path()
      ..moveTo(1.1, 8.1)
      ..cubicTo(.4, 5.2, 4.3, 3.8, 5.7, 6.9)
      ..cubicTo(7.2, 10.2, 8.5, 17, 10.2, 21.8)
      ..cubicTo(12.9, 17.8, 15.1, 13.4, 17.4, 10.4)
      ..cubicTo(19.2, 8.1, 21.2, 8.7, 22, 11.6)
      ..cubicTo(23, 15, 23.7, 19.2, 25.4, 22.7)
      ..cubicTo(28.2, 16.9, 32.3, 8, 36.3, 3.4)
      ..cubicTo(37.7, 1.8, 39.8, 2.6, 38.8, 4.8)
      ..cubicTo(34.8, 12.7, 31.2, 21.9, 28.2, 27.2)
      ..cubicTo(26.7, 30.1, 24.3, 30.3, 22.5, 27.7)
      ..cubicTo(20.4, 24.8, 19.6, 20.3, 18.6, 16.7)
      ..cubicTo(15.8, 20.9, 13.8, 25.1, 11.3, 28)
      ..cubicTo(9.9, 29.8, 7.7, 29.4, 6.6, 27.1)
      ..cubicTo(4.7, 22.9, 2.1, 12.4, 1.1, 8.1)
      ..close();
    canvas.drawPath(stroke, Paint()..color = ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SignaturePainter oldDelegate) => oldDelegate.ink != ink;
}
