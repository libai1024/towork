import 'dart:ui' show Size;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

const desktopBreakpoint = 900.0;

/// Wide phones still need mobile navigation in landscape. The keyboard
/// changes viewInsets, not the window class or the active Navigator.
bool usesDesktopWorkspace(Size size) {
  if (size.width < desktopBreakpoint) return false;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => size.shortestSide >= 600,
    _ => true,
  };
}
