import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/widgets/plush_edge.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_skin_theme.dart';
import '../view_models/speech_capture_controller.dart';
import 'voice_input_surface.dart';

String voiceControlLabel(
  AppLocalizations copy,
  SpeechPhase? phase, {
  bool keyboardEntry = false,
}) => switch (phase) {
  SpeechPhase.requesting || SpeechPhase.starting => copy.preparingMicrophone,
  SpeechPhase.recording => copy.recording,
  SpeechPhase.finalizing => copy.transcribingAudio,
  SpeechPhase.pending => copy.voiceReadyToSend,
  SpeechPhase.submitting => copy.sendingVoiceInput,
  _ => keyboardEntry ? copy.typeAMessage : copy.holdToTalk,
};

/// Touch holds and keyboard Space share release/cancel semantics. Screen readers
/// use an explicit toggle because their gestures don't expose a held pointer.
class ChatVoiceControl extends StatefulWidget {
  const ChatVoiceControl({
    super.key,
    required this.enabled,
    this.keyboardEntry = false,
    required this.phase,
    required this.onStart,
    required this.onMove,
    required this.onEnd,
    required this.onCancel,
    required this.onTap,
    required this.onAccessibleActivate,
    required this.child,
  });
  final bool enabled, keyboardEntry;
  final SpeechPhase? phase;
  final VoidCallback onStart, onEnd, onCancel, onTap;
  final VoidCallback? onAccessibleActivate;
  final void Function(Offset origin, Offset delta) onMove;
  final Widget child;

  @override
  State<ChatVoiceControl> createState() => _ChatVoiceControlState();
}

class _ChatVoiceControlState extends State<ChatVoiceControl> {
  Offset _pressOrigin = Offset.zero;
  Size? _pressViewport;
  bool _keyHeld = false, _touchHeld = false;
  Offset? _contact;
  int _pressSerial = 0;
  bool _focused = false;

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (!widget.enabled || event.logicalKey != LogicalKeyboardKey.space) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent && !_keyHeld) {
      setState(() {
        _keyHeld = true;
        _contact = null;
        _pressSerial++;
      });
      widget.onStart();
    } else if (event is KeyUpEvent && _keyHeld) {
      setState(() => _keyHeld = false);
      widget.onEnd();
    }
    return KeyEventResult.handled;
  }

  bool get _canActivate =>
      widget.phase == null || widget.phase == SpeechPhase.recording;

  @override
  Widget build(BuildContext context) => Semantics(
    key: const ValueKey('voice-input'),
    button: true,
    enabled: widget.enabled && _canActivate,
    label: voiceControlLabel(
      context.strings,
      widget.phase,
      keyboardEntry: widget.keyboardEntry,
    ),
    hint: widget.phase == null
        ? (widget.keyboardEntry
              ? context.strings.tapToTypeHoldToTranscribe
              : context.strings.activateToDictateOrHoldToRecord)
        : widget.phase == SpeechPhase.recording
        ? context.strings.activateToFinishRecordingAndSendThe
        : context.strings.cancelVoiceInputOrSwitchToThe,
    onTap: widget.enabled && _canActivate
        ? (widget.keyboardEntry ? widget.onTap : widget.onAccessibleActivate)
        : null,
    onLongPress: widget.enabled && _canActivate
        ? widget.onAccessibleActivate
        : null,
    excludeSemantics: true,
    child: Focus(
      onKeyEvent: _key,
      onFocusChange: (focused) {
        final cancel = !focused && _keyHeld;
        setState(() {
          _focused = focused;
          if (cancel) _keyHeld = false;
        });
        if (cancel) widget.onCancel();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onTap : null,
        onLongPressDown: widget.enabled
            ? (details) => setState(() {
                _touchHeld = true;
                _contact = details.localPosition;
                _pressSerial++;
              })
            : null,
        onLongPressStart: widget.enabled
            ? (details) {
                _pressOrigin = details.globalPosition;
                _pressViewport = MediaQuery.sizeOf(context);
                widget.onStart();
              }
            : null,
        onLongPressMoveUpdate: widget.enabled
            ? (details) {
                final viewport = MediaQuery.sizeOf(context);
                if (_pressViewport != viewport) {
                  // The first sample after rotation belongs to a new coordinate
                  // system. Restart the drag threshold at this touch point.
                  _pressOrigin = details.globalPosition;
                  _pressViewport = viewport;
                }
                widget.onMove(
                  _pressOrigin,
                  details.globalPosition - _pressOrigin,
                );
              }
            : null,
        onLongPressEnd: widget.enabled
            ? (_) {
                setState(() => _touchHeld = false);
                widget.onEnd();
              }
            : null,
        onLongPressCancel: widget.enabled
            ? () {
                if (_touchHeld) setState(() => _touchHeld = false);
                widget.onCancel();
              }
            : null,
        child: _surface(context),
      ),
    ),
  );

  Widget _surface(BuildContext context) {
    final inset =
        !widget.keyboardEntry &&
        widget.phase == null &&
        PlushEdgeScope.referenceHomeOf(context);
    final radius = BorderRadius.circular(inset ? 20 : 14);
    final interaction = PlushInteraction(
      pressed: widget.enabled && (_keyHeld || _touchHeld),
      contact: _contact,
      pressSerial: _pressSerial,
      highlighted: _focused,
    );
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: _focused
            ? Border.all(color: AppColors.of(context).labelPrimary)
            : null,
      ),
      child: inset
          ? WinterVoiceInset(
              radius: radius,
              interaction: interaction,
              child: widget.child,
            )
          : PlushEdge.around(
              context,
              radius: radius,
              interaction: widget.enabled ? interaction : null,
              child:
                  widget.keyboardEntry ||
                      widget.phase != null ||
                      AppSkinTheme.edgeOf(context) != null
                  ? widget.child
                  : VoicePressFeedback(
                      pressed: interaction.pressed,
                      child: widget.child,
                    ),
            ),
    );
  }
}
