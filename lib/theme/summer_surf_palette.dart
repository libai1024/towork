import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_skin_theme.dart';

/// Pale sea glass over warm sand in daylight, moonlit water after dark.
/// Reading surfaces and the brand mark keep their normal contrast.
class SummerSurfPalette {
  const SummerSurfPalette._(this.dark);
  final bool dark;

  static const light = SummerSurfPalette._(false);
  static const night = SummerSurfPalette._(true);

  static SummerSurfPalette? maybeOf(BuildContext context) {
    if (!AppSkinTheme.summerOf(context)) return null;
    return Theme.of(context).brightness == Brightness.dark ? night : light;
  }

  Color get ground => dark ? const Color(0xFF161B1D) : const Color(0xFFF8F8F4);
  Color get sidebar => dark ? const Color(0xFF13181A) : const Color(0xFFF1F5F4);
  Color get hairline =>
      dark ? const Color(0xFF2A3639) : const Color(0xFFDAE5E4);
  Color get ink => dark ? const Color(0xFFEFF7F7) : const Color(0xFF142325);
  Color get secondary =>
      dark ? const Color(0xFFA6C0C3) : const Color(0xFF465E61);
  Color get wave => dark ? const Color(0xFF80C7CB) : const Color(0xFF24696F);
  Color get disc => dark ? const Color(0xFF2B3B40) : const Color(0xBAFFFFFF);
  Color get discEdge =>
      dark ? const Color(0xFF3C5157) : const Color(0xFFCCE2E2);
  Color get action => dark ? const Color(0xFFE8F4F4) : const Color(0xFF15282B);
  Color get onAction =>
      dark ? const Color(0xFF142528) : const Color(0xFFF7FCFC);
  Color get model => dark ? const Color(0xD9233034) : const Color(0xCCEDF6F5);
  Color get rim => dark ? const Color(0xFF3A5258) : const Color(0xFFC6E0E0);
  Color get foam => dark ? const Color(0x99C4F3F4) : Colors.white;

  AppColors homeColors(AppColors base) => base.copyWith(
    bgGround: ground,
    bgSecondary: sidebar,
    separator: hairline,
    labelPrimary: ink,
    labelSecondary: secondary,
    fill1: dark ? const Color(0xFF28383D) : const Color(0xFFDCECEB),
  );

  LinearGradient film({required bool composer}) => LinearGradient(
    begin: const Alignment(-.24, -1),
    end: const Alignment(.28, 1),
    stops: const [0, .44, .82, 1],
    colors: switch ((dark, composer)) {
      (false, false) => const [
        Color(0xD6F9FDFD),
        Color(0xC2E8F4F3),
        Color(0xBDDBEEED),
        Color(0xCCEBF0EA),
      ],
      (false, true) => const [
        Color(0xE6FAFEFE),
        Color(0xD6E7F3F2),
        Color(0xD1DAECEB),
        Color(0xE0ECEFE9),
      ],
      (true, false) => const [
        Color(0xC72A383C),
        Color(0xBD202C30),
        Color(0xC71B2528),
        Color(0xCC222D2F),
      ],
      (true, true) => const [
        Color(0xD627353A),
        Color(0xD11F2B2F),
        Color(0xD91C2629),
        Color(0xDB212C2E),
      ],
    },
  );

  List<BoxShadow> get shadows => dark
      ? const [
          BoxShadow(
            color: Color(0x52050B0C),
            blurRadius: 20,
            offset: Offset(0, 7),
          ),
          BoxShadow(
            color: Color(0x33050B0C),
            blurRadius: 5,
            offset: Offset(0, 2),
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x161E4246),
            blurRadius: 20,
            offset: Offset(0, 6),
          ),
          BoxShadow(
            color: Color(0x0C1A393D),
            blurRadius: 4,
            offset: Offset(0, 1.5),
          ),
        ];

  LinearGradient _vertical(List<Color> colors) => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: colors,
  );

  LinearGradient get bubble => _vertical(
    dark
        ? const [Color(0xFF212E32), Color(0xFF1C272B)]
        : const [Color(0xFFEDF6F5), Color(0xFFE1EEED)],
  );
  LinearGradient get transcript => _vertical(
    dark
        ? const [Color(0xFF233136), Color(0xFF1E2A2E)]
        : const [Color(0xFFFAFEFE), Color(0xFFF1F9F9)],
  );
  LinearGradient get veil => _vertical(
    dark
        ? const [Color(0xFF151A1C), Color(0xFF182124), Color(0xFF1C282C)]
        : const [Color(0xFFF8F8F4), Color(0xFFEDF5F4), Color(0xFFE1F0F0)],
  );
  LinearGradient get base => _vertical(
    dark
        ? const [Color(0xFF2C3E43), Color(0xFF213035), Color(0xFF1A262A)]
        : const [Color(0xFFF8FEFE), Color(0xFFDCF0F0), Color(0xFFCAE5E6)],
  );
  LinearGradient get wing => _vertical(
    dark
        ? const [Color(0xFF243236), Color(0xFF1D282C)]
        : const [Color(0xFFEBF4F3), Color(0xFFDFECEB)],
  );
  LinearGradient get revise => _vertical(
    dark
        ? const [Color(0xFF92D4D8), Color(0xFF7AC1C6)]
        : const [Color(0xFF23656C), Color(0xFF1B5359)],
  );
}
