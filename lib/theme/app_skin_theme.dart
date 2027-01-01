import 'package:flutter/material.dart';

import '../domain/settings/appearance_skin.dart';

/// Seasonal materials are optional. Keep the base theme for solid surfaces
/// when assistive navigation or increased contrast is enabled.
@immutable
class AppSkinTheme extends ThemeExtension<AppSkinTheme> {
  const AppSkinTheme._(this.skin, this.edgeOpacity);

  final AppearanceSkin skin;
  final double edgeOpacity;

  static const winter = AppSkinTheme._(AppearanceSkin.winterPlush, .24);
  static const summer = AppSkinTheme._(AppearanceSkin.summerSurf, 0);

  static AppSkinTheme? _active(BuildContext context) {
    if (MediaQuery.maybeHighContrastOf(context) == true ||
        MediaQuery.maybeAccessibleNavigationOf(context) == true) {
      return null;
    }
    return Theme.of(context).extension<AppSkinTheme>();
  }

  static bool warmWhiteOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light &&
      _active(context) == null;

  static bool summerOf(BuildContext context) =>
      _active(context)?.skin == AppearanceSkin.summerSurf;

  static AppSkinTheme? edgeOf(BuildContext context) {
    final theme = _active(context);
    return theme?.skin == AppearanceSkin.winterPlush ? theme : null;
  }

  @override
  AppSkinTheme copyWith({double? edgeOpacity}) =>
      AppSkinTheme._(skin, edgeOpacity ?? this.edgeOpacity);

  @override
  AppSkinTheme lerp(covariant AppSkinTheme? other, double t) {
    if (other != null && other.skin != skin) return t < .5 ? this : other;
    return copyWith(
      edgeOpacity: edgeOpacity * (1 - t) + (other?.edgeOpacity ?? 0) * t,
    );
  }
}
