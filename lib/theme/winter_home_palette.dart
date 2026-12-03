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
  });

  static WinterHomePalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  final Color center, left, today, titlebar, rail, composer, pile, hairline;
  final Color warmMarker, secondary, bubble, bubbleLine, selected, modelCard;

  static const light = WinterHomePalette(
    center: Color(0xFFFBF6F2),
    left: Color(0xFFF7F2EB),
    today: Color(0xFFFAF6F2),
    titlebar: Color(0xFFFDFBFA),
    rail: Color(0xFFFBF8F6),
    composer: Color(0xFFF4EAE0),
    pile: Color(0xFFFFF8EF),
    hairline: Color(0xFFEAE2DA),
    warmMarker: Color(0xFFB9A087),
    secondary: Color(0xFF6C6259),
    bubble: Color(0xFFF2E8DD),
    bubbleLine: Color(0xFFDDD0C3),
    selected: Color(0xFFF0E5DA),
    modelCard: Color(0xFFF0E9E2),
  );

  static const dark = WinterHomePalette(
    center: Color(0xFF19191C),
    left: Color(0xFF222224),
    today: Color(0xFF2A2A2C),
    titlebar: Color(0xFF212122),
    rail: Color(0xFF272625),
    composer: Color(0xFF2E2D2D),
    pile: Color(0xFF625E59),
    hairline: Color(0xFF383839),
    warmMarker: Color(0xFF918375),
    secondary: Color(0xFFD0CBC4),
    bubble: Color(0xFF2C2C2D),
    bubbleLine: Color(0xFF4B4947),
    selected: Color(0xFF4B4540),
    modelCard: Color(0xFF312F2E),
  );
}
