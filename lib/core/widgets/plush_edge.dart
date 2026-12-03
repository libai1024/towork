import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_skin_theme.dart';

part 'plush_edge_clearance.dart';

enum PlushPlacement { inside, outside }

const _exteriorExtent = 4.5;

/// Visual input only. Borrow the host control's gesture/focus state; the skin
/// never claims pointers, focus, or an accessibility action of its own.
@immutable
class PlushInteraction {
  const PlushInteraction({
    this.pressed = false,
    this.pressSerial = 0,
    this.contact,
    this.highlighted = false,
  });

  final bool pressed, highlighted;
  final int pressSerial;
  final Offset? contact;

  double get pressure => pressed ? 1 : (highlighted ? .15 : 0);
}

/// Optional fleece, clipped to the existing contour. The child stays mounted
/// across skin, focus and accessibility changes.
class PlushEdge extends StatelessWidget {
  const PlushEdge._({
    required this.ink,
    required this.tipInk,
    required this.materialInk,
    required this.outline,
    required this.placement,
    required this.interaction,
    required this.child,
  });

  final Color? ink;
  final Color tipInk;
  final Color? materialInk;
  final ShapeBorder outline;
  final PlushPlacement placement;
  final PlushInteraction? interaction;
  final Widget child;

  static Widget around(
    BuildContext context, {
    required BorderRadius radius,
    required Widget child,
    ShapeBorder? outline,
    PlushPlacement placement = PlushPlacement.inside,
    PlushInteraction? interaction,
    bool painted = true,
    Color? materialInk,
  }) {
    final skin = painted ? AppSkinTheme.edgeOf(context) : null;
    final colors = AppColors.of(context);
    return PlushEdge._(
      ink: skin == null
          ? null
          : colors.labelSecondary.withValues(alpha: skin.edgeOpacity),
      tipInk: colors.bgPrimary,
      materialInk: materialInk,
      outline: outline ?? RoundedRectangleBorder(borderRadius: radius),
      placement: placement,
      interaction: skin != null && !MediaQuery.disableAnimationsOf(context)
          ? interaction
          : null,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final outside = placement == PlushPlacement.outside;
    final color = ink;
    Widget pile() {
      final paint = _PileLayer(
        outline: outline,
        ink: color!,
        tipInk: tipInk,
        materialInk: materialInk,
        interaction: interaction,
        outside: outside,
      );
      return Positioned.fill(
        left: outside ? -_exteriorExtent : 0,
        top: outside ? -_exteriorExtent : 0,
        right: outside ? -_exteriorExtent : 0,
        bottom: outside ? -_exteriorExtent : 0,
        child: IgnorePointer(
          child: outside
              ? _ExteriorClearance(
                  faceBox: () => context.findRenderObject() as RenderBox,
                  child: paint,
                )
              : paint,
        ),
      );
    }

    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        // Put exterior pile behind the unchanged face; do not tint its
        // antialiased edge, even on disabled or translucent button variants.
        if (outside && color != null) pile(),
        KeyedSubtree(key: const ValueKey('plush-face'), child: child),
        if (!outside && color != null) pile(),
      ],
    );
  }
}

class _PileLayer extends StatefulWidget {
  const _PileLayer({
    required this.outline,
    required this.ink,
    required this.tipInk,
    required this.materialInk,
    required this.interaction,
    required this.outside,
  });

  final ShapeBorder outline;
  final bool outside;
  final Color ink, tipInk;
  final Color? materialInk;
  final PlushInteraction? interaction;

  @override
  State<_PileLayer> createState() => _PileLayerState();
}

class _PileLayerState extends State<_PileLayer>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(vsync: this, value: 1);
  double _from = 0, _to = 0;
  Curve _curve = Curves.easeOutCubic;
  final _geometry = _PileGeometry();

  double get _pressure =>
      _from + (_to - _from) * _curve.transform(_motion.value);

  @override
  void initState() {
    super.initState();
    _to = widget.interaction?.pressure ?? 0;
    _from = _to;
    if (widget.interaction?.pressed != true) return;
    // The voice feedback surface can appear after the hold is already active.
    _from = 0;
    _motion.duration = const Duration(milliseconds: 90);
    _motion.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant _PileLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final interaction = widget.interaction;
    if (interaction == null) {
      if (oldWidget.interaction != null) {
        _from = _to = 0;
        _motion.stop();
      }
      return;
    }
    final fastTap =
        !interaction.pressed &&
        oldWidget.interaction != null &&
        interaction.pressSerial != oldWidget.interaction!.pressSerial;
    if (!fastTap && interaction.pressure == _to) return;
    _from = fastTap ? math.max(_pressure, .63) : _pressure;
    _to = interaction.pressure;
    final releasing = _from > .3 && _to < _from;
    _curve = releasing ? Curves.easeOutBack : Curves.easeOutCubic;
    _motion.duration = Duration(milliseconds: releasing ? 185 : 90);
    _motion.forward(from: 0);
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _PilePainter(
        outline: widget.outline,
        ink: widget.ink,
        tipInk: widget.tipInk,
        materialInk: widget.materialInk,
        outside: widget.outside,
        geometry: _geometry,
        interaction: widget.interaction,
        // Only the overlay's layer repaints on each frame, not its content.
        motion: _motion,
        pressure: () => _pressure,
      ),
    ),
  );
}

typedef _Fiber = ({
  Offset rim,
  Offset tangent,
  double depth,
  double extent,
  double drift,
  double curl,
  double width,
  double strength,
  bool pale,
});

class _PileGeometry {
  Size? _size;
  ShapeBorder? _outline;
  bool? _outside;
  late Path band;
  late Path halo;
  final fibers = <_Fiber>[];

  void update(Size size, ShapeBorder outline, bool outside) {
    if (size == _size && outline == _outline && outside == _outside) return;
    _size = size;
    _outline = outline;
    _outside = outside;
    final canvas = Offset.zero & size;
    final box = canvas.deflate(outside ? _exteriorExtent : 0);
    final rim = outline.getOuterPath(box);
    band = Path.combine(
      PathOperation.difference,
      outside ? (Path()..addRect(canvas)) : rim,
      outside
          // Keep the original antialiased fringe byte-identical. Roots still
          // use the exact rim below; this half pixel only guards compositing.
          ? outline.getOuterPath(box.inflate(.46))
          : outline.getOuterPath(box.deflate(4.2)),
    );
    halo = outline.getOuterPath(box.inflate(outside ? 1.05 : -1.05));
    fibers.clear();
    final random = math.Random(562109);
    for (final contour in rim.computeMetrics()) {
      final count = math.min(
        384 - fibers.length,
        (contour.length / 1.40).ceil(),
      );
      for (var i = 0; i < count; i++) {
        final at = (i + random.nextDouble()) * contour.length / count;
        final tangent = contour.getTangentForOffset(at);
        if (tangent == null) continue;
        final longer = random.nextDouble();
        final depth = 1.18 + 2.50 * longer;
        fibers.add((
          rim: tangent.position,
          tangent: tangent.vector,
          depth: depth,
          extent:
              depth * (.56 + .53 * random.nextDouble()) + (outside ? .41 : 0),
          drift: (random.nextDouble() - .5) * 2.6,
          curl: (random.nextDouble() - .5) * 2.9,
          width: .30 + random.nextDouble() * .46,
          strength: .28 + random.nextDouble() * .86,
          pale: random.nextDouble() < .61,
        ));
      }
    }
  }
}

class _PilePainter extends CustomPainter {
  _PilePainter({
    required this.outline,
    required this.ink,
    required this.tipInk,
    required this.materialInk,
    required this.outside,
    required this.geometry,
    required this.interaction,
    required Animation<double> motion,
    required this.pressure,
  }) : super(repaint: interaction == null ? null : motion);

  final ShapeBorder outline;
  final Color ink, tipInk;
  final Color? materialInk;
  final bool outside;
  final _PileGeometry geometry;
  final PlushInteraction? interaction;
  final double Function() pressure;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide < 16 + (outside ? _exteriorExtent * 2 : 0)) {
      return;
    }
    geometry.update(size, outline, outside);
    final texture = Path();
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final contact = interaction?.contact;
    final compress = interaction == null ? 0.0 : pressure();
    canvas.save();
    // No soft clip coverage may blend this layer inside the original face.
    canvas.clipPath(geometry.band, doAntiAlias: !outside);
    final material = materialInk;
    final softTip = outside ? Color.lerp(ink, tipInk, .42)! : tipInk;
    if (material == null) {
      final haloInk = outside ? ink : tipInk;
      line
        ..color = haloInk.withValues(alpha: ink.a * (outside ? .12 : .20))
        ..strokeWidth = 2.15;
      canvas.drawPath(geometry.halo, line);
      line
        ..color = haloInk.withValues(alpha: ink.a * (outside ? .055 : .12))
        ..strokeWidth = 3.05;
      canvas.drawPath(geometry.halo, line);
    }
    for (final fiber in geometry.fibers) {
      final tangent = fiber.tangent;
      final outward = Offset(tangent.dy, -tangent.dx);
      final offset = contact == null ? Offset.zero : fiber.rim - contact;
      final local = contact == null
          ? 1.0
          : 1 / (1 + (offset.distanceSquared / 1120));
      final yield = local * compress;
      final lean = (offset.dx * tangent.dx + offset.dy * tangent.dy)
          .clamp(-24.0, 24.0)
          .toDouble();
      final length =
          fiber.extent *
          (material == null ? 1 : .78) *
          (1 - (outside ? .70 : .58) * yield);
      final drift =
          fiber.drift +
          yield * (fiber.curl * .5 + lean * (outside ? .092 : .055));
      final root = outside ? fiber.rim : fiber.rim - outward * fiber.depth;
      final tip = root + outward * length + tangent * drift;
      final control =
          root + outward * (length * .70) + tangent * (drift * .3 + fiber.curl);
      texture
        ..reset()
        ..moveTo(root.dx, root.dy)
        ..quadraticBezierTo(control.dx, control.dy, tip.dx, tip.dy);
      final tint = material ?? (fiber.pale ? softTip : ink);
      line
        ..color = tint.withValues(
          alpha: fiber.strength * (material == null ? ink.a * .33 : .19),
        )
        ..strokeWidth = fiber.width + (material == null ? 1.03 : .72);
      canvas.drawPath(texture, line);
      line
        ..color = tint.withValues(
          alpha:
              fiber.strength *
              (material == null ? ink.a * (outside ? 1.16 : .91) : .69),
        )
        ..strokeWidth = fiber.width;
      canvas.drawPath(texture, line);
    }
    canvas.restore();
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(covariant _PilePainter oldDelegate) =>
      oldDelegate.ink != ink ||
      oldDelegate.tipInk != tipInk ||
      oldDelegate.materialInk != materialInk ||
      oldDelegate.outline != outline ||
      oldDelegate.outside != outside ||
      oldDelegate.interaction?.contact != interaction?.contact ||
      (oldDelegate.interaction == null) != (interaction == null);
}
