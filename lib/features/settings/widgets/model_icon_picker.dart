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
class ModelIconPicker extends StatefulWidget {
  const ModelIconPicker({
    super.key,
    required this.model,
    required this.selected,
  });

  final String model;
  final AiBrand? selected;

  @override
  State<ModelIconPicker> createState() => _ModelIconPickerState();
}

class _ModelIconPickerState extends State<ModelIconPicker> {
  final _current = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.selected == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _current.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = context.strings;
    final auto = brandOfModel(widget.model);
    // Both choices use the same artwork. Show one check even for a legacy ID.
    final selected = widget.selected == AiBrand.kimiCode
        ? AiBrand.kimi
        : widget.selected;
    final scale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(12) / 12,
    );
    final automatic = SheetOptionRow(
      singleChoice: true,
      key: const ValueKey('model-icon-auto'),
      title: selected == null ? l.autoModelIcon : l.resetModelIcon,
      subtitle: widget.model,
      subtitleMaxLines: 1,
      selected: selected == null,
      leading: Semantics(
        label: auto == AiBrand.compatible
            ? l.genericModelIcon
            : brandLabel(auto),
        child: BrandLogo(brand: auto, size: 22),
      ),
      onTap: () => Navigator.of(context).pop(''),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Keep reset in reach on long lists. In short landscape windows
          // the header scrolls too so no option loses its tap target.
          final pinned =
              constraints.maxHeight >= 160 * scale &&
              constraints.maxWidth >= 120 * scale;
          const gap = 6.0;
          final columns = ((constraints.maxWidth + gap) / (78 * scale))
              .floor()
              .clamp(1, 4);
          final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
          final options = SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!pinned) ...[
                  automatic,
                  Divider(color: c.separator, height: 16),
                ],
                Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final brand in AiBrand.values)
                      if (brand != AiBrand.kimiCode &&
                          brand != AiBrand.compatible)
                        SizedBox(
                          key: selected == brand ? _current : null,
                          width: width,
                          child: _BrandChoice(
                            brand: brand,
                            selected: selected == brand,
                          ),
                        ),
                  ],
                ),
                Divider(color: c.separator, height: 16),
                KeyedSubtree(
                  key: selected == AiBrand.compatible ? _current : null,
                  child: SheetOptionRow(
                    singleChoice: true,
                    key: const ValueKey('model-icon-compatible'),
                    title: l.genericModelIcon,
                    leading: const BrandLogo(
                      brand: AiBrand.compatible,
                      size: 20,
                    ),
                    selected: selected == AiBrand.compatible,
                    onTap: () =>
                        Navigator.of(context).pop(AiBrand.compatible.name),
                  ),
                ),
              ],
            ),
          );
          if (!pinned) return options;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              automatic,
              Divider(color: c.separator, height: 16),
              Flexible(child: options),
            ],
          );
        },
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
      inMutuallyExclusiveGroup: true,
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
