import 'package:flutter/material.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_text_styles.dart';
import '../../../core/widgets/app_pressable.dart';

/// 图表卡片容器。
class VizCard extends StatelessWidget {
  const VizCard({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.hint,
  });

  final String title;
  final Widget child;

  /// 卡头右侧局部控制（口径切换 / 图形切换 / 周期分段）。
  final Widget? trailing;

  /// 降级轻提示（footnote labelTertiary），插在卡头与图表之间。
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Semantics(
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: c.bgPrimary,
          borderRadius: AppRadii.brPanel,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.start,
              spacing: 10,
              overflowSpacing: 4,
              children: [
                Text(
                  title,
                  style: AppTextStyles.subhead.copyWith(
                    color: c.labelPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                ?trailing,
              ],
            ),
            if (hint != null) ...[
              const SizedBox(height: 6),
              Text(
                hint!,
                style: AppTextStyles.footnote.copyWith(color: c.labelTertiary),
              ),
            ],
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// 卡头分段保留 44 点热区，视觉胶囊仍保持紧凑。
class VizMiniSegmented<T> extends StatelessWidget {
  const VizMiniSegmented({
    super.key,
    required this.options,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.iconOf,
    this.shortLabelOf,
    this.semanticLabel,
  });

  final List<T> options;
  final T selected;
  final String Function(T option) labelOf;
  final String Function(T option)? shortLabelOf;
  final IconData? Function(T option)? iconOf;
  final ValueChanged<T> onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final style = AppTextStyles.footnote.copyWith(
      fontWeight: FontWeight.w500,
      height: 1.1,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final limit = (box.maxWidth - 4) / options.length;
        double optionWidth(String Function(T) label) {
          var width = 44.0;
          if (iconOf == null) {
            for (final item in options) {
              final painter = TextPainter(
                text: TextSpan(text: label(item), style: style),
                textScaler: MediaQuery.textScalerOf(context),
                textDirection: Directionality.of(context),
              )..layout();
              final needed = painter.width.ceilToDouble() + 16;
              if (needed > width) width = needed;
              painter.dispose();
            }
          }
          return width;
        }

        final width = optionWidth(labelOf);
        final compact = width > limit ? shortLabelOf : null;
        final itemWidth = compact == null ? width : optionWidth(compact);
        return Semantics(
          container: true,
          label: semanticLabel,
          child: Container(
            width: itemWidth * options.length + 4,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: c.fill1,
              borderRadius: AppRadii.brXl,
            ),
            child: Row(
              children: [
                for (final option in options)
                  Expanded(
                    child: Semantics(
                      selected: option == selected,
                      child: AppPressable(
                        onTap: () => onChanged(option),
                        semanticLabel: labelOf(option),
                        child: ExcludeSemantics(
                          child: AnimatedContainer(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 160),
                            constraints: const BoxConstraints(minHeight: 44),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: option == selected
                                  ? (dark ? c.fill3 : c.bgPrimary)
                                  : null,
                              borderRadius: AppRadii.brXl,
                              border: option == selected
                                  ? Border.all(color: c.separator, width: 0.5)
                                  : null,
                            ),
                            alignment: Alignment.center,
                            child: iconOf != null
                                ? Icon(
                                    iconOf!(option),
                                    size: 16,
                                    color: option == selected
                                        ? c.labelPrimary
                                        : c.labelSecondary,
                                  )
                                : Text(
                                    (compact ?? labelOf)(option),
                                    textAlign: TextAlign.center,
                                    style: style.copyWith(
                                      color: option == selected
                                          ? c.labelPrimary
                                          : c.labelSecondary,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
