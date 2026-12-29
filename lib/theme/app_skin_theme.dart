import 'package:flutter/material.dart';

/// Optional contour texture only: it cannot modify colors or geometry.
@immutable
class AppSkinTheme extends ThemeExtension<AppSkinTheme> {
  const AppSkinTheme({required this.edgeOpacity});

  final double edgeOpacity;

  static const winter = AppSkinTheme(edgeOpacity: .24);

  static bool warmWhiteOf(BuildContext context) {
    final theme = Theme.of(context);
    return theme.brightness == Brightness.light && edgeOf(context) == null;
  }

  static AppSkinTheme? edgeOf(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    if ((media?.highContrast ?? false) ||
        (media?.accessibleNavigation ?? false)) {
      return null;
    }
    return Theme.of(context).extension<AppSkinTheme>();
  }

  @override
  AppSkinTheme copyWith({double? edgeOpacity}) =>
      AppSkinTheme(edgeOpacity: edgeOpacity ?? this.edgeOpacity);

  @override
  AppSkinTheme lerp(covariant AppSkinTheme? other, double t) => AppSkinTheme(
    edgeOpacity: edgeOpacity * (1 - t) + (other?.edgeOpacity ?? 0) * t,
  );
}
