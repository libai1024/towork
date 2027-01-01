import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/widgets/plush_edge.dart';
import '../theme/app_colors.dart';
import '../theme/summer_surf_palette.dart';
import '../theme/winter_home_palette.dart';

/// Installs the approved canvas tones only on the isolated home presentation.
class HomeSkinFrame extends StatefulWidget {
  const HomeSkinFrame({super.key, required this.child});

  final Widget child;

  @override
  State<HomeSkinFrame> createState() => _HomeSkinFrameState();
}

class _HomeSkinFrameState extends State<HomeSkinFrame> {
  static const _chrome = MethodChannel('towork/window-appearance');
  Brightness? _styled;

  Future<void> _updateNativeChrome(Brightness? appearance) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return;
    try {
      await _chrome.invokeMethod<void>('winterHome', appearance?.name);
    } on MissingPluginException {
      // Older hosts can still render the Flutter surface and retain chrome.
    } on PlatformException {
      // This decorative option never blocks the home or navigation.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = PlushEdgeScope.referenceHomeOf(context)
        ? Theme.of(context).brightness
        : null;
    if (next == _styled) return;
    _styled = next;
    unawaited(_updateNativeChrome(next));
  }

  @override
  void dispose() {
    if (_styled != null) unawaited(_updateNativeChrome(null));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final palette = WinterHomePalette.of(context);
    final surf = PlushEdgeScope.isHomeOf(context)
        ? SummerSurfPalette.maybeOf(context)
        : null;
    final nativeInset =
        _styled != null &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.macOS;
    return Theme(
      data: _styled == null && surf == null
          ? theme
          : theme.copyWith(
              extensions: [
                for (final value in theme.extensions.values)
                  if (value is! AppColors) value,
                surf?.homeColors(colors) ??
                    colors.copyWith(
                      bgGround: palette.center,
                      bgSecondary: palette.left,
                      separator: palette.hairline,
                    ),
              ],
            ),
      child: Column(
        children: [
          if (nativeInset)
            SizedBox(
              width: double.infinity,
              height: 8,
              child: ColoredBox(color: palette.titlebar),
            ),
          Expanded(child: widget.child),
        ],
      ),
    );
  }
}
