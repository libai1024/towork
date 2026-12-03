import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/todo/daily_overview.dart';
import '../../domain/models/models.dart';
import '../../l10n/strings.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../../theme/winter_home_palette.dart';
import '../widgets/plush_edge.dart';
import '../categories/category_catalog.dart';
import '../widgets/app_pressable.dart';
import '../widgets/app_sheet.dart';

class DailyOverviewHeader extends StatelessWidget {
  const DailyOverviewHeader({
    super.key,
    required this.data,
    this.roomy = false,
    required this.roots,
    required this.categoryId,
    required this.onCategory,
    required this.onDate,
    required this.onClose,
  });
  final DailyOverview data;
  final bool roomy;
  final List<Category> roots;
  final String? categoryId;
  final ValueChanged<String?> onCategory;
  final VoidCallback onDate, onClose;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context), l = context.strings;
    final winter = PlushEdgeScope.referenceHomeOf(context);
    final categoryLabel = roots
        .where((c) => c.id == categoryId)
        .firstOrNull
        ?.name;
    final dates = Localizations.of<MaterialLocalizations>(
      context,
      MaterialLocalizations,
    )!;
    final dayLabel = data.isToday
        ? l.today
        : data.day.year == data.now.year
        ? dates.formatShortMonthDay(data.day)
        : dates.formatShortDate(data.day);
    Future<void> chooseCategory() async {
      final result = await AppSheet.show<({String? id})>(
        context,
        title: l.category,
        child: ListView.builder(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: roots.length + 1,
          itemBuilder: (sheetContext, index) {
            final category = index == 0 ? null : roots[index - 1];
            final id = category?.id, label = category?.name ?? l.allLabel;
            final selected = id == categoryId;
            return Semantics(
              selected: selected,
              child: AppPressable(
                key: ValueKey('overview-category-${id ?? 'all'}'),
                onTap: () => Navigator.of(sheetContext).pop((id: id)),
                child: Row(
                  children: [
                    Icon(
                      category == null
                          ? LucideIcons.listFilter
                          : categoryIconFor(category.iconKey),
                      size: 16,
                      color: c.labelSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        label,
                        style: AppTextStyles.body.copyWith(
                          color: c.labelPrimary,
                        ),
                      ),
                    ),
                    if (selected)
                      Icon(LucideIcons.check, size: 16, color: c.labelPrimary),
                  ],
                ),
              ),
            );
          },
        ),
      );
      if (!context.mounted || result == null || result.id == categoryId) return;
      onCategory(result.id);
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(16, winter ? 33 : 6, 4, winter ? 12 : 6),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: AppPressable(
              key: const ValueKey('overview-date'),
              semanticLabel: l.chooseDateBuild(dates.formatFullDate(data.day)),
              onTap: onDate,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          dayLabel,
                          style:
                              (roomy
                                      ? AppTextStyles.title1
                                      : AppTextStyles.title3)
                                  .copyWith(color: c.labelPrimary),
                        ),
                      ),
                      const SizedBox(width: 3),
                      Icon(
                        LucideIcons.chevronDown,
                        size: 13,
                        color: c.labelSecondary,
                      ),
                    ],
                  ),
                  if (roomy) const SizedBox(height: 4),
                  Text(
                    data.isToday
                        ? dates.formatMediumDate(data.day)
                        : DateFormat('EEEE', l.localeName).format(data.day),
                    style:
                        (roomy
                                ? AppTextStyles.controlTitle
                                : winter
                                ? AppTextStyles.footnote
                                : AppTextStyles.caption)
                            .copyWith(
                              color: winter
                                  ? WinterHomePalette.of(context).secondary
                                  : c.labelSecondary,
                            ),
                  ),
                ],
              ),
            ),
          ),
          if (roots.isNotEmpty)
            Expanded(
              flex: 2,
              child: AppPressable(
                key: const ValueKey('overview-filter'),
                semanticLabel: l.filterCategory(categoryLabel ?? l.allLabel),
                onTap: chooseCategory,
                child: Align(
                  alignment: Alignment.centerRight,
                  widthFactor: 1,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: winter ? Colors.transparent : c.fill1,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.listFilter,
                          size: 14,
                          color: c.labelSecondary,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            categoryLabel ?? l.category,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              color: categoryLabel == null
                                  ? c.labelSecondary
                                  : c.labelPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Tooltip(
            message: l.collapseDailyOverview,
            child: AppPressable(
              onTap: onClose,
              child: Icon(
                LucideIcons.chevronRight,
                size: 18,
                color: c.labelSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
