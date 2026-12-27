import 'package:flutter/material.dart';

/// Materials for the comparison build's light palette. Navigation controls
/// let the page show through. The editor and transcript are opaque paper.
abstract final class WhiteLightSurfaces {
  static const rail = LinearGradient(
    begin: Alignment(-.035, -1),
    end: Alignment(.035, 1),
    colors: [
      Color(0xAEF7F6F2),
      Color(0xD6FCFBF7),
      Color(0xEBFBFAF6),
      Color(0xFCFFFFFF),
    ],
    stops: [0, .24, .73, 1],
  );

  static const railOutline = BorderSide(color: Color(0xE6FFFFFF), width: 1.1);
  static const composerOutline = BorderSide(
    color: Color(0xFFE7E6E1),
    width: .8,
  );
  static const editBorder = Color(0xFFCE815F);
  static const cancelBorder = Color(0xFFE2C3BE);

  static const railShadows = [
    BoxShadow(color: Color(0x1B29251C), blurRadius: 26, offset: Offset(0, 7)),
    BoxShadow(color: Color(0x0329251C), blurRadius: 4, offset: Offset(0, 1.5)),
  ];
  static const composerShadows = [
    BoxShadow(color: Color(0x1429251C), blurRadius: 18, offset: Offset(0, 4)),
    BoxShadow(color: Color(0x0B29251C), blurRadius: 4, offset: Offset(0, 1.5)),
  ];
  static const transcriptShadows = [
    BoxShadow(color: Color(0x1029251C), blurRadius: 22, offset: Offset(0, 6)),
    BoxShadow(color: Color(0x0829251C), blurRadius: 3, offset: Offset(0, 1)),
  ];
}
