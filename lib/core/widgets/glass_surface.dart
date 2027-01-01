import 'dart:math' as math;
import 'dart:ui';
import 'dart:ui' as ui show Image;

import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_skin_theme.dart';
import '../../theme/summer_surf_palette.dart';
import '../../theme/app_text_styles.dart';
import '../../theme/white_light_surfaces.dart';
import '../../theme/winter_home_palette.dart';
import 'app_pressable.dart';
import 'felt_face.dart';
import 'plush_edge.dart';
import 'quick_assist_felt_face.dart';
import 'surf_foam_painter.dart';

part 'winter_glass.dart';

enum HomeSurface { rail, composer }

EdgeInsets winterComposerPadding(BuildContext context, bool mobile) {
  if (!PlushEdgeScope.referenceHomeOf(context)) {
    return const EdgeInsets.symmetric(horizontal: 6, vertical: 4);
  }
  return mobile
      ? const EdgeInsets.fromLTRB(6, 10, 6, 4)
      : const EdgeInsets.symmetric(horizontal: 12, vertical: 11);
}

double winterComposerRadius(BuildContext context, bool mobile) =>
    PlushEdgeScope.referenceHomeOf(context) ? (mobile ? 30 : 43) : 24;

Color voicePromptInk(BuildContext context) {
  final c = AppColors.of(context);
  final surf = SummerSurfPalette.maybeOf(context);
  if (surf != null) return surf.secondary;
  if (!PlushEdgeScope.referenceHomeOf(context)) return c.labelSecondary;
  return Color.lerp(
    c.labelPrimary,
    WinterHomePalette.of(context).secondary,
    .72,
  )!;
}

TextStyle voicePromptStyle(BuildContext context, bool mobile) {
  final ink =
      SummerSurfPalette.maybeOf(context)?.ink ??
      AppColors.of(context).labelPrimary;
  if (!PlushEdgeScope.referenceHomeOf(context)) {
    return AppTextStyles.body.copyWith(color: ink, fontWeight: FontWeight.w500);
  }
  return (mobile ? AppTextStyles.body : AppTextStyles.controlTitle).copyWith(
    color: Color.lerp(ink, WinterHomePalette.of(context).secondary, .32),
    fontWeight: FontWeight.w600,
  );
}

/// Floating navigation and controls, not the material for content beneath them.
///
/// Flutter exposes no reduce-transparency flag. Accessible navigation and high
/// contrast therefore use a solid surface, preserving legibility without blur.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.radius = 32,
    this.padding = EdgeInsets.zero,
    this.blur = 12,
    this.opacity,
    this.elevated = true,
    this.floatingRail = false,
    this.homeSurface,
    this.fringeExclusion,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double blur;
  final double? opacity;
  final bool elevated;

  /// Only the two home navigation controls float above the conversation.
  final bool floatingRail;

  /// Opt in to seasonal rail or composer materials.
  final HomeSurface? homeSurface;

  /// The voice gesture shares the composer, but must leave its fabric still.
  final GlobalKey? fringeExclusion;

  @override
  Widget build(BuildContext context) {
    if (homeSurface == null) return _surface(context, null);
    return ReferenceFelt.buildWith(
      context,
      enabled: PlushEdgeScope.referenceHomeOf(context),
      builder: _surface,
    );
  }

  Widget _surface(BuildContext context, ReferenceFelt? reference) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = AppColors.of(context);
    final media = MediaQuery.of(context);
    final opaque = media.highContrast || media.accessibleNavigation;
    final corners = BorderRadius.circular(radius);
    final outline = RoundedSuperellipseBorder(borderRadius: corners);
    final tint = dark ? c.bgTertiary : c.bgPrimary;
    final homeMaterial = PlushEdgeScope.referenceHomeOf(context);
    final fringe =
        homeSurface != null &&
        (homeMaterial || dark) &&
        !opaque &&
        AppSkinTheme.edgeOf(context) != null;
    final full = homeSurface == HomeSurface.composer;
    final surf =
        homeSurface != null || floatingRail || PlushEdgeScope.isHomeOf(context)
        ? SummerSurfPalette.maybeOf(context)
        : null;
    final white = AppSkinTheme.warmWhiteOf(context) && !opaque;
    final rail = white && floatingRail && !full;
    final palette = WinterHomePalette.of(context);
    final matte = homeMaterial
        ? (full ? palette.composer : palette.rail)
        : Color.lerp(c.bgGround, tint, full ? .83 : .58)!;
    final surface = DecoratedBox(
      decoration: ShapeDecoration(
        color: fringe || rail || surf != null
            ? null
            : tint.withValues(
                alpha: opaque || (white && full)
                    ? 1
                    : opacity ?? (dark ? .88 : .92),
              ),
        gradient: surf != null
            ? surf.film(composer: full)
            : rail
            ? WhiteLightSurfaces.rail
            : !fringe
            ? null
            : homeMaterial
            ? _winterFaceGradient(dark: dark, full: full, palette: palette)
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(matte, c.labelPrimary, full ? .045 : .033)!,
                  matte,
                  Color.lerp(matte, c.bgGround, .17)!,
                ],
                stops: const [0, .66, 1],
              ),
        shape: outline,
      ),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(
          shape: outline.copyWith(
            side: fringe || surf != null
                ? BorderSide.none
                : white
                ? (rail
                      ? WhiteLightSurfaces.railOutline
                      : WhiteLightSurfaces.composerOutline)
                : BorderSide(
                    color: opaque
                        ? c.labelSecondary
                        : Colors.white.withValues(alpha: dark ? .13 : .9),
                    width: opaque ? 1 : .8,
                  ),
          ),
        ),
        child: CustomPaint(
          painter: surf != null
              ? SurfFoamPainter(dark: dark, outline: outline, composer: full)
              : !fringe
              ? null
              : !homeMaterial
              ? QuickAssistFeltFacePainter(
                  c.labelSecondary,
                  full: full,
                  outline: outline,
                )
              : reference == null
              ? null
              : FeltFacePainter(
                  reference.face,
                  dark: dark,
                  composer: full,
                  outline: outline,
                ),
          child: Material(
            type: MaterialType.transparency,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
    final clipped = DecoratedBox(
      decoration: ShapeDecoration(
        shape: outline,
        shadows: surf != null
            ? surf.shadows
            : fringe && homeMaterial
            ? _winterShadows(dark: dark, full: full, palette: palette)
            : rail
            ? WhiteLightSurfaces.railShadows
            : white && full
            ? WhiteLightSurfaces.composerShadows
            : elevated && !opaque
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .2 : .055),
                  blurRadius: 22,
                  offset: const Offset(0, 8),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .08 : .025),
                  blurRadius: 2,
                  offset: const Offset(0, 1),
                ),
              ]
            : const [],
      ),
      child: ClipRSuperellipse(
        borderRadius: corners,
        // Switching accessibility modes must keep the editor and its draft mounted.
        child: BackdropFilter(
          enabled: !fringe && !opaque && !(white && full) && blur != 0,
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: radius >= 999
              ? surface
              : PlushEdge.around(
                  context,
                  radius: corners,
                  outline: outline,
                  painted: !fringe,
                  child: surface,
                ),
        ),
      ),
    );
    if (homeSurface == null) return clipped;
    return _GlassMaterialFringe(
      visible: fringe,
      exclusion: fringeExclusion,
      tone: homeMaterial
          ? palette.pile
          : Color.lerp(matte, c.labelPrimary, full ? .30 : .24)!,
      loft: homeMaterial
          ? (dark ? (full ? 15.5 : 9.5) : (full ? 14.2 : 9))
          : (full ? 9.6 : 5.4),
      texture: full ? reference?.edge : reference?.rail,
      outline: outline,
      corners: corners,
      child: clipped,
    );
  }
}

/// Observes the existing toolbar/composer pointer path. It neither registers
/// a recognizer nor adds an accessibility action or additional hit area.
class _GlassMaterialFringe extends StatefulWidget {
  const _GlassMaterialFringe({
    required this.visible,
    required this.exclusion,
    required this.tone,
    required this.loft,
    required this.texture,
    required this.outline,
    required this.corners,
    required this.child,
  });

  final bool visible;
  final GlobalKey? exclusion;
  final Color tone;
  final double loft;
  final ui.Image? texture;
  final ShapeBorder outline;
  final BorderRadius corners;
  final Widget child;

  @override
  State<_GlassMaterialFringe> createState() => _GlassMaterialFringeState();
}

class _GlassMaterialFringeState extends State<_GlassMaterialFringe> {
  int? _pointer;
  Offset? _contact;
  int _serial = 0;

  void _release(PointerEvent event) {
    // A long press replaces the composer with the recording overlay. The
    // original hit-test path still receives the final up or cancel event.
    if (mounted && event.pointer == _pointer) setState(() => _pointer = null);
  }

  @override
  void didUpdateWidget(covariant _GlassMaterialFringe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.visible) _pointer = null;
  }

  @override
  Widget build(BuildContext context) {
    final listen = widget.visible && !MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: !listen
          ? null
          : (event) {
              if (_pointer != null) return;
              final region = widget.exclusion?.currentContext
                  ?.findRenderObject();
              if (region is RenderBox &&
                  region.hasSize &&
                  region.size.contains(region.globalToLocal(event.position))) {
                return;
              }
              setState(() {
                _pointer = event.pointer;
                _contact = event.localPosition;
                _serial++;
              });
            },
      onPointerUp: listen ? _release : null,
      onPointerCancel: listen ? _release : null,
      child: PlushEdge.around(
        context,
        radius: widget.corners,
        outline: widget.outline,
        placement: PlushPlacement.outside,
        materialInk: widget.tone,
        materialLoft: widget.loft,
        materialTexture: widget.texture,
        painted: widget.visible,
        interaction: PlushInteraction(
          pressed: _pointer != null,
          pressSerial: _serial,
          contact: _contact,
        ),
        child: widget.child,
      ),
    );
  }
}

/// A circular floating action with a minimum 44-point target.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.size = 44,
    this.iconSize = 22,
    this.color,
    this.elevated = true,
    this.opacity,
    this.blur = 12,
    this.floatingRail = false,
    this.homeSurface,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final double size;
  final double iconSize;
  final Color? color;
  final bool elevated;
  final bool floatingRail;
  final double? opacity;
  final double blur;
  final HomeSurface? homeSurface;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: GlassSurface(
      radius: 999,
      floatingRail: floatingRail,
      homeSurface: homeSurface,
      elevated: elevated,
      opacity: opacity,
      blur: blur,
      child: AppPressable(
        semanticLabel: label,
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: SizedBox.square(
          dimension: math.max(44, size),
          child: Icon(
            icon,
            size: iconSize,
            color: color ?? AppColors.of(context).labelPrimary,
          ),
        ),
      ),
    ),
  );
}
