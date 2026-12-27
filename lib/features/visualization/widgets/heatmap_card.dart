import 'dart:math' as math;

import 'package:flutter/material.dart' hide DataRow;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/providers.dart';
import '../../../app/routes.dart';
import '../../../app/workspace_clock.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../domain/models/models.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import '../viz_stats.dart';
import 'viz_card.dart';
import 'viz_day_sheet.dart';

part 'heatmap_painter.dart';
part 'heatmap_details.dart';

/// 近 52 周的活动记录。横滑查看日期，点选格子或按日列表查看明细。
class HeatmapCard extends ConsumerStatefulWidget {
  const HeatmapCard({super.key, required this.todos, required this.dataRows});

  /// 已按全局过滤条过滤后的 Todo。
  final List<Todo> todos;
  final List<DataRow> dataRows;

  @override
  ConsumerState<HeatmapCard> createState() => _HeatmapCardState();
}

class _HeatmapCardState extends ConsumerState<HeatmapCard> {
  HeatMetric _metric = HeatMetric.completed;

  Future<void> _chooseDay(HeatmapWindow window) async {
    final day = await AppSheet.show<DateTime>(
      context,
      title: context.strings.activityByDay,
      child: _ActivityList(window: window),
    );
    if (!mounted || day == null || ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    await _openDetail(window, day);
  }

  Future<void> _openDetail(HeatmapWindow window, DateTime date) async {
    final title = MaterialLocalizations.of(context).formatMediumDate(date);
    if (window.metric == HeatMetric.dataRows) {
      final row = await AppSheet.show<DataRow>(
        context,
        child: _DataRowsSheet(
          title: title,
          ids: {
            for (final entry in widget.dataRows)
              if (window.includes(entry.createdAt, date)) entry.id,
          },
        ),
      );
      if (!mounted || row == null || ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      context.push(AppRoutes.dataRow(row.tableId, row.id));
      return;
    }
    final visible = {for (final todo in widget.todos) todo.id};
    await AppSheet.show<void>(
      context,
      child: VizDaySheet(
        title: title,
        filter: (t) =>
            visible.contains(t.id) &&
            window.includes(window.metric.todoTime(t), date),
      ),
    );
  }

  void _openMetricSheet() {
    final c = AppColors.of(context);
    AppSheet.show<HeatMetric>(
      context,
      title: context.strings.metric,
      child: Builder(
        builder: (sheet) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final m in HeatMetric.values)
                Semantics(
                  selected: m == _metric,
                  child: AppPressable(
                    onTap: () => Navigator.of(sheet).pop(m),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  m.label,
                                  style: AppTextStyles.body.copyWith(
                                    color: c.labelPrimary,
                                  ),
                                ),
                                Text(
                                  context.strings.scale(
                                    m.thresholdLabels.join(' / '),
                                  ),
                                  style: AppTextStyles.caption.copyWith(
                                    color: c.labelSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (m == _metric)
                            Icon(LucideIcons.check, size: 18, color: c.brand),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ).then((metric) {
      if (!mounted || metric == null || metric == _metric) return;
      setState(() {
        _metric = metric;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final window = HeatmapWindow(
      now: ref.watch(workspaceClockProvider).now,
      metric: _metric,
      todos: widget.todos,
      dataRows: widget.dataRows,
    );
    final total = window.total;
    final activeDays = window.activity.length;
    final unit = _metric.unitFor(total);
    final summary = Text(
      context.strings.yearBuild(total, unit),
      style: AppTextStyles.caption.copyWith(
        color: total == 0 ? c.labelSecondary : c.brand,
      ),
    );

    return VizCard(
      title: context.strings.activity,
      hint: activeDays < 7 ? context.strings.daysRecorded(activeDays) : null,
      trailing: AppPressable(
        onTap: _openMetricSheet,
        behavior: HitTestBehavior.translucent,
        semanticLabel: context.strings.changeMetricCurrently(_metric.label),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                context.strings.method(
                  _metric == HeatMetric.dataRows
                      ? context.strings.data
                      : (_metric == HeatMetric.completed
                            ? context.strings.complete
                            : context.strings.add),
                ),
                style: AppTextStyles.footnote.copyWith(color: c.brand),
              ),
            ),
            Icon(LucideIcons.chevronDown, size: 16, color: c.brand),
          ],
        ),
      ),
      child: Column(
        children: [
          Semantics(
            label: context.strings.activityHeatmapForPastYear(
              _metric.label,
              total,
              unit,
            ),
            excludeSemantics: true,
            child: _HeatmapGrid(
              window: window,
              onSelect: (date) => _openDetail(window, date),
            ),
          ),
          const SizedBox(height: 10),
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.start,
            spacing: 12,
            overflowSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      context.strings.less,
                      style: AppTextStyles.caption.copyWith(
                        color: c.labelTertiary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Semantics(
                    label: context.strings.scale(
                      _metric.thresholdLabels.join('，'),
                    ),
                    child: Row(
                      children: [
                        for (var level = 0; level < 5; level++)
                          Container(
                            width: 10,
                            height: 10,
                            margin: const EdgeInsets.only(right: 3),
                            decoration: BoxDecoration(
                              color: _levelColor(c, level),
                              borderRadius: BorderRadius.circular(AppRadii.xs),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 3),
                  Flexible(
                    child: Text(
                      context.strings.moreBuild,
                      style: AppTextStyles.caption.copyWith(
                        color: c.labelTertiary,
                      ),
                    ),
                  ),
                ],
              ),
              if (total == 0)
                summary
              else
                AppPressable(
                  semanticLabel: context.strings.activityByDay,
                  onTap: () => _chooseDay(window),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: summary),
                      const SizedBox(width: 3),
                      Icon(LucideIcons.chevronRight, size: 15, color: c.brand),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
