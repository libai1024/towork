import 'package:towork/l10n/strings.dart';

import 'dart:math' as math;
import 'dart:ui' as ui show Gradient;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/plush_edge.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/white_light_surfaces.dart';
import '../../../theme/app_text_styles.dart';
import '../../../theme/winter_home_palette.dart';
import '../view_models/speech_capture_controller.dart';
import 'chat_voice_control.dart';
import 'voice_gesture_geometry.dart';
import 'winter_recording.dart';

export 'voice_gesture_geometry.dart' show VoiceZone, voiceZoneAt;

part 'voice_transcript.dart';

class VoiceRecordingPanel extends StatelessWidget {
  const VoiceRecordingPanel({
    super.key,
    required this.snapshot,
    required this.levels,
    required this.zone,
    required this.targets,
    required this.holding,
    required this.onActivate,
    required this.onCancel,
    required this.onEdit,
  });

  final SpeechCaptureState snapshot;
  final SpeechMeter levels;
  final VoiceZone zone;
  final GlobalKey targets;
  final bool holding;
  final VoidCallback onActivate;
  final VoidCallback? onCancel, onEdit;

  String _caption(AppLocalizations copy) => switch (snapshot.phase) {
    SpeechPhase.requesting || SpeechPhase.starting => copy.preparingToRecord,
    SpeechPhase.submitting => copy.sending,
    _ when holding => switch (zone) {
      VoiceZone.cancel => copy.releaseToCancel,
      VoiceZone.revise => copy.releaseToEdit,
      VoiceZone.none
          when snapshot.phase == SpeechPhase.finalizing ||
              snapshot.phase == SpeechPhase.pending =>
        copy.recordingStoppedReleaseToSend,
      VoiceZone.none => copy.releaseToSend,
    },
    SpeechPhase.finalizing => copy.transcribing,
    SpeechPhase.pending => copy.sendingShortly,
    _ => copy.endRecording,
  };

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final cancelling = zone == VoiceZone.cancel;
    final outline =
        MediaQuery.highContrastOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final white = colors.whitePreview;
    final editing = white && zone == VoiceZone.revise;
    final cueInk = cancelling
        ? colors.overdueForeground
        : editing
        ? colors.accentText
        : colors.labelSecondary;
    final felt = PlushEdgeScope.referenceHomeOf(context);
    final palette = WinterHomePalette.of(context);
    final veil = Color.lerp(
      colors.bgGround,
      colors.fill2,
      .38,
    )!.withValues(alpha: .91);
    final listening = snapshot.phase == SpeechPhase.recording;
    final submitting = snapshot.phase == SpeechPhase.submitting;
    final canFinish = listening && !holding;
    final copy = context.strings;
    Widget voiceAction(Widget child) => Semantics(
      key: const ValueKey('voice-input'),
      container: true,
      excludeSemantics: true,
      button: true,
      enabled: canFinish,
      liveRegion:
          snapshot.phase == SpeechPhase.finalizing ||
          snapshot.phase == SpeechPhase.pending,
      label: voiceControlLabel(copy, snapshot.phase),
      hint: submitting
          ? null
          : holding
          ? _caption(copy)
          : listening
          ? copy.activateToFinishRecordingAndSendThe
          : copy.cancelVoiceInputOrSwitchToThe,
      onTap: canFinish ? onActivate : null,
      onLongPress: canFinish ? onActivate : null,
      child: child,
    );
    final base = (felt || white) && listening
        ? Align(
            alignment: const Alignment(0, -.26),
            child: _Wave(
              color: cancelling || editing ? cueInk : colors.labelPrimary,
              levels: levels,
            ),
          )
        : const SizedBox.expand();
    return Material(
      key: const ValueKey('voice-live-panel'),
      type: MaterialType.transparency,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final geometry = VoiceGestureGeometry(size);
          final limit = geometry.transcriptLimit;
          final compact = size.height < 240;
          final small = size.height < 550;
          final gap = math.min(
            limit,
            compact
                ? 4.0
                : small
                ? 8.0
                : 11.0,
          );
          return Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: context.strings.voiceInput,
            child: GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onTapUp: (event) {
                if (holding) return;
                final point = event.localPosition;
                switch (geometry.hit(point)) {
                  case VoiceZone.cancel:
                    onCancel?.call();
                  case VoiceZone.revise:
                    onEdit?.call();
                  case VoiceZone.none:
                    if (listening && geometry.base.contains(point)) {
                      onActivate();
                    }
                }
              },
              child: Stack(
                key: targets,
                fit: StackFit.expand,
                children: [
                  if (felt)
                    WinterRecordingBackdrop(geometry: geometry, zone: zone)
                  else ...[
                    ColoredBox(color: white ? colors.bgGround : veil),
                    CustomPaint(painter: _VoiceArcPainter(zone, colors)),
                  ],
                  if (outline)
                    IgnorePointer(
                      child: CustomPaint(
                        key: const ValueKey('voice-action-outlines'),
                        painter: _VoiceOutlinePainter(colors.labelSecondary),
                      ),
                    ),
                  CustomSingleChildLayout(
                    delegate: VoiceTranscriptPosition(limit),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: _VoiceTranscript(
                            snapshot: snapshot,
                            levels: levels,
                            zone: zone,
                            holding: holding,
                            size: size,
                          ),
                        ),
                        SizedBox(height: gap),
                        ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: limit - gap),
                          child: canFinish
                              ? voiceAction(
                                  _FinishRecording(
                                    onTap: onActivate,
                                    surface: felt
                                        ? palette.composer
                                        : colors.bgPrimary,
                                  ),
                                )
                              : Text(
                                  _caption(copy),
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  key: const ValueKey('voice-inline-status'),
                                  style: AppTextStyles.footnote.copyWith(
                                    color: cueInk,
                                    fontSize: small ? 13 : 14,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                  for (final left in [true, if (!submitting) false])
                    Positioned(
                      left: geometry.labelX(left) - size.width * .16,
                      top: geometry.actionTop,
                      width: size.width * .32,
                      height: VoiceGestureGeometry.actionHeight,
                      child: _WingLabel(
                        geometry: geometry,
                        left: left,
                        submitting: submitting,
                        // Keep a usable action focused when Finish disappears.
                        autofocus: left
                            ? submitting
                            : !holding &&
                                  (snapshot.phase == SpeechPhase.finalizing ||
                                      snapshot.phase == SpeechPhase.pending),
                        selected: left
                            ? zone == VoiceZone.cancel
                            : zone == VoiceZone.revise,
                        action: left ? onCancel : onEdit,
                      ),
                    ),
                  Positioned(
                    top: geometry.crest,
                    bottom: 0,
                    left: size.width * .28,
                    right: size.width * .28,
                    child: canFinish ? base : voiceAction(base),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _FinishRecording extends StatelessWidget {
  const _FinishRecording({required this.onTap, required this.surface});
  final VoidCallback onTap;
  final Color surface;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final radius = BorderRadius.circular(24);
    return AppPressable(
      key: const ValueKey('voice-inline-status'),
      onTap: onTap,
      borderRadius: radius,
      plushPlacement: null,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          color: surface,
          border: Border.all(color: colors.separator),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.labelPrimary,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: const SizedBox.square(dimension: 11),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  context.strings.endRecording,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.footnote.copyWith(
                    color: colors.labelPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WingLabel extends StatelessWidget {
  const _WingLabel({
    required this.geometry,
    required this.left,
    required this.submitting,
    required this.autofocus,
    required this.selected,
    required this.action,
  });
  final VoiceGestureGeometry geometry;
  final bool left, selected, submitting, autofocus;
  final VoidCallback? action;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final label = submitting
        ? context.strings.stopGenerating
        : left
        ? context.strings.cancelVoiceInput
        : context.strings.editTranscript;
    final content = Center(
      child: Transform.rotate(
        angle: left ? -geometry.labelAngle : geometry.labelAngle,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: geometry.labelHeight,
            maxWidth: geometry.size.width * .3,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              submitting
                  ? context.strings.stop
                  : left
                  ? context.strings.cancel
                  : context.strings.edit,
              key: left ? null : const ValueKey('switch-to-keyboard'),
              maxLines: 1,
              softWrap: false,
              style: AppTextStyles.body.copyWith(
                height: 1.2,
                color: selected ? colors.onBrand : colors.labelSecondary,
                fontSize: 15,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
    return Semantics(
      key: ValueKey(left ? 'voice-target-cancel' : 'voice-target-revise'),
      container: true,
      excludeSemantics: true,
      label: label,
      selected: selected,
      button: action != null,
      onTap: action,
      child: action == null
          ? content
          : Tooltip(
              message: left ? label : context.strings.switchToKeyboard,
              excludeFromSemantics: true,
              child: AppPressable(
                onTap: action,
                autofocus: autofocus,
                borderRadius: BorderRadius.circular(24),
                plushPlacement: null,
                child: content,
              ),
            ),
    );
  }
}

class _VoiceOutlinePainter extends CustomPainter {
  const _VoiceOutlinePainter(this.ink);
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final g = VoiceGestureGeometry(size);
    final pen = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas
      ..drawPath(g.wing(true), pen)
      ..drawPath(g.wing(false), pen)
      ..drawPath(g.base, pen);
  }

  @override
  bool shouldRepaint(_VoiceOutlinePainter old) => old.ink != ink;
}

class _VoiceArcPainter extends CustomPainter {
  const _VoiceArcPainter(this.zone, this.colors);
  final AppColors colors;
  final VoiceZone zone;

  @override
  void paint(Canvas canvas, Size size) {
    final g = VoiceGestureGeometry(size);
    final paint = Paint();
    for (final left in [true, false]) {
      final active = zone == (left ? VoiceZone.cancel : VoiceZone.revise);
      final revise = colors.whitePreview ? colors.accentText : colors.brand;
      paint.color = active
          ? (left ? colors.overdueForeground : revise)
          : (colors.whitePreview ? colors.fill1 : colors.fill2);
      canvas.drawPath(g.wing(left), paint);
    }
    paint.color = colors.bgPrimary;
    paint.shader = ui.Gradient.linear(
      Offset(0, g.crest),
      Offset(0, size.height),
      [colors.separator, colors.bgSecondary, colors.bgPrimary],
      const [0, .025, 1],
    );
    canvas.drawPath(g.base, paint);
  }

  @override
  bool shouldRepaint(_VoiceArcPainter old) =>
      old.zone != zone || old.colors != colors;
}

class _Wave extends StatelessWidget {
  const _Wave({required this.color, required this.levels});
  final Color color;
  final SpeechMeter levels;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: SizedBox(
        width: 39,
        height: 22,
        child: AnimatedBuilder(
          animation: levels,
          builder: (context, _) {
            final samples = levels.samples;
            if (reduceMotion || samples.isEmpty) {
              return Icon(LucideIcons.mic, size: 17, color: color);
            }
            final bars = [...List.filled(9 - samples.length, 0.0), ...samples];
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final level in bars)
                  Container(
                    width: 2.5,
                    height: 3 + 18 * level,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
