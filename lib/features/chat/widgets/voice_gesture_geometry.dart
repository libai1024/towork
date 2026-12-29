import 'dart:math' as math;

import 'package:flutter/material.dart';

enum VoiceZone { none, revise, cancel }

/// All coordinates refer to the recording viewport (the card for Quick Ask).
/// The very same paths paint the wings and resolve a drag.
class VoiceGestureGeometry {
  VoiceGestureGeometry(this.size);
  final Size size;
  static const actionHeight = 44.0;
  double get unit => math.min(size.width, math.min(size.height * .68, 480));
  double get crest =>
      size.height - math.min(size.height * .145, size.width * .31);
  double labelX(bool left) => size.width * (left ? .195 : .805);
  double get labelY => crest - unit * .095;
  double get actionTop => labelY - actionHeight / 2;

  // The drawn wings get flatter as a panel gets wider. Fit a single line
  // inside their common inner band without changing the 44-pixel touch area.
  double get labelHeight => math.min(actionHeight, unit * .128);
  double get labelAngle => math.atan2(.2 * unit, size.width);

  /// Reserve the higher of the painted wings and their touch targets.
  double get transcriptLimit =>
      math.max(0, math.min(actionTop, crest - .2 * unit) - 8);

  Path wing(bool left) {
    double x(double fraction) => size.width * (left ? fraction : 1 - fraction);
    double y(double shift) => crest + shift * unit;
    return Path()
      ..moveTo(x(0), y(-.119))
      ..cubicTo(x(.11), y(-.16), x(.29), y(-.195), x(.374), y(-.196))
      ..cubicTo(x(.424), y(-.2), x(.46), y(-.165), x(.461), y(-.119))
      ..cubicTo(x(.464), y(-.078), x(.44), y(-.051), x(.399), y(-.044))
      ..cubicTo(x(.25), y(-.028), x(.105), y(.015), x(0), y(.054))
      ..close();
  }

  /// The open waterline avoids stroking the bottom and sides of the viewport.
  Path get crestLine {
    final w = size.width;
    return Path()
      ..moveTo(0, crest + .096 * unit)
      ..cubicTo(
        w * .29,
        crest - .032 * unit,
        w * .71,
        crest - .032 * unit,
        w,
        crest + .096 * unit,
      );
  }

  Path get base => crestLine
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();

  VoiceZone hit(Offset point) {
    if (wing(true).contains(point)) return VoiceZone.cancel;
    if (wing(false).contains(point)) return VoiceZone.revise;
    return VoiceZone.none;
  }
}

/// Keep the normal focal point on tall screens. In a short Quick Ask sheet
/// or landscape window, move the caption and transcript up as one unit.
class VoiceTranscriptPosition extends SingleChildLayoutDelegate {
  const VoiceTranscriptPosition(this.limit);
  final double limit;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: constraints.maxWidth, maxHeight: limit);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final centered = const Alignment(0, -.07).alongOffset(
      Offset(size.width - childSize.width, size.height - childSize.height),
    );
    return Offset(centered.dx, math.min(centered.dy, limit - childSize.height));
  }

  @override
  bool shouldRelayout(VoiceTranscriptPosition oldDelegate) =>
      limit != oldDelegate.limit;
}

VoiceZone voiceZoneAt(GlobalKey surface, Offset global) {
  final box = surface.currentContext?.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return VoiceZone.none;
  return VoiceGestureGeometry(box.size).hit(box.globalToLocal(global));
}
