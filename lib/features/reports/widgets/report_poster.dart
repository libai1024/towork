import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/exports.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/clipboard_feedback.dart';
import '../../../theme/app_spacing.dart';
import '../report_export.dart';

import '../../../domain/reports/report_documents.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_text_styles.dart';
import '../report_production.dart';
import 'report_layout.dart';

/// 报告海报（FC5 render 产物）：数字全部来自冻结快照；无总结时显示待生成提示。
/// 被 RepaintBoundary 包裹后以最高 3x 像素比导出 PNG。
class ReportPoster extends ConsumerWidget {
  const ReportPoster({super.key, required this.report});
  final ReportDocument report;

  String get _periodLabel {
    if (report.kind != ReportPeriodKind.weekly) {
      return productionPeriodLabel(report);
    }
    final (:start, :lastDay) = productionPeriodDays(report);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${strings.weeklyReportPeriodlabel(two(start.month), two(start.day))}'
        '${two(lastDay.month)}/${two(lastDay.day)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final metrics = report.metrics;
    final rate = metrics.completion.value;
    return Container(
      key: const ValueKey('report-poster'),
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: c.bgPrimary,
        borderRadius: AppRadii.brXl,
        border: Border.all(color: c.separator, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ReportPair(
            label: Text(
              _periodLabel,
              style: AppTextStyles.title3.copyWith(color: c.labelPrimary),
            ),
            value: Text(
              report.kind == ReportPeriodKind.weekly
                  ? report.timezone
                  : productionKindLabel(report),
              style: AppTextStyles.caption.copyWith(color: c.brand),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.strings.sToworkReport(metrics.nickname),
            style: AppTextStyles.footnote.copyWith(color: c.labelTertiary),
          ),
          const SizedBox(height: 16),
          ReportMetricsLayout(
            children: [
              _big(c, context.strings.complete, '${metrics.completed}'),
              _big(
                c,
                context.strings.completionRateBuildpie,
                rate == null ? '—' : '${rate.toStringAsFixed(0)}%',
              ),
              _big(c, context.strings.add, '${metrics.created}'),
              _big(c, context.strings.overdueBuild, '${metrics.overdueAtEnd}'),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            context.strings.methodThisPeriod(
              metrics.completion.label,
              metrics.completion.numerator,
              metrics.completion.denominator,
            ),
            style: AppTextStyles.caption.copyWith(color: c.labelQuaternary),
          ),
          const SizedBox(height: 14),
          if (metrics.byCategory.isNotEmpty) ...[
            Text(
              context.strings.completedByCategory,
              style: AppTextStyles.subhead,
            ),
            const SizedBox(height: 8),
            for (final category in metrics.byCategory.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ReportPair(
                  leading: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: Color(category.colorValue),
                      shape: BoxShape.circle,
                    ),
                  ),
                  label: Text(
                    category.name,
                    style: AppTextStyles.footnote.copyWith(
                      color: c.labelSecondary,
                    ),
                  ),
                  value: Text(
                    context.strings.completedAdded(
                      category.completed,
                      category.created,
                    ),
                    style: AppTextStyles.footnote.copyWith(
                      color: c.labelSecondary,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
          ],
          Text(context.strings.summaryBuild, style: AppTextStyles.subhead),
          const SizedBox(height: 6),
          Text(
            report.summary ?? context.strings.noSummaryYetOpenTheReportTo,
            style: AppTextStyles.body.copyWith(color: c.labelSecondary),
          ),
          const SizedBox(height: 16),
          Text(
            'ToWork',
            style: AppTextStyles.caption.copyWith(color: c.labelQuaternary),
          ),
        ],
      ),
    );
  }

  Widget _big(AppColors c, String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: AppTextStyles.title2.copyWith(color: c.labelPrimary),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
        ),
      ],
    );
  }
}

class ReportPosterPanel extends ConsumerStatefulWidget {
  const ReportPosterPanel({super.key, required this.report});
  final ReportDocument report;

  @override
  ConsumerState<ReportPosterPanel> createState() => _ReportPosterPanelState();
}

enum _ReportFile { png, markdown }

class _ReportPosterPanelState extends ConsumerState<ReportPosterPanel> {
  _ReportFile? _exporting;
  final GlobalKey _posterKey = GlobalKey();

  Future<void> _export(_ReportFile format) async {
    if (_exporting != null) return;
    final report = widget.report;
    final poster = format == _ReportFile.png;
    setState(() => _exporting = format);
    try {
      final route = ModalRoute.of(context);
      final receipt = await ref
          .read(fileExportProvider)
          .save(
            (directory) => poster
                ? exportReportPosterPng(_posterKey, report, directory)
                : writeReportMarkdown(
                    directory,
                    report.id,
                    reportMarkdown(report),
                  ),
            active: () =>
                mounted &&
                widget.report.id == report.id &&
                widget.report.snapshotId == report.snapshotId &&
                widget.report.updatedAt == report.updatedAt &&
                route?.isCurrent != false,
          );
      if (mounted && receipt != null) {
        final strings = context.strings;
        AppToast.show(
          context,
          message: switch ((poster, receipt.picked)) {
            (true, true) => strings.exportPosterSaved,
            (true, false) => strings.posterSaved(receipt.desktopPath!),
            (false, true) => strings.exportFileSaved,
            (false, false) => strings.exported(receipt.name),
          },
        );
      }
    } on Object {
      if (mounted) {
        AppToast.show(
          context,
          message: poster
              ? context.strings.posterExportFailedTryAgain
              : context.strings.exportFailedTryAgain,
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    return Column(
      children: [
        RepaintBoundary(
          key: _posterKey,
          child: ReportPoster(report: report),
        ),
        const SizedBox(height: AppSpacing.xs),
        OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.center,
          spacing: AppSpacing.xs,
          overflowSpacing: AppSpacing.xs,
          children: [
            AppButton(
              label: context.strings.exportPosterPng,
              maxLabelLines: null,
              icon: LucideIcons.imageDown,
              type: AppButtonType.secondary,
              enabled: _exporting != _ReportFile.markdown,
              loading: _exporting == _ReportFile.png,
              onPressed: () => _export(_ReportFile.png),
            ),
            AppButton(
              label: context.strings.exportMarkdown,
              maxLabelLines: null,
              icon: LucideIcons.fileDown,
              type: AppButtonType.secondary,
              enabled: _exporting != _ReportFile.png,
              loading: _exporting == _ReportFile.markdown,
              onPressed: () => _export(_ReportFile.markdown),
            ),
            AppButton(
              label: context.strings.copyMarkdown,
              maxLabelLines: null,
              icon: LucideIcons.clipboardCopy,
              type: AppButtonType.ghost,
              onPressed: () => copyTextWithFeedback(
                context,
                reportMarkdown(report),
                success: context.strings.markdownCopied,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
