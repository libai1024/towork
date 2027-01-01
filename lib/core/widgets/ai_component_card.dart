import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';

/// Compact surface shared by interactive assistant content.
class AiComponentCard extends StatelessWidget {
  const AiComponentCard({
    super.key,
    required this.child,
    this.borderWidth = .5,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
  });

  final Widget child;
  final double borderWidth;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: c.bgPrimary,
        border: Border.all(
          color: MediaQuery.highContrastOf(context)
              ? c.labelSecondary
              : c.separator,
          width: MediaQuery.highContrastOf(context) ? 1 : borderWidth,
        ),
        borderRadius: BorderRadius.circular(AppRadii.panel),
      ),
      child: child,
    );
  }
}
