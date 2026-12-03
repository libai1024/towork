import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Two small glyph-free material samples extracted from the approved concept.
class ReferenceFelt {
  const ReferenceFelt(this.face, this.edge, this.rail);

  static final _loading = <Brightness, Future<ReferenceFelt>>{};
  static final _ready = <Brightness, ReferenceFelt>{};

  static Future<ReferenceFelt> forBrightness(Brightness brightness) =>
      _loading.putIfAbsent(brightness, () => _load(brightness));

  static ReferenceFelt? readyFor(Brightness brightness) => _ready[brightness];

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

/// Seamless reference grain on the actual component face beneath its content.
class FeltFacePainter extends CustomPainter {
  const FeltFacePainter(
    this.texture, {
    required this.dark,
    required this.composer,
  });
  final ui.Image texture;
  final bool dark, composer;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final face = Offset.zero & size;
    // Light is a broad ellipse falling from the upper left onto the fabric.
    // Paint inside the real silhouette; there is no rim stroke or outer glow.
    final source = Offset(size.width * .28, size.height * -.18);
    final width = size.width * (composer ? .83 : .96);
    final height = size.height * (composer ? 1.20 : 1.08);
    final highlight = (dark ? const Color(0xFFFFE8D3) : const Color(0xFFFFFCF8))
        .withValues(
          alpha: dark ? (composer ? .155 : .095) : (composer ? .79 : .53),
        );
    canvas.save();
    canvas.translate(source.dx, source.dy);
    canvas.scale(width, height);
    canvas.drawRect(
      Rect.fromLTRB(
        -source.dx / width,
        -source.dy / height,
        (size.width - source.dx) / width,
        (size.height - source.dy) / height,
      ),
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1,
          [
            highlight,
            highlight.withValues(alpha: highlight.a * .66),
            highlight.withValues(alpha: 0),
          ],
          const [0, .33, 1],
        ),
    );
    canvas.restore();
    final shade = (dark ? const Color(0xFF14110F) : const Color(0xFFAF8F73))
        .withValues(
          alpha: dark ? (composer ? .23 : .15) : (composer ? .18 : .14),
        );
    canvas.drawRect(
      face,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            shade.withValues(alpha: 0),
            shade.withValues(alpha: shade.a * .55),
            shade,
          ],
          stops: const [.35, .72, 1],
        ).createShader(face),
    );
    final shader = ui.ImageShader(
      texture,
      TileMode.repeated,
      TileMode.repeated,
      Float64List.fromList(Matrix4.diagonal3Values(.72, .72, 1).storage),
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = shader
        ..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(covariant FeltFacePainter oldDelegate) =>
      texture != oldDelegate.texture ||
      dark != oldDelegate.dark ||
      composer != oldDelegate.composer;
}
