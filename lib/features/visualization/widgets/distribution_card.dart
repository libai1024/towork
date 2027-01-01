import 'package:towork/l10n/strings.dart';

import '../../../app/category_color.dart';
import '../../../app/routes.dart';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import '../viz_stats.dart';
import 'viz_card.dart';

/// D3 分类分布（05 文档 §3.4）：环形图 ⇄ 柱状图切换，
/// 配色 = 分类色；图例行点击 = 过滤条单选该分类。
class DistributionCard extends StatefulWidget {
  const DistributionCard({
    super.key,
    required this.slices,
    required this.onIsolate,
  });

  /// 近 90 天按一级分类聚合的结果（已按全局过滤条过滤、数量降序）。
  final List<CategorySlice> slices;

  /// 图例行点击：单选该一级分类（null = 未分类，不可过滤）。
  final ValueChanged<String?> onIsolate;

  @override
  State<DistributionCard> createState() => _DistributionCardState();
}

class _DistributionCardState extends State<DistributionCard> {
  var _mode = _ChartMode.pie;
  int? _touchedIndex;

  int get _total => widget.slices.fold(0, (sum, s) => sum + s.total);
  int get _done => widget.slices.fold(0, (sum, s) => sum + s.done);

  Color _sliceColor(AppColors c, CategorySlice s) => s.category == null
      ? c.labelSecondary
      : c.categoryAccent(s.category!.color);

  String _sliceName(CategorySlice s) =>
      s.category?.name ?? context.strings.uncategorized;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);

    final largest = widget.slices.fold(
      0,
      (max, item) => item.total > max ? item.total : max,
    );
    return VizCard(
      title: context.strings.byCategory,
      trailing: VizMiniSegmented<_ChartMode>(
        options: _ChartMode.values,
        selected: _mode,
        labelOf: (m) => m == _ChartMode.pie
            ? context.strings.pieChart
            : context.strings.barChart,
        iconOf: (m) =>
            m == _ChartMode.pie ? LucideIcons.chartPie : LucideIcons.chartBar,
        semanticLabel: context.strings.switchChart,
        onChanged: (m) {
          HapticFeedback.lightImpact();
          setState(() {
            _mode = m;
            _touchedIndex = null;
          });
        },
      ),
      // 勾选范围内 Todo < 3 件时不画图（05 文档 §6.2）
      child: _total < 3
          ? _buildDegraded(c)
          : AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              child: Column(
                key: ValueKey(_mode),
                children: [
                  if (_mode == _ChartMode.pie) ...[
                    _buildPie(c),
                    const SizedBox(height: 12),
                  ],
                  for (final slice in widget.slices)
                    _legendRow(c, slice, largest),
                ],
              ),
            ),
    );
  }

  Widget _legendRow(AppColors c, CategorySlice slice, int largest) {
    final percent = (slice.rate * 100).round();
    return AppPressable(
      onTap: slice.rootId == null
          ? null
          : () {
              HapticFeedback.lightImpact();
              widget.onIsolate(slice.rootId);
            },
      semanticLabel: context.strings.itemsComplete(
        _sliceName(slice),
        slice.total,
        percent,
      ),
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: _sliceColor(c, slice),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OverflowBar(
                      alignment: MainAxisAlignment.spaceBetween,
                      overflowAlignment: OverflowBarAlignment.start,
                      spacing: 8,
                      overflowSpacing: 2,
                      children: [
                        Text(
                          _sliceName(slice),
                          style: AppTextStyles.body.copyWith(
                            color: c.labelPrimary,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          context.strings.itemsCompleteBuildpie(
                            slice.total,
                            percent,
                          ),
                          style: AppTextStyles.footnote.copyWith(
                            color: c.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                    if (_mode == _ChartMode.bar) ...[
                      const SizedBox(height: 6),
                      _categoryBar(c, slice, largest),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDegraded(AppColors c) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: Column(
          children: [
            Text(
              context.strings.addCategoriesToYourTasksToSee,
              style: AppTextStyles.body.copyWith(color: c.labelTertiary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            AppButton(
              label: context.strings.organizeCategories,
              type: AppButtonType.ghost,
              onPressed: () => context.push(AppRoutes.categories),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPie(AppColors c) {
    final touched =
        _touchedIndex != null && _touchedIndex! < widget.slices.length
        ? widget.slices[_touchedIndex!]
        : null;
    final centerNumber = touched != null
        ? '${touched.total}'
        : '${(_done / _total * 100).round()}%';
    final centerLabel = touched != null
        ? context.strings.completeBuildpie(
            _sliceName(touched),
            (touched.rate * 100).round(),
          )
        : context.strings.completionRateBuildpie;

    return Column(
      children: [
        SizedBox(
          height: 176,
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                PieChartData(
                  sectionsSpace: 2,
                  centerSpaceRadius: 56,
                  startDegreeOffset: -90,
                  pieTouchData: PieTouchData(
                    touchCallback: (event, response) {
                      if (event is! FlTapUpEvent) return;
                      final index =
                          response?.touchedSection?.touchedSectionIndex;
                      if (index == null || index < 0) return;
                      HapticFeedback.lightImpact();
                      setState(() {
                        _touchedIndex = _touchedIndex == index ? null : index;
                      });
                    },
                  ),
                  sections: [
                    for (var i = 0; i < widget.slices.length; i++)
                      PieChartSectionData(
                        value: widget.slices[i].total.toDouble(),
                        color: _sliceColor(c, widget.slices[i]),
                        radius: _touchedIndex == i ? 30 : 24,
                        showTitle: false,
                      ),
                  ],
                ),
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOut,
              ),
              IgnorePointer(
                child: SizedBox(
                  width: 98,
                  height: 86,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      centerNumber,
                      style: AppTextStyles.title1.copyWith(
                        color: c.labelPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          centerLabel,
          textAlign: TextAlign.center,
          style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
        ),
      ],
    );
  }

  /// The full bar encodes volume. Its solid portion encodes completion.
  /// Keep each name next to its bar even on a phone with a large font.
  Widget _categoryBar(AppColors c, CategorySlice slice, int largest) {
    final color = _sliceColor(c, slice);
    return FractionallySizedBox(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: slice.total / largest,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: ColoredBox(
          color: Color.lerp(c.bgPrimary, color, .32)!,
          child: SizedBox(
            height: 14,
            child: FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: slice.rate,
              child: ColoredBox(color: color),
            ),
          ),
        ),
      ),
    );
  }
}

enum _ChartMode { pie, bar }
