import 'package:towork/l10n/strings.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/model_settings_provider.dart';
import '../../../app/report_generation.dart';
import '../../../app/routes.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/workspace_nav_bar.dart';
import '../../../domain/reports/report_documents.dart';
import '../../../domain/settings/model_settings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import '../report_production.dart';
import '../report_summary_activity.dart';
import 'report_layout.dart';
import 'report_version_controls.dart';
import 'report_carry_view.dart';
import 'report_poster.dart';
import 'production_report_summary.dart';
import 'report_stat_card.dart';
import 'report_statistics.dart';

/// 报告详情的生产分支：读取 SQLite 归档的冻结快照渲染数字，
/// 总结仅在用户主动点击时调用模型。演示模式不构建本视图。
class ProductionReportDetailView extends ConsumerStatefulWidget {
  const ProductionReportDetailView({super.key, required this.reportId});

  final String reportId;

  @override
  ConsumerState<ProductionReportDetailView> createState() =>
      _ProductionReportDetailViewState();
}

class _ProductionReportDetailViewState
    extends ConsumerState<ProductionReportDetailView> {
  ReportModelTarget? _preparing;
  ReportDocument? _selected;

  @override
  void initState() {
    super.initState();
    _refreshDraft(widget.reportId);
  }

  @override
  void didUpdateWidget(ProductionReportDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reportId != widget.reportId) {
      _selected = null;
      _refreshDraft(widget.reportId);
    }
  }

  Future<void> _refreshDraft(String id) async {
    try {
      final service = await ref.read(reportGenerationProvider.future);
      if (!mounted || id != widget.reportId || service == null) return;
      await service.reopen(id);
    } on Object {
      if (mounted &&
          id == widget.reportId &&
          ref.read(productionReportProvider(id)).valueOrNull?.isDraft == true) {
        AppToast.show(
          context,
          message: context.strings.reportGenerationFailedTryAgain,
          actionLabel: context.strings.retry,
          onAction: () {
            if (mounted) _refreshDraft(id);
          },
        );
      }
    }
  }

  Future<void> _summarize(
    ReportDocument report,
    ReportModelTarget target,
  ) async {
    if (_preparing != null ||
        ref.read(reportSummaryActivities).containsKey(report.id)) {
      return;
    }
    final route = ModalRoute.of(context);
    final strings = context.strings;
    bool current() => widget.reportId == report.id && route?.isCurrent != false;
    setState(() => _preparing = target);
    ReportGenerationService? service;
    try {
      final state = ref.read(reportGenerationProvider);
      if (!state.isLoading && state.valueOrNull == null) {
        ref.invalidate(reportGenerationProvider);
      }
      service = await ref.read(reportGenerationProvider.future);
      if (!mounted || !current()) return;
      if (service == null) {
        AppToast.show(context, message: strings.reportServiceUnavailable);
        return;
      }
      setState(() => _preparing = null);
      await ref
          .read(reportSummaryActivities.notifier)
          .start(service, report, target);
    } on SettingsFailure catch (error) {
      if (!mounted || !current()) return;
      if (error.code == SettingsFailureCode.conflict) {
        ref.invalidate(modelAccountsProvider);
      }
      AppToast.show(
        context,
        message: switch (error.code) {
          SettingsFailureCode.missingKey => strings.modelApiKeyRequired,
          SettingsFailureCode.conflict =>
            strings.modelSettingsChangedDuringTheRequestRetry,
          _ => strings.checkYourModelCredentialsAndAccessIn,
        },
      );
    } on Object {
      if (mounted && current()) {
        AppToast.show(
          context,
          message: service == null
              ? strings.reportServiceUnavailable
              : strings.summaryFailedYouCanRetry,
        );
      }
    } finally {
      if (mounted && _preparing != null) setState(() => _preparing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final reportAsync = ref.watch(productionReportProvider(widget.reportId));
    return Scaffold(
      backgroundColor: c.bgGround,
      body: SafeArea(
        child: reportAsync.when(
          skipLoadingOnReload: true,
          loading: () => _statusScreen(
            const Center(child: CircularProgressIndicator.adaptive()),
          ),
          error: (_, _) => _buildLoadError(),
          data: (report) =>
              report == null ? _buildNotFound() : _buildContent(c, report),
        ),
      ),
    );
  }

  /// 读取失败 ≠ 报告不存在：provider 出错时快照数据仍在本地，
  /// 给重试出口而不是误导用户以为报告被删了。
  Widget _buildLoadError() => _statusScreen(
    AppEmptyState(
      icon: LucideIcons.cloudOff,
      title: context.strings.couldntReadReport,
      message: context.strings.localSnapshotRetained,
      actionLabel: context.strings.retry,
      onAction: () => ref.invalidate(productionReportListProvider),
    ),
  );

  Widget _buildNotFound() => _statusScreen(
    AppEmptyState(
      icon: LucideIcons.cloudOff,
      title: context.strings.reportNotFound,
      actionLabel: context.strings.backToList,
      onAction: _back,
    ),
  );

  void _back() =>
      context.canPop() ? context.pop() : context.go(AppRoutes.reports);

  Widget _statusScreen(Widget child) => Column(
    children: [
      WorkspaceNavBar(title: context.strings.report, onBack: _back),
      Expanded(child: child),
    ],
  );

  Widget _buildContent(AppColors c, ReportDocument latest) {
    final report = _selected ?? latest;
    final m = report.metrics;
    final weekly = report.kind == ReportPeriodKind.weekly;
    final readOnly = _selected != null || !latest.isCurrent;
    final monthly =
        report.kind == ReportPeriodKind.monthly && m.weeks.isNotEmpty;
    final activity = ref.watch(
      reportSummaryActivities.select((runs) => runs[report.id]),
    );
    return Column(
      children: [
        WorkspaceNavBar(
          title: weekly
              ? productionNavTitle(report)
              : productionKindLabel(report),
          onBack: _back,
        ),
        Expanded(
          child: ListView(
            key: const ValueKey('production-report-detail'),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.xxl,
            ),
            children: [
              Semantics(
                header: true,
                child: Text(
                  weekly
                      ? productionRangeLabel(report)
                      : productionPeriodLabel(report),
                  style: AppTextStyles.display.copyWith(
                    color: c.labelPrimary,
                    fontSize: 24,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                report.kind == ReportPeriodKind.monthly
                    ? '${productionRangeLabel(report)}  ${report.timezone}'
                    : report.timezone,
                style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
              ),
              ReportVersionControls(
                latest: latest,
                shown: report,
                select: (doc) => setState(() => _selected = doc),
              ),
              const SizedBox(height: AppSpacing.sm),
              if (monthly)
                monthlyReportHeader(context, c, report)
              else ...[
                reportCompletionCard(c, report),
                const SizedBox(height: AppSpacing.xs),
                ReportMetricsLayout(
                  cards: true,
                  children: [
                    ReportStatCard(
                      value: '${m.created}',
                      label: context.strings.add,
                      sub: m.metricsVersion == 1
                          ? context.strings.tasksCreatedDuringThePeriod
                          : context.strings.reportNewTaskBasis,
                    ),
                    ReportStatCard(
                      value: '${m.completed}',
                      label: context.strings.complete,
                    ),
                    ReportStatCard(
                      value: '${m.overdueAtEnd}',
                      label: productionCarryTitle(m),
                      sub: m.metricsVersion == 1
                          ? null
                          : context.strings.reportCarryBasis,
                      emphasized: m.overdueAtEnd > 0,
                    ),
                    ReportStatCard(
                      value: '${m.openAtEnd}',
                      label: context.strings.unfinishedAtPeriodEnd,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (m.carryItems.isNotEmpty) ...[
                Text(
                  context.strings.reportCarryList,
                  style: AppTextStyles.title3,
                ),
                if (!readOnly && !report.isDraft)
                  Text(
                    context.strings.reportCarryNotice,
                    style: AppTextStyles.caption,
                  ),
                for (final item in m.carryItems)
                  if (!readOnly)
                    ReportCarryView(
                      key: ValueKey('${report.metricsHash}/${item.id}'),
                      item: item,
                      endAt: report.endAt,
                    )
                  else
                    Text(item.title),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (monthly) ...[
                const SizedBox(height: AppSpacing.sm),
                _section(
                  c,
                  title: context.strings.reportMonthlyRoutines,
                  child: reportPlainCard(
                    c,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (m.routines.isEmpty)
                          Text(context.strings.reportNoRoutines),
                        for (final item in m.routines)
                          ReportPair(
                            label: Text(item.title),
                            value: Text('${item.completed}/${item.total}'),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                _section(
                  c,
                  title: context.strings.reportWeekBreakdown,
                  child: reportPlainCard(
                    c,
                    child: Column(
                      children: [
                        for (final w in m.weeks)
                          ReportPair(
                            label: Text(w.label),
                            value: Text(
                              context.strings.reportWeekFigures(
                                w.created,
                                w.completed,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              _section(
                c,
                title: context.strings.byCategory,
                child: reportCategoryList(context, c, report),
              ),
              const SizedBox(height: AppSpacing.sm),
              _section(
                c,
                title: context.strings.vsLastPeriod,
                child: reportComparisonList(context, c, report),
              ),
              const SizedBox(height: AppSpacing.sm),
              _section(
                c,
                title: context.strings.dataRows,
                child: reportDataRowsCard(context, c, report),
              ),
              const SizedBox(height: AppSpacing.sm),
              if (readOnly) ...[
                if (report.summary != null)
                  _section(
                    c,
                    title: report.summaryStale
                        ? context.strings.reportSummaryStale
                        : context.strings.aiSummary,
                    child: Text(report.summary!),
                  ),
              ] else
                ProductionReportSummary(
                  report: report,
                  pending: activity?.target ?? _preparing,
                  onStop: activity == null
                      ? null
                      : () {
                          if (activity.stop()) {
                            AppToast.show(
                              context,
                              message: context.strings.stopped,
                            );
                          }
                        },
                  onGenerate: (target) => _summarize(report, target),
                ),
              const SizedBox(height: AppSpacing.sm),
              _section(
                c,
                title: context.strings.reportOutput,
                child: ReportPosterPanel(report: report),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _section(
    AppColors c, {
    required String title,
    required Widget child,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: AppTextStyles.caption.copyWith(
          color: c.labelTertiary,
          fontWeight: FontWeight.w500,
        ),
      ),
      const SizedBox(height: AppSpacing.xs),
      child,
    ],
  );
}
