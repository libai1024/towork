import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/plush_edge.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_spacing.dart';

/// Provide feedback during the long-press threshold. Only the content is
/// scaled, so the hit area, gesture origin and composer layout never move.
class VoicePressFeedback extends StatelessWidget {
  const VoicePressFeedback({
    super.key,
    required this.pressed,
    required this.child,
  });

  final bool pressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final ink = AppColors.of(context).labelPrimary;
    final opacity = MediaQuery.highContrastOf(context)
        ? .14
        : Theme.of(context).brightness == Brightness.dark
        ? .10
        : .065;
    return TweenAnimationBuilder<double>(
      duration: reduce
          ? Duration.zero
          : pressed
          ? AppMotion.press
          : AppMotion.exit,
      curve: Curves.easeOutCubic,
      tween: Tween(end: pressed ? 1.0 : 0.0),
      builder: (_, depth, content) => DecoratedBox(
        key: const ValueKey('voice-press-shade'),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: ink.withValues(alpha: opacity * depth),
        ),
        child: Transform.scale(
          transformHitTests: false,
          scale: reduce ? 1 : 1 - .022 * depth,
          child: content,
        ),
      ),
      child: child,
    );
  }
}

/// A short tap explains the gesture in place. Do not move the composer or
/// reduce the preferred font size to fit a longer translation.
class VoicePrompt extends StatefulWidget {
  const VoicePrompt({super.key, required this.mobile, required this.quick});
  final bool mobile, quick;

  @override
  State<VoicePrompt> createState() => VoicePromptState();
}

class VoicePromptState extends State<VoicePrompt> {
  Timer? _help;
  VoidCallback? _dismiss;

  TextStyle get _hintStyle =>
      winterVoicePrompt(context, widget.mobile).copyWith(fontSize: 13.5);

  void explain() {
    final hint = context.strings.holdToRecordReleaseToSend;
    final size = context.size!;
    final measure = TextPainter(
      text: TextSpan(text: hint, style: _hintStyle),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      locale: Localizations.localeOf(context),
      maxLines: 2,
    )..layout(maxWidth: size.width);
    final fits = !measure.didExceedMaxLines && measure.height <= size.height;
    measure.dispose();
    _dismiss?.call();
    _help?.cancel();
    if (!fits) {
      _dismiss = AppToast.showCentered(context, hint);
      if (_help != null) setState(() => _help = null);
      return;
    }
    setState(() {
      _help = Timer(const Duration(milliseconds: 2400), () {
        if (mounted) setState(() => _help = null);
      });
    });
  }

  @override
  void dispose() {
    _help?.cancel();
    _dismiss?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Visibility(
          visible: _help == null,
          maintainState: true,
          maintainAnimation: true,
          maintainSize: true,
          child: Center(
            heightFactor: 1,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  widget.quick ? LucideIcons.mic : LucideIcons.audioLines,
                  size: 18,
                  color: winterVoiceInk(context),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    context.strings.holdToTalk,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: winterVoicePrompt(context, widget.mobile),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_help != null)
          Positioned.fill(
            child: Center(
              child: Text(
                context.strings.holdToRecordReleaseToSend,
                style: _hintStyle,
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }
}

/// The hold area is pressed into the composer's continuous felt grain. It has
/// no opaque fill, separate fringe, drop shadow or pointer handling.
class WinterVoiceInset extends StatelessWidget {
  const WinterVoiceInset({
    super.key,
    required this.radius,
    required this.interaction,
    required this.child,
  });

  final BorderRadius radius;
  final PlushInteraction interaction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: interaction.pressure),
      duration: reduced
          ? Duration.zero
          : Duration(milliseconds: interaction.pressed ? 90 : 185),
      curve: Curves.easeOutCubic,
      builder: (_, pressure, content) => CustomPaint(
        painter: _InsetPainter(
          radius,
          dark,
          pressure,
          reduced ? null : interaction.contact,
        ),
        child: content,
      ),
      child: child,
    );
  }
}

class _InsetPainter extends CustomPainter {
  const _InsetPainter(this.radius, this.dark, this.pressure, this.contact);

  final BorderRadius radius;
  final bool dark;
  final double pressure;
  final Offset? contact;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final bounds = Offset.zero & size;
    final outline = RoundedSuperellipseBorder(borderRadius: radius)
        .getOuterPath(bounds);
    final shade = dark ? Colors.black : const Color(0xFF815C39);
    final light = dark ? const Color(0xFFF4DDC6) : Colors.white;
    canvas.save();
    canvas.clipPath(outline);
    canvas.drawColor(
      shade.withValues(alpha: (dark ? .20 : .065) + pressure * .05),
      BlendMode.srcOver,
    );

    // Light falls into the upper seam and grazes the lower lip. Only the
    // blurred inner half of each edge is visible inside the control.
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(bounds.inflate(16))
      ..addPath(outline, Offset.zero);
    void rim(double y, double blur, Color color) {
      canvas.drawPath(
        outside.shift(Offset(0, y)),
        Paint()
          ..color = color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
      );
    }

    rim(1.2 + pressure, 2.1, shade.withValues(alpha: dark ? .56 : .21));
    rim(-1, 1.25, light.withValues(alpha: dark ? .12 : .55));
    if (pressure > 0 && contact != null) {
      canvas.drawCircle(
        contact!,
        75,
        Paint()
          ..shader = RadialGradient(
            colors: [
              shade.withValues(alpha: pressure * (dark ? .42 : .16)),
              shade.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: contact!, radius: 75)),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InsetPainter old) =>
      old.radius != radius ||
      old.dark != dark ||
      old.pressure != pressure ||
      old.contact != contact;
}
