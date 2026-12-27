import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_skin_theme.dart';

part 'plush_edge_clearance.dart';
part 'plush_edge_felt.dart';
part 'plush_edge_geometry.dart';
part 'plush_edge_quick_assist.dart';

enum PlushPlacement { inside, outside }

const _exteriorExtent = 4.5;

/// The dark home skin favors two coherent material surfaces over individual
/// stitch lines around their child controls or transparent hit areas.
class PlushEdgeScope extends InheritedWidget {
  const PlushEdgeScope({
    super.key,
    required this.quietInwardEdges,
    required super.child,
  });

  final bool quietInwardEdges;

  static bool _quietInwardEdges(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<PlushEdgeScope>()
          ?.quietInwardEdges ??
      false;

  static bool referenceHomeOf(BuildContext context) =>
      AppSkinTheme.edgeOf(context) != null && _quietInwardEdges(context);

  @override
  bool updateShouldNotify(PlushEdgeScope oldWidget) =>
      quietInwardEdges != oldWidget.quietInwardEdges;
}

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
    required this.materialLoft,
    required this.materialTexture,
    required this.outline,
    required this.placement,
    required this.interaction,
    required this.child,
  });

  final Color? ink;
  final Color tipInk;
  final Color? materialInk;
  final ui.Image? materialTexture;
  final double materialLoft;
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
    double materialLoft = 0,
    ui.Image? materialTexture,
  }) {
    final quiet =
        placement == PlushPlacement.inside &&
        PlushEdgeScope.referenceHomeOf(context);
    final skin = painted && !quiet ? AppSkinTheme.edgeOf(context) : null;
    final colors = AppColors.of(context);
    return PlushEdge._(
      ink: skin == null
          ? null
          : colors.labelSecondary.withValues(alpha: skin.edgeOpacity),
      tipInk: colors.bgPrimary,
      materialInk: materialInk,
      materialLoft: materialLoft,
      materialTexture: materialTexture,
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
    final bleed = outside
        ? (materialInk == null
              ? _exteriorExtent
              : materialTexture != null
              ? materialLoft * 1.38 + 2.0
              : materialLoft + 1.35)
        : 0.0;
    Widget pile() {
      final paint = _PileLayer(
        outline: outline,
        ink: color!,
        tipInk: tipInk,
        materialInk: materialInk,
        materialLoft: materialLoft,
        materialTexture: materialTexture,
        bleed: bleed,
        interaction: interaction,
        outside: outside,
      );
      return Positioned.fill(
        left: -bleed,
        top: -bleed,
        right: -bleed,
        bottom: -bleed,
        child: IgnorePointer(
          child: outside
              ? _ExteriorClearance(
                  faceBox: () => context.findRenderObject() as RenderBox,
                  bleed: bleed,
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
    required this.materialLoft,
    required this.materialTexture,
    required this.bleed,
    required this.interaction,
    required this.outside,
  });

  final ShapeBorder outline;
  final bool outside;
  final Color ink, tipInk;
  final Color? materialInk;
  final ui.Image? materialTexture;
  final double materialLoft, bleed;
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
        materialLoft: widget.materialLoft,
        materialTexture: widget.materialTexture,
        bleed: widget.bleed,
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

class _PilePainter extends CustomPainter {
  _PilePainter({
    required this.outline,
    required this.ink,
    required this.tipInk,
    required this.materialInk,
    required this.materialLoft,
    required this.materialTexture,
    required this.bleed,
    required this.outside,
    required this.geometry,
    required this.interaction,
    required Animation<double> motion,
    required this.pressure,
  }) : super(repaint: interaction == null ? null : motion);

  final ShapeBorder outline;
  final Color ink, tipInk;
  final Color? materialInk;
  final ui.Image? materialTexture;
  final double materialLoft, bleed;
  final bool outside;
  final _PileGeometry geometry;
  final PlushInteraction? interaction;
  final double Function() pressure;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide < 16 + bleed * 2) return;
    geometry.update(
      size,
      outline,
      outside,
      bleed,
      materialLoft,
      materialTexture != null,
    );
    if (materialInk case final tone? when materialLoft > 0) {
      if (materialTexture case final texture?) {
        _paintFeltExterior(
          canvas,
          geometry,
          texture,
          tone,
          materialLoft,
          interaction?.contact,
          interaction == null ? 0 : pressure(),
        );
      } else {
        _paintQuickAssistFeltExterior(
          canvas,
          geometry,
          tone,
          interaction?.contact,
          interaction == null ? 0 : pressure(),
        );
      }
      return;
    }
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
      oldDelegate.materialLoft != materialLoft ||
      oldDelegate.materialTexture != materialTexture ||
      oldDelegate.bleed != bleed ||
      oldDelegate.outline != outline ||
      oldDelegate.outside != outside ||
      oldDelegate.interaction?.contact != interaction?.contact ||
      (oldDelegate.interaction == null) != (interaction == null);
}
