import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/widgets/surf_foam_painter.dart';

void main() {
  final outline = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.circular(28),
  );
  SurfFoamPainter foam({bool dark = false, bool composer = true}) =>
      SurfFoamPainter(dark: dark, outline: outline, composer: composer);

  ui.Picture render(SurfFoamPainter painter, Size size) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    painter.paint(canvas, size);
    expect(canvas.getSaveCount(), 1);
    return recorder.endRecording();
  }

  test('浪花在紧凑按钮、横竖屏和多行输入框内都能绘制', () {
    for (final composer in [false, true]) {
      final painter = foam(composer: composer);
      expect(painter.hitTest(Offset.zero), isFalse);
      for (final size in const [
        Size.zero,
        Size(10, 10),
        Size(24, 24),
        Size(48, 48),
        Size(146.25, 48),
        Size(281, 56),
        Size(328.5, 97.25),
        Size(768, 154),
        Size(1024, 56),
      ]) {
        render(painter, size).dispose();
      }
    }
  });

  test('切换明暗和改变窗口尺寸后，原有浪花图案保持稳定', () async {
    final painter = foam();
    expect(painter.shouldRepaint(foam()), isFalse);
    expect(painter.shouldRepaint(foam(dark: true)), isTrue);
    expect(painter.shouldRepaint(foam(composer: false)), isTrue);

    Future<List<int>> pixels(SurfFoamPainter painter) async {
      final picture = render(painter, const Size(320, 56));
      final image = await picture.toImage(320, 56);
      try {
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        return bytes!.buffer.asUint8List();
      } finally {
        image.dispose();
        picture.dispose();
      }
    }

    final original = await pixels(painter);
    expect(original.any((v) => v != 0), isTrue);
    expect(await pixels(foam(dark: true)), isNot(orderedEquals(original)));
    for (var i = 0; i < 32; i++) {
      render(painter, Size(340.0 + i, 56)).dispose();
    }
    expect(await pixels(painter), orderedEquals(original));
  });
}
