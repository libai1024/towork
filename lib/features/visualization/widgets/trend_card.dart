import 'package:towork/l10n/strings.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/models/models.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_text_styles.dart';
import '../viz_stats.dart';
import 'viz_card.dart';

/// D4 创建 vs 完成趋势（05 文档 §3.5）：brand 实线 = 创建，green = 完成，
/// 近 4/8/12 周可切，底部环比结论行；数据跨度 <2 周时降级为文字摘要。
class TrendCard extends StatefulWidget {
  const TrendCard({super.key, required this.todos, required this.now});

  /// 已按全局过滤条过滤后的 Todo。
  final List<Todo> todos;
  final DateTime now;

  @override
  State<TrendCard> createState() => _TrendCardState();
}

class _TrendCardState extends State<TrendCard> {
  int _weeks = 8;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final trend = WeeklyTrend.from(widget.todos, _weeks, now: widget.now);

    return VizCard(
      title: context.strings.createdVsCompleted,
      trailing: VizMiniSegmented<int>(
        options: const [4, 8, 12],
        selected: _weeks,
        labelOf: (w) => context.strings.weeks(w),
        shortLabelOf: (w) => context.strings.localeName == 'en'
            ? '${w}w'
            : context.strings.weeks(w).replaceAll(' ', ''),
        semanticLabel: context.strings.changePeriod,
        onChanged: (w) {
          HapticFeedback.lightImpact();
          setState(() => _weeks = w);
        },
      ),
      child: trend.spanDays < 14
          ? _buildDegraded(c, trend.points.last)
          : _buildChart(c, trend),
    );
  }

  Widget _buildDegraded(AppColors c, WeekPoint thisWeek) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: Column(
          children: [
            Text(
              context.strings.trendsAppearAfterTwoWeeksOfActivity,
              style: AppTextStyles.body.copyWith(color: c.labelTertiary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              context.strings.thisWeekCreatedCompleted(
                thisWeek.created,
                thisWeek.completed,
              ),
              style: AppTextStyles.body.copyWith(color: c.labelSecondary),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChart(AppColors c, WeeklyTrend trend) {
    final points = trend.points;
    var peak = 0;
    for (final p in points) {
      if (p.created > peak) peak = p.created;
      if (p.completed > peak) peak = p.completed;
    }
    final maxY = peak == 0 ? 4.0 : peak.toDouble();
    final yInterval = (maxY / 2).ceilToDouble();

    final l = context.strings;
    final rate = trend.rate;
    final difference = switch (trend.changePoints) {
      null => l.trendNoPrevious,
      0 => l.trendUnchanged,
      final n when n < 0 => l.trendDecrease(-n),
      final n => l.trendIncrease(n),
    };
    final caption = AppTextStyles.caption.copyWith(color: c.labelSecondary);
    Size measure(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: caption),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
      )..layout();
      final size = painter.size;
      painter.dispose();
      return size;
    }

    final weekLabel = measure('W88');
    final yWidth = measure('8' * maxY.round().toString().length).width + 10;
    final bottom = weekLabel.height.ceilToDouble() + 8;
    final reduce = MediaQuery.disableAnimationsOf(context);

    return Column(
      children: [
        SizedBox(height: weekLabel.height / 2),
        Semantics(
          container: true,
          label: [
            for (int i = 0; i < points.length; i++) _tooltipText(points, i),
          ].join('\n'),
          excludeSemantics: true,
          child: SizedBox(
            height: 158 + bottom,
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: (points.length - 1).toDouble(),
                minY: 0,
                maxY: maxY,
                borderData: FlBorderData(show: false),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: yInterval,
                  getDrawingHorizontalLine: (value) => FlLine(
                    color: c.separator,
                    strokeWidth: 0.5,
                    dashArray: [4, 4],
                  ),
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: yWidth,
                      interval: yInterval,
                      getTitlesWidget: (value, meta) => Text(
                        '${value.round()}',
                        style: AppTextStyles.caption.copyWith(
                          color: c.labelQuaternary,
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: bottom,
                      interval: 1,
                      getTitlesWidget: (value, meta) {
                        final i = value.round();
                        if (value != i.toDouble() ||
                            i < 0 ||
                            i >= points.length) {
                          return const SizedBox.shrink();
                        }
                        final step = meta.parentAxisSize / (points.length - 1);
                        if (step <= 0) return const SizedBox.shrink();
                        final stride = ((weekLabel.width + 8) / step).ceil();
                        final margin = 1.5 * weekLabel.width + 2;
                        if (i > 0 &&
                            i < points.length - 1 &&
                            (i % stride != 0 ||
                                i * step < margin ||
                                (points.length - 1 - i) * step < margin)) {
                          return const SizedBox.shrink();
                        }
                        return SideTitleWidget(
                          axisSide: meta.axisSide,
                          space: 6,
                          fitInside: SideTitleFitInsideData.fromTitleMeta(
                            meta,
                            distanceFromEdge: 0,
                          ),
                          child: Text(
                            'W${points[i].weekNumber}',
                            style: caption,
                            maxLines: 1,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => c.bgTertiary,
                    tooltipBorder: BorderSide(color: c.separator, width: 0.5),
                    tooltipRoundedRadius: AppRadii.md,
                    tooltipPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    getTooltipItems: (spots) => [
                      for (var i = 0; i < spots.length; i++)
                        i == 0
                            ? LineTooltipItem(
                                _tooltipText(points, spots.first.x.round()),
                                AppTextStyles.footnote.copyWith(
                                  color: c.labelPrimary,
                                ),
                              )
                            : null,
                    ],
                  ),
                ),
                lineBarsData: [
                  _line(c, [for (final p in points) p.created], c.brand),
                  _line(c, [
                    for (final p in points) p.completed,
                  ], c.labelSecondary),
                ],
              ),
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 300),
              curve: Curves.easeOut,
            ),
          ),
        ),
        const SizedBox(height: 8),
        // 线图例
        Wrap(
          alignment: WrapAlignment.center,
          runSpacing: 6,
          spacing: 16,
          children: [
            _lineLegend(c, c.brand, context.strings.create),
            _lineLegend(c, c.labelSecondary, context.strings.complete),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l.lastWeeksCreatedCompleted(
                  _weeks,
                  trend.current.created,
                  trend.current.completed,
                ),
                style: caption,
              ),
              const SizedBox(height: 4),
              if (rate.value case final value?) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    Text(
                      l.trendCompletion(
                        value.round(),
                        rate.numerator,
                        rate.denominator,
                      ),
                      style: caption.copyWith(
                        color: c.labelPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(difference, style: caption),
                  ],
                ),
                const SizedBox(height: 4),
                Text(l.trendCompletionBasis, style: caption),
              ] else
                Text(l.trendNoRate, style: caption),
              if (trend.unknownCancellations > 0)
                Text(
                  l.reportMissingHistory(trend.unknownCancellations),
                  style: caption,
                ),
            ],
          ),
        ),
      ],
    );
  }

  String _tooltipText(List<WeekPoint> points, int index) {
    if (index < 0 || index >= points.length) return '';
    final p = points[index];
    return context.strings.weekCreatedCompleted(
      p.weekNumber,
      p.created,
      p.completed,
    );
  }

  Widget _lineLegend(AppColors c, Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 2,
          decoration: BoxDecoration(
            color: color,
            borderRadius: AppRadii.brFull,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
        ),
      ],
    );
  }

  LineChartBarData _line(AppColors c, List<int> ys, Color color) {
    return LineChartBarData(
      spots: [
        for (var i = 0; i < ys.length; i++)
          FlSpot(i.toDouble(), ys[i].toDouble()),
      ],
      isCurved: true,
      preventCurveOverShooting: true,
      color: color,
      barWidth: 2,
      dotData: FlDotData(
        show: true,
        getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
          radius: 3,
          color: color,
          strokeWidth: 0,
          strokeColor: color,
        ),
      ),
      belowBarData: BarAreaData(show: false),
    );
  }
}
