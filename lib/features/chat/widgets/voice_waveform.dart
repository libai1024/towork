import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../view_models/speech_capture_controller.dart';

bool _still(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    MediaQuery.accessibleNavigationOf(context);

/// Each new microphone sample starts in the middle. Interpolate between
/// actual readings only, so a quiet mic settles and a stopped one stays still.
class VoiceLevelWave extends StatelessWidget {
  const VoiceLevelWave({
    super.key,
    required this.color,
    this.crest,
    required this.levels,
  });
  final Color? crest;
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
                        painter: _LevelPainter(color, crest, values),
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
  const _LevelPainter(this.ink, this.crest, this.values);
  final Color? crest;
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
      final tint = crest == null ? ink : Color.lerp(ink, crest, level)!;
      pen.color = tint.withValues(alpha: weight * (.55 + .45 * level));
      canvas.drawLine(Offset(x, y - half), Offset(x, y + half), pen);
    }
  }

  @override
  bool shouldRepaint(_LevelPainter old) =>
      old.ink != ink || old.crest != crest || old.values != values;
}
