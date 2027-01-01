import 'dart:ui';

/// Stable fixture values, independent of the current presentation theme.
/// Category and report snapshots must preserve the same stored colors.
abstract final class SeedPalette {
  static const brandValue = 0xFF1783FF;
  static const redValue = 0xFFFF3849;
  static const orangeValue = 0xFFFF9500;
  static const cyanValue = 0xFF32ADE6;
  static const greenValue = 0xFF16C456;
  static const pinkValue = 0xFFFF375F;
  static const purpleValue = 0xFF985FFB;

  static const brand = Color(brandValue);
  static const red = Color(redValue);
  static const orange = Color(orangeValue);
  static const cyan = Color(cyanValue);
  static const green = Color(greenValue);
  static const pink = Color(pinkValue);
  static const purple = Color(purpleValue);
}
