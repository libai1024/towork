import 'package:flutter/material.dart';

/// Matched opaque substrates for the two Winter home design references. These
/// roles do not change the standard theme or any page outside the home route.
class WinterHomePalette {
  const WinterHomePalette({
    required this.center,
    required this.left,
    required this.today,
    required this.titlebar,
    required this.rail,
    required this.composer,
    required this.pile,
    required this.hairline,
    required this.warmMarker,
    required this.secondary,
    required this.bubble,
    required this.bubbleLine,
    required this.selected,
    required this.modelCard,
    required this.searchBar,
  });

  static WinterHomePalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  final Color center, left, today, titlebar, rail, composer, pile, hairline;
  final Color warmMarker, secondary, bubble, bubbleLine, selected, modelCard;
  final Color searchBar;

  /// Keep the Quick Ask sheet and the recording overlay on the same cloth.
  LinearGradient get recordingBackground => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [left, center, left],
    stops: const [0, .43, 1],
  );

  static const light = WinterHomePalette(
    center: Color(0xFFFAF9F5),
    left: Color(0xFFF6F5F1),
    today: Color(0xFFFAF9F5),
    titlebar: Color(0xFFFEFDFB),
    rail: Color(0xFFFEFDFB),
    composer: Color(0xFFFCFBF8),
    pile: Color(0xFFFFFFFF),
    hairline: Color(0xFFE8E6E1),
    warmMarker: Color(0xFFABA497),
    secondary: Color(0xFF65625C),
    bubble: Color(0xFFF5F4F0),
    bubbleLine: Color(0xFFE6E4DE),
    selected: Color(0xFFEFEEE9),
    modelCard: Color(0xFFF2F1ED),
    searchBar: Color(0xFFFCFBF8),
  );

  static const dark = WinterHomePalette(
    center: Color(0xFF161618),
    left: Color(0xFF1F1E20),
    today: Color(0xFF262628),
    titlebar: Color(0xFF202021),
    rail: Color(0xFF252424),
    composer: Color(0xFF272626),
    pile: Color(0xFF645E58),
    hairline: Color(0xFF333234),
    warmMarker: Color(0xFF83786D),
    secondary: Color(0xFFC6C0B8),
    bubble: Color(0xFF262526),
    bubbleLine: Color(0xFF4A4643),
    selected: Color(0xFF4B443E),
    modelCard: Color(0xFF32302F),
    searchBar: Color(0xFF333234),
  );
}
