part of 'chat_voice_feedback.dart';

/// The visible transcript follows its newest lines. The full text stays in
/// the capture state for editing and submission.
class _VoiceTranscript extends StatelessWidget {
  const _VoiceTranscript({
    required this.snapshot,
    required this.levels,
    required this.zone,
    required this.holding,
    required this.size,
  });
  final SpeechCaptureState snapshot;
  final SpeechMeter levels;
  final VoiceZone zone;
  final bool holding;
  final Size size;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final white = colors.whitePreview;
    final cancelling = zone == VoiceZone.cancel;
    final listening = snapshot.phase == SpeechPhase.recording;
    final small = size.height < 550;
    final compact = size.height < 240;
    final strongEdge =
        MediaQuery.highContrastOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final text = snapshot.text.trim();
    final felt = PlushEdgeScope.referenceHomeOf(context);
    final palette = WinterHomePalette.of(context);
    final (bubble, ink) = switch ((
      cancelling,
      felt,
      Theme.of(context).brightness,
    )) {
      (true, _, _) => (colors.overdueSurface, colors.overdueForeground),
      (_, false, _) when white => (
        colors.bgPrimary,
        text.isEmpty ? colors.labelSecondary : colors.labelPrimary,
      ),
      (_, false, _) => (colors.brand, colors.onBrand),
      (_, true, Brightness.dark) => (palette.rail, colors.labelPrimary),
      // Shade the same oatmeal as the composer and use its voice prompt ink.
      (_, true, Brightness.light) => (
        Color.lerp(palette.composer, palette.warmMarker, .25)!,
        Color.lerp(colors.labelPrimary, palette.secondary, .4)!,
      ),
    };
    final font = small ? 17.0 : 20.0;
    final bubbleRadius = BorderRadius.circular(small ? 18 : 22);
    final lineHeight = MediaQuery.textScalerOf(context).scale(font) * 1.38;

    final rim = switch (zone) {
      VoiceZone.cancel => WhiteLightSurfaces.cancelBorder,
      VoiceZone.revise => WhiteLightSurfaces.editBorder,
      VoiceZone.none => colors.separator,
    };
    return IgnorePointer(
      child: RecordingSurface(
        radius: bubbleRadius,
        color: bubble,
        interaction: PlushInteraction(pressed: holding),
        child: Container(
          constraints: BoxConstraints(
            maxWidth: math.min(size.width * .78, 460),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: small ? 17 : 23,
            vertical: compact
                ? 5
                : small
                ? 10
                : 14,
          ),
          decoration: BoxDecoration(
            color: felt ? null : bubble,
            borderRadius: bubbleRadius,
            border: white
                ? Border.all(
                    color: strongEdge ? ink : rim,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  )
                : null,
            boxShadow: white && !strongEdge
                ? WhiteLightSurfaces.transcriptShadows
                : null,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: math.min(
                lineHeight * (small ? 2 : 4),
                size.height * .28,
              ),
            ),
            child: SingleChildScrollView(
              reverse: true,
              physics: const NeverScrollableScrollPhysics(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!felt && !white && text.isEmpty && listening) ...[
                    _Wave(color: ink, levels: levels),
                    const SizedBox(width: 7),
                  ],
                  Flexible(
                    child: Text(
                      text.isEmpty
                          ? (listening
                                ? context.strings.listening
                                : context.strings.voiceInput)
                          : text,
                      key: const ValueKey('voice-live-text'),
                      style: AppTextStyles.chatInput.copyWith(
                        color: ink,
                        fontSize: font,
                        height: 1.38,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
