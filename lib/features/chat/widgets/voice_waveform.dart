import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../theme/app_colors.dart';
import '../view_models/speech_capture_controller.dart';

bool _still(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    MediaQuery.accessibleNavigationOf(context);

/// A single outward glint on entering voice mode. A pointer touching the
/// prompt never restarts it. The label takes priority on narrow screens.
class VoicePromptWave extends StatelessWidget {
  const VoicePromptWave({super.key, required this.color, required this.label});

  final Color color;
  final Widget label;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.of(context).accentText;
    final still = _still(context);
    return LayoutBuilder(
      builder: (context, constraints) => TweenAnimationBuilder<double>(
        duration: still ? Duration.zero : const Duration(milliseconds: 580),
        tween: Tween(begin: still ? 1.0 : 0.0, end: 1.0),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: constraints.maxWidth),
          child: label,
        ),
        builder: (context, phase, text) {
          Widget strokes(bool left) => Expanded(
            child: Align(
              heightFactor: 1,
              alignment: left ? Alignment.centerRight : Alignment.centerLeft,
              child: CustomPaint(
                size: const Size(36, 20),
                painter: _PromptPainter(color, accent, left, still ? 1 : phase),
              ),
            ),
          );
          return Row(
            textDirection: TextDirection.ltr,
            children: [strokes(true), text!, strokes(false)],
          );
        },
      ),
    );
  }
}

class _PromptPainter extends CustomPainter {
  const _PromptPainter(this.ink, this.accent, this.left, this.phase);
  final Color ink, accent;
  final bool left;
  final double phase;
  static const _heights = [4.0, 9.0, 13.0, 7.0, 4.0, 2.0, 1.0];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 19) return;
    final pen = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    for (var i = 0; i < _heights.length; i++) {
      final d = 10 + i * 3.9;
      if (d > size.width - 1) break;
      final x = left ? size.width - d : d;
      final crest = math.max(0.0, 1 - (phase * 10 - 2 - i).abs() / 2);
      final half = _heights[i] * .5 + crest * 1.8;
      pen.color = Color.lerp(
        ink,
        accent,
        crest,
      )!.withValues(alpha: .78 - .09 * i + .18 * crest);
      canvas.drawLine(Offset(x, y - half), Offset(x, y + half), pen);
    }
  }

  @override
  bool shouldRepaint(_PromptPainter old) =>
      old.phase != phase ||
      old.left != left ||
      old.ink != ink ||
      old.accent != accent;
}

/// Each new microphone sample starts in the middle. Interpolate between
/// actual readings only, so a quiet mic settles and a stopped one stays still.
class VoiceLevelWave extends StatelessWidget {
  const VoiceLevelWave({super.key, required this.color, required this.levels});
  final Color color;
  final SpeechMeter levels;

  @override
  Widget build(BuildContext context) {
    final mic = Icon(LucideIcons.mic, size: 17, color: color);
    return ExcludeSemantics(
      child: SizedBox(
        width: 80,
        height: 26,
        child: _still(context)
            ? mic
            : RepaintBoundary(
                child: ListenableBuilder(
                  listenable: levels,
                  builder: (context, _) {
                    final samples = levels.samples;
                    if (samples.isEmpty) return mic;
                    return TweenAnimationBuilder<List<double>>(
                      duration: const Duration(milliseconds: 90),
                      curve: Curves.easeOutCubic,
                      tween: _SampleTween(samples),
                      builder: (context, values, _) => CustomPaint(
                        key: const ValueKey('voice-level-wave'),
                        painter: _LevelPainter(color, values),
                      ),
                    );
                  },
                ),
              ),
      ),
    );
  }
}

class _SampleTween extends Tween<List<double>> {
  _SampleTween(List<double> samples) : super(begin: const [], end: samples);

  @override
  List<double> lerp(double t) {
    final from = begin!, to = end!;
    final offset = to.length - from.length;
    return List.generate(
      to.length,
      (i) => lerpDouble(i < offset ? 0.0 : from[i - offset], to[i], t)!,
    );
  }
}

class _LevelPainter extends CustomPainter {
  const _LevelPainter(this.ink, this.values);
  final Color ink;
  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    for (int i = -8; i <= 8; i++) {
      final index = values.length - 1 - i.abs();
      final level = index < 0 ? 0.0 : values[index].clamp(0.0, 1.0);
      final weight = 1 - i.abs() / 12;
      final half = .3 + level * math.max(0.0, y - 2) * weight;
      final x = size.width * (.5 + i / 18);
      pen.color = ink.withValues(alpha: weight * (.55 + .45 * level));
      canvas.drawLine(Offset(x, y - half), Offset(x, y + half), pen);
    }
  }

  @override
  bool shouldRepaint(_LevelPainter old) =>
      old.ink != ink || old.values != values;
}
