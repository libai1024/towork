import 'package:flutter/material.dart';

import '../../../core/widgets/felt_face.dart';
import '../../../core/widgets/plush_edge.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/winter_home_palette.dart';
import 'voice_gesture_geometry.dart';

/// The recording overlay paints behind the existing gesture and semantics
/// tree. Meter samples only rebuild the wave, never the three curved faces.
class WinterRecordingBackdrop extends StatelessWidget {
  const WinterRecordingBackdrop({
    super.key,
    required this.geometry,
    required this.zone,
  });

  final VoiceGestureGeometry geometry;
  final VoiceZone zone;

  @override
  Widget build(BuildContext context) {
    final palette = WinterHomePalette.of(context);
    final colors = AppColors.of(context);
    final size = geometry.size;
    final top = geometry.wing(true).getBounds().top - 16;
    Widget wing(bool left) {
      final active = zone == (left ? VoiceZone.cancel : VoiceZone.revise);
      // Mirror the painted left shape so both outlines wind clockwise and
      // their fibers point outwards. Hit testing uses geometry.wing directly.
      return Transform.flip(
        flipX: !left,
        child: RecordingSurface(
          key: ValueKey(left ? 'winter-cancel-wing' : 'winter-edit-wing'),
          outline: _VoiceContour(size, base: false),
          color: active
              ? (left ? colors.overdueForeground : colors.brand)
              : palette.rail,
          interaction: PlushInteraction(pressed: active),
          child: const SizedBox.expand(),
        ),
      );
    }

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                // Hide underlying messages while reading a partial transcript.
                colors: [palette.left, palette.center, palette.left],
                stops: const [0, .43, 1],
              ),
            ),
          ),
          Positioned.fill(
            top: top,
            child: RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  wing(true),
                  wing(false),
                  RecordingSurface(
                    key: const ValueKey('winter-recording-base'),
                    outline: _VoiceContour(size, base: true),
                    color: palette.composer,
                    interaction: const PlushInteraction(),
                    base: true,
                    child: const SizedBox.expand(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Only the arc and wings use this border. The underlying paths remain in
/// recording-viewport coordinates, even on rotation or a short viewport.
class _VoiceContour extends ShapeBorder {
  const _VoiceContour(this.viewport, {required this.base});

  final Size viewport;
  final bool base;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final geometry = VoiceGestureGeometry(viewport);
    final path = base ? geometry.base : geometry.wing(true);
    return path.shift(Offset(rect.left, rect.bottom - viewport.height));
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect);

  @override
  ShapeBorder scale(double t) => this;

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  bool operator ==(Object other) =>
      other is _VoiceContour &&
      other.viewport == viewport &&
      other.base == base;

  @override
  int get hashCode => Object.hash(viewport, base);
}

/// The live transcript and gesture targets use one continuous fabric treatment.
/// Other routes keep their original transcript and generic contour.
class RecordingSurface extends StatelessWidget {
  const RecordingSurface({
    super.key,
    this.radius = BorderRadius.zero,
    this.outline,
    this.color,
    this.base = false,
    required this.interaction,
    required this.child,
  });

  final BorderRadius radius;
  final ShapeBorder? outline;
  final Color? color;
  final bool base;
  final PlushInteraction interaction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!PlushEdgeScope.referenceHomeOf(context)) {
      return PlushEdge.around(
        context,
        radius: radius,
        interaction: interaction,
        child: child,
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palette = WinterHomePalette.of(context);
    final shape = outline ?? RoundedSuperellipseBorder(borderRadius: radius);
    final body = color ?? palette.rail;
    final shadow = dark ? Colors.black : palette.warmMarker;
    // The active wing carries an inverse label. Keep its upper nap close to
    // the selected color so even the brightest part remains legible.
    final highlight = outline != null && interaction.pressed
        ? .09
        : dark
        ? .32
        : .42;
    return ReferenceFelt.buildWith(
      context,
      builder: (context, felt) => PlushEdge.around(
        context,
        radius: radius,
        outline: shape,
        placement: PlushPlacement.outside,
        materialInk: palette.pile,
        materialTexture: base ? felt?.edge : felt?.rail,
        materialLoft: base ? 11 : 8,
        interaction: interaction,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            shape: shape,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(body, palette.pile, highlight)!,
                body,
                Color.lerp(body, shadow, .09)!,
              ],
              stops: const [0, .44, 1],
            ),
            shadows: [
              BoxShadow(
                color: shadow.withValues(alpha: dark ? .48 : .32),
                blurRadius: 14,
                offset: Offset(0, base ? -3 : 4),
              ),
            ],
          ),
          child: ClipPath(
            clipper: ShapeBorderClipper(shape: shape),
            child: CustomPaint(
              painter: felt == null
                  ? null
                  : FeltFacePainter(
                      felt.face,
                      dark: dark,
                      composer: base,
                      outline: shape,
                    ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
