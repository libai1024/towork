import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../theme/app_colors.dart';
import '../view_models/speech_capture_controller.dart';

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
  bool _keyHeld = false;
  bool _focused = false;

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (!widget.enabled || event.logicalKey != LogicalKeyboardKey.space) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent && !_keyHeld) {
      _keyHeld = true;
      widget.onStart();
    } else if (event is KeyUpEvent && _keyHeld) {
      _keyHeld = false;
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
        onLongPressEnd: widget.enabled ? (_) => widget.onEnd() : null,
        onLongPressCancel: widget.enabled ? widget.onCancel : null,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: _focused
                ? Border.all(color: AppColors.of(context).labelPrimary)
                : null,
          ),
          child: widget.child,
        ),
      ),
    ),
  );
}
