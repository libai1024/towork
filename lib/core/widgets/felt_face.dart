import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Glyph-free material samples extracted from the approved concept.
class ReferenceFelt {
  const ReferenceFelt(this.face, this.edge, this.rail);

  static final _loading = <Brightness, Future<ReferenceFelt>>{};
  static final _ready = <Brightness, ReferenceFelt>{};

  static Future<ReferenceFelt> forBrightness(Brightness brightness) =>
      _loading.putIfAbsent(brightness, () => _load(brightness));

  static ReferenceFelt? readyFor(Brightness brightness) => _ready[brightness];

  /// Prepare both palettes once so a system appearance change has the
  /// appropriate material on its first frame.
  static Future<void> prepare() async {
    try {
      await Future.wait([
        for (final mode in Brightness.values)
          if (readyFor(mode) == null) forBrightness(mode),
      ]);
    } catch (_) {
      // Missing decoration must not block a usable workspace.
    }
  }

  static Widget buildWith(
    BuildContext context, {
    required Widget Function(BuildContext, ReferenceFelt?) builder,
    bool enabled = true,
  }) {
    final brightness = Theme.of(context).brightness;
    return FutureBuilder<ReferenceFelt>(
      future: enabled ? forBrightness(brightness) : null,
      builder: (context, _) =>
          builder(context, enabled ? readyFor(brightness) : null),
    );
  }

  final ui.Image face, edge, rail;

  static Future<ReferenceFelt> _load(Brightness brightness) async {
    final prefix = brightness == Brightness.light
        ? 'home_felt_light'
        : 'home_felt';
    Future<ui.Image> read(String name) async {
      final bytes = await rootBundle.load('assets/skins/${prefix}_$name.png');
      final codec = await ui.instantiateImageCodec(bytes.buffer.asUint8List());
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    }

    final textures = await Future.wait([
      read('face'),
      read('edge'),
      read('rail'),
    ]);
    return _ready[brightness] = ReferenceFelt(
      textures[0],
      textures[1],
      textures[2],
    );
  }
}

/// Seamless reference wool-felt grain and soft rim-lit cushion falloff painted
/// inside the actual component face beneath its content.
class FeltFacePainter extends CustomPainter {
  const FeltFacePainter(
    this.texture, {
    required this.dark,
    required this.composer,
    required this.outline,
  });

  final ui.Image texture;
  final bool dark, composer;
  final ShapeBorder outline;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final face = Offset.zero & size;
    final contour = outline.getOuterPath(face);

    // 1. Seamless high-pass curly wool/felt texture from the approved concept.
    final grainScale = composer ? .82 : .76;
    final shader = ui.ImageShader(
      texture,
      TileMode.repeated,
      TileMode.repeated,
      Float64List.fromList(
        Matrix4.diagonal3Values(grainScale, grainScale, 1).storage,
      ),
    );
    final grainPaint = Paint()
      ..shader = shader
      ..filterQuality = FilterQuality.medium;
    if (!dark) {
      // The pale wool sample contains very low-alpha strands. Keep enough
      // contrast for them to survive filtering on a high-density display.
      grainPaint.colorFilter = const ColorFilter.matrix([
        1, 0, 0, 0, 0, // Red
        0, 1, 0, 0, 0, // Green
        0, 0, 1, 0, 0, // Blue
        0, 0, 0, 1.85, 0, // Alpha
      ]);
    }
    canvas.drawRect(face, grainPaint);

    // 2. Soft grazing velvet shoulder light hugging the upper rounded rim —
    // keeps the middle/lower felt deep and matte instead of washing out the face.
    if (dark) {
      final rimLight = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = composer ? 8.5 : 5.5
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, composer ? 6.5 : 4.2)
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF887F77).withValues(alpha: composer ? .24 : .22),
            const Color(0xFF6B645E).withValues(alpha: composer ? .10 : .09),
            const Color(0x00000000),
          ],
          stops: const [0, .28, .56],
        ).createShader(face);
      canvas.drawPath(contour, rimLight);

      // Subtle inner perimeter velvet feathering softens the geometric cut-out.
      final rimFeather = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.0)
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF56504C).withValues(alpha: .36),
            const Color(0xFF33302E).withValues(alpha: .28),
            const Color(0xFF191819).withValues(alpha: .42),
          ],
          stops: const [0, .52, 1],
        ).createShader(face);
      canvas.drawPath(contour, rimFeather);
    } else {
      // Light mode: calm matte cashmere cushion (no glossy specular hot-spot or
      // heavy muddy bottom gradient).
      final cushion = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = composer ? 9.0 : 5.0
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, composer ? 7.0 : 4.0)
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFFFFFFFF).withValues(alpha: composer ? .34 : .24),
            const Color(0x00FFFFFF),
          ],
          stops: const [0, .48],
        ).createShader(face);
      canvas.drawPath(contour, cushion);

      final rimFeather = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2)
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            (composer ? const Color(0xFFFDFCF9) : const Color(0xFFFFFEFC))
                .withValues(alpha: .42),
            (composer ? const Color(0xFFEBE9E2) : const Color(0xFFF3F2ED))
                .withValues(alpha: composer ? .34 : .22),
          ],
        ).createShader(face);
      canvas.drawPath(contour, rimFeather);
    }
  }

  @override
  bool shouldRepaint(covariant FeltFacePainter oldDelegate) =>
      texture != oldDelegate.texture ||
      dark != oldDelegate.dark ||
      composer != oldDelegate.composer ||
      outline != oldDelegate.outline;
}
