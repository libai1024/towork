part of 'chat_voice_feedback.dart';

/// The visible transcript follows its newest lines. The full text stays in
/// the capture state for editing and submission.
class _VoiceTranscript extends StatelessWidget {
  const _VoiceTranscript({
    required this.snapshot,
    required this.zone,
    required this.size,
  });
  final SpeechCaptureState snapshot;
  final VoiceZone zone;
  final Size size;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final white = AppSkinTheme.warmWhiteOf(context);
    final surf = SummerSurfPalette.maybeOf(context);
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
      (_, false, _) when surf != null => (
        surf.transcript.colors.first,
        text.isEmpty ? surf.secondary : surf.ink,
      ),
      (_, false, _) when white => (
        colors.bgPrimary,
        text.isEmpty ? colors.labelSecondary : colors.labelPrimary,
      ),
      (_, false, _) => (colors.brand, colors.onBrand),
      (_, true, Brightness.dark) => (palette.rail, colors.labelPrimary),
      (_, true, Brightness.light) => (
        palette.composer,
        Color.lerp(colors.labelPrimary, palette.secondary, .32)!,
      ),
    };
    final font = small ? 17.0 : 20.0;
    final bubbleRadius = BorderRadius.circular(small ? 18 : 22);
    final lineHeight = MediaQuery.textScalerOf(context).scale(font) * 1.38;

    final rim = switch (zone) {
      VoiceZone.cancel =>
        surf == null
            ? WhiteLightSurfaces.cancelBorder
            : colors.overdueForeground,
      VoiceZone.revise => surf?.wave ?? WhiteLightSurfaces.editBorder,
      VoiceZone.none => surf?.rim ?? colors.separator,
    };
    return IgnorePointer(
      child: RecordingSurface(
        radius: bubbleRadius,
        color: bubble,
        interaction: const PlushInteraction(),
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
            color: felt || (surf != null && !cancelling) ? null : bubble,
            gradient: cancelling ? null : surf?.transcript,
            borderRadius: bubbleRadius,
            border: white || surf != null || strongEdge
                ? Border.all(
                    color: strongEdge ? ink : rim,
                    width: surf != null && zone == VoiceZone.revise ? 1.3 : 1,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  )
                : null,
            boxShadow: surf != null
                ? surf.shadows
                : white && !strongEdge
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
          ),
        ),
      ),
    );
  }
}
