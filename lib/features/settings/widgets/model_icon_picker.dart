import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ai/brand_logos.dart';
import '../../../core/ai/model_identity.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import 'settings_shared.dart';

/// The sheet only edits artwork. Dismissal returns null, automatic returns ''.
class ModelIconPicker extends StatelessWidget {
  const ModelIconPicker({
    super.key,
    required this.model,
    required this.selected,
  });

  final String model;
  final AiBrand? selected;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = context.strings;
    final auto = brandOfModel(model);
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetOptionRow(
            key: const ValueKey('model-icon-auto'),
            title: selected == null ? l.autoModelIcon : l.resetModelIcon,
            subtitle: model,
            selected: selected == null,
            leading: BrandLogo(brand: auto, size: 22),
            onTap: () => Navigator.of(context).pop(''),
          ),
          Divider(color: c.separator, height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 6.0;
              final columns =
                  ((constraints.maxWidth + gap) / (78 * math.max(1, scale)))
                      .floor()
                      .clamp(1, 4);
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final brand in AiBrand.values)
                    // Kimi Code uses the same artwork as Kimi.
                    if (brand != AiBrand.kimiCode &&
                        brand != AiBrand.compatible)
                      SizedBox(
                        width: width,
                        child: _BrandChoice(
                          brand: brand,
                          selected: selected == brand,
                        ),
                      ),
                ],
              );
            },
          ),
          Divider(color: c.separator, height: 16),
          SheetOptionRow(
            key: const ValueKey('model-icon-compatible'),
            title: l.genericModelIcon,
            leading: const BrandLogo(brand: AiBrand.compatible, size: 20),
            selected: selected == AiBrand.compatible,
            onTap: () => Navigator.of(context).pop(AiBrand.compatible.name),
          ),
        ],
      ),
    );
  }
}

class _BrandChoice extends StatelessWidget {
  const _BrandChoice({required this.brand, required this.selected});
  final AiBrand brand;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final label = brandLabel(brand);
    final radius = BorderRadius.circular(12);
    return Semantics(
      selected: selected,
      child: AppPressable(
        key: ValueKey('model-icon-${brand.name}'),
        semanticLabel: label,
        borderRadius: radius,
        onTap: () => Navigator.of(context).pop(brand.name),
        child: ExcludeSemantics(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: selected ? c.accentSoft : c.fill1,
              borderRadius: radius,
              border: Border.all(
                color: selected ? c.accent : Colors.transparent,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 3,
                    vertical: 12,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      BrandLogo(brand: brand, size: 23),
                      const SizedBox(height: 6),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: AppTextStyles.caption.copyWith(
                          color: selected ? c.accentText : c.labelPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Icon(
                      LucideIcons.check,
                      color: c.accentText,
                      size: 13,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
