import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../l10n/strings.dart';
import '../../../core/widgets/voice_prompt_wave.dart';

/// A short tap explains the gesture in place. Do not move the composer or
/// reduce the preferred font size to fit a longer translation.
class VoicePrompt extends StatefulWidget {
  const VoicePrompt({super.key, required this.mobile});
  final bool mobile;

  @override
  State<VoicePrompt> createState() => VoicePromptState();
}

class VoicePromptState extends State<VoicePrompt> {
  Timer? _help;
  VoidCallback? _dismiss;

  TextStyle get _hintStyle =>
      voicePromptStyle(context, widget.mobile).copyWith(fontSize: 13.5);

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
          child: VoicePromptWave(
            color: voicePromptInk(context),
            label: Text(
              context.strings.holdToTalk,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: voicePromptStyle(context, widget.mobile),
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
