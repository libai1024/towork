import 'package:flutter/material.dart';

/// Optional contour texture only: it cannot modify colors or geometry.
@immutable
class AppSkinTheme extends ThemeExtension<AppSkinTheme> {
  const AppSkinTheme({required this.edgeOpacity});

  final double edgeOpacity;

  static const winter = AppSkinTheme(edgeOpacity: .24);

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
  AppSkinTheme lerp(covariant AppSkinTheme? other, double t) => other == null
      ? this
      : AppSkinTheme(
          edgeOpacity: edgeOpacity * (1 - t) + other.edgeOpacity * t,
        );
}
