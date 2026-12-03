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
  const FeltFacePainter(this.texture);
  final ui.Image texture;

  @override
  void paint(Canvas canvas, Size size) {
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
      texture != oldDelegate.texture;
}
