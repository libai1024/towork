import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/exports.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/clipboard_feedback.dart';
import '../../../domain/reports/report_documents.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import '../report_export.dart';
import 'report_layout.dart';

/// 报告海报（FC5 render 产物）：与 Markdown / PDF 共用 [StructuredReportView]，
/// 展示同一修订的周期、版本、状态、统计与原文，并清晰区分过期总结。
class ReportPoster extends ConsumerWidget {
  const ReportPoster({super.key, required this.report});
  final ReportDocument report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final l10n = context.strings;
    final view = StructuredReportView.from(report);
    final statusBadge = '${view.periodStateText}  ${view.revisionLabel}';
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
              view.posterPeriodLabel,
              style: AppTextStyles.title3.copyWith(color: c.labelPrimary),
            ),
            value: Text(
              report.kind == ReportPeriodKind.weekly
                  ? view.timezone
                  : view.kindLabel,
              style: AppTextStyles.caption.copyWith(color: c.brand),
            ),
          ),
          if (report.kind != ReportPeriodKind.weekly)
            Text(
              view.timezone,
              style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
            ),
          const SizedBox(height: 6),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xxs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _badge(c, text: statusBadge, emphasized: false),
              if (view.summaryStale)
                _badge(c, text: l10n.reportSummaryStale, emphasized: true),
              if (view.nickname.trim().isNotEmpty)
                Text(
                  view.nickname,
                  style: AppTextStyles.footnote.copyWith(
                    color: c.labelTertiary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          ReportMetricsLayout(
            children: [
              _big(c, l10n.complete, '${view.completed}'),
              _big(c, view.rateTitle, view.rateRoundedLabel),
              _big(c, l10n.add, '${view.created}'),
              _big(c, view.carryTitle, '${view.carried}'),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            view.rateValue == null
                ? view.rateBasis
                : l10n.methodThisPeriod(
                    view.rateBasis,
                    view.rateNumerator,
                    view.rateDenominator,
                  ),
            style: AppTextStyles.caption.copyWith(color: c.labelQuaternary),
          ),
          const SizedBox(height: 14),
          if (view.routines.isNotEmpty) ...[
            Text(l10n.reportMonthlyRoutines, style: AppTextStyles.subhead),
            const SizedBox(height: 8),
            for (final item in view.routines.take(4))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ReportPair(
                  label: Text(
                    item.title,
                    style: AppTextStyles.footnote.copyWith(
                      color: c.labelSecondary,
                    ),
                  ),
                  value: Text(
                    '${item.completed}/${item.total}',
                    style: AppTextStyles.footnote.copyWith(
                      color: c.labelSecondary,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
          ],
          if (view.weeks.isNotEmpty) ...[
            Text(l10n.reportWeekBreakdown, style: AppTextStyles.subhead),
            const SizedBox(height: 8),
            for (final week in view.weeks.take(6))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ReportPair(
                  label: Text(
                    week.label,
                    style: AppTextStyles.footnote.copyWith(
                      color: c.labelSecondary,
                    ),
                  ),
                  value: Text(
                    l10n.reportWeekFigures(week.created, week.completed),
                    style: AppTextStyles.footnote.copyWith(
                      color: c.labelSecondary,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
          ],
          if (view.categories.isNotEmpty) ...[
            Text(l10n.completedByCategory, style: AppTextStyles.subhead),
            const SizedBox(height: 8),
            for (final category in view.categories.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ReportPair(
                  leading: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: c.categoryAccent(Color(category.colorValue)),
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
                    l10n.completedAdded(category.completed, category.created),
                    style: AppTextStyles.footnote.copyWith(
                      color: c.labelSecondary,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
          ],
          if (view.carryItems.isNotEmpty) ...[
            Text(
              '${l10n.reportCarryList} (${view.carryItems.length})',
              style: AppTextStyles.subhead,
            ),
            const SizedBox(height: 6),
            for (final item in view.carryItems.take(4))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  item.title,
                  style: AppTextStyles.footnote.copyWith(
                    color: c.labelSecondary,
                  ),
                ),
              ),
            const SizedBox(height: 8),
          ],
          Text(l10n.summaryBuild, style: AppTextStyles.subhead),
          const SizedBox(height: 6),
          if (view.summaryStale) ...[
            Container(
              key: const ValueKey('report-poster-stale-summary'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: AppRadii.brSm,
              ),
              child: Text(
                l10n.reportSummaryOutdatedNote,
                style: AppTextStyles.caption.copyWith(color: c.accentText),
              ),
            ),
            const SizedBox(height: 6),
          ],
          Text(
            view.summary ??
                (view.summaryFailed
                    ? l10n.summaryFailedSnapshotRetained
                    : l10n.reportSummaryEmpty),
            style: AppTextStyles.body.copyWith(color: c.labelSecondary),
          ),
        ],
      ),
    );
  }

  Widget _badge(AppColors c, {required String text, required bool emphasized}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: emphasized ? c.accentSoft : c.fill1,
        borderRadius: AppRadii.brFull,
      ),
      child: Text(
        text,
        style: AppTextStyles.caption.copyWith(
          color: emphasized ? c.accentText : c.labelSecondary,
          fontWeight: FontWeight.w500,
        ),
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

class _ReportPosterPanelState extends ConsumerState<ReportPosterPanel> {
  ReportExportFormat? _exporting;
  final GlobalKey _posterKey = GlobalKey();

  Future<void> _export(ReportExportFormat format) async {
    if (_exporting != null) return;
    final report = widget.report;
    setState(() => _exporting = format);
    try {
      final route = ModalRoute.of(context);
      final receipt = await saveReportExport(
        exporter: ref.read(fileExportProvider),
        report: report,
        format: format,
        posterBoundaryKey: _posterKey,
        active: () =>
            mounted &&
            isSameReportExportTarget(widget.report, report) &&
            route?.isCurrent != false,
      );
      if (mounted && receipt != null) {
        AppToast.show(
          context,
          message: reportExportSavedMessage(context.strings, format, receipt),
        );
      }
    } on Object {
      if (mounted) {
        AppToast.show(
          context,
          message: reportExportFailedMessage(context.strings, format),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final l10n = context.strings;
    final busy = _exporting != null;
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
              key: const ValueKey('report-export-png'),
              label: l10n.exportPosterPng,
              maxLabelLines: null,
              icon: LucideIcons.imageDown,
              type: AppButtonType.secondary,
              enabled: !busy || _exporting == ReportExportFormat.png,
              loading: _exporting == ReportExportFormat.png,
              onPressed: () => _export(ReportExportFormat.png),
            ),
            AppButton(
              key: const ValueKey('report-export-pdf'),
              label: l10n.exportPdf,
              maxLabelLines: null,
              icon: LucideIcons.fileText,
              type: AppButtonType.secondary,
              enabled: !busy || _exporting == ReportExportFormat.pdf,
              loading: _exporting == ReportExportFormat.pdf,
              onPressed: () => _export(ReportExportFormat.pdf),
            ),
            AppButton(
              key: const ValueKey('report-export-markdown'),
              label: l10n.exportMarkdown,
              maxLabelLines: null,
              icon: LucideIcons.fileDown,
              type: AppButtonType.secondary,
              enabled: !busy || _exporting == ReportExportFormat.markdown,
              loading: _exporting == ReportExportFormat.markdown,
              onPressed: () => _export(ReportExportFormat.markdown),
            ),
            AppButton(
              key: const ValueKey('report-copy-markdown'),
              label: l10n.copyMarkdown,
              maxLabelLines: null,
              icon: LucideIcons.clipboardCopy,
              type: AppButtonType.ghost,
              onPressed: () => copyTextWithFeedback(
                context,
                reportMarkdown(report),
                success: l10n.markdownCopied,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
