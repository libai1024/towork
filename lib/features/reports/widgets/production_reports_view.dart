import 'dart:async';

import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/monthly_review_provider.dart';
import '../../../app/report_generation.dart';
import '../../../app/routes.dart';
import '../../../domain/reports/monthly_review_target.dart';
import 'report_period_menu.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/workspace_nav_bar.dart';
import '../../../domain/reports/report_documents.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import '../report_production.dart';
import '../report_summary_activity.dart';
import 'report_layout.dart';

/// 生产工作区的归档与自然周期入口。
/// 演示模式（无本地工作区）不会构建本视图。
class ProductionReportsView extends ConsumerStatefulWidget {
  const ProductionReportsView({super.key});

  @override
  ConsumerState<ProductionReportsView> createState() =>
      _ProductionReportsViewState();
}

class _ProductionReportsViewState extends ConsumerState<ProductionReportsView> {
  ReportPeriodKind? _generating;
  String? _handledReviewKey;

  bool get _busy => _generating != null;

  Uri? _routeUri(BuildContext context) {
    try {
      return GoRouterState.of(context).uri;
    } on Object {
      return null;
    }
  }

  void _maybeHandleReviewRequest(
    BuildContext context,
    ReportGenerationService? service,
  ) {
    if (service == null || _busy) return;
    final uri = _routeUri(context);
    if (uri == null || !uri.queryParameters.containsKey('reviewMonth')) return;
    final request = MonthlyReviewRouteRequest.tryParseUri(uri);
    if (request == null) return;
    if (_handledReviewKey == request.dedupeKey) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    _handledReviewKey = request.dedupeKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openRequestedReview(request, service));
    });
  }

  Future<void> _openRequestedReview(
    MonthlyReviewRouteRequest request,
    ReportGenerationService service,
  ) async {
    if (_busy) return;
    setState(() => _generating = ReportPeriodKind.monthly);
    try {
      if (request.jobId != null && request.epoch != null) {
        final valid = await verifyMonthlyReviewRoute(ref, request);
        if (!mounted || !valid) return;
      }
      final report = await service.generate(
        kind: ReportPeriodKind.monthly,
        date: request.period.firstDay,
        timezone: request.timezone,
      );
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      context.push(AppRoutes.report(report.id));
    } on ReportTimezoneUnavailable {
      if (mounted) {
        AppToast.show(
          context,
          message: context.strings.reportTimezoneUnavailable,
        );
      }
    } on Object {
      if (mounted) {
        AppToast.show(
          context,
          message: context.strings.reportGenerationFailedTryAgain,
        );
      }
    } finally {
      if (mounted) setState(() => _generating = null);
    }
  }

  Future<void> _generate(ReportChoice choice) async {
    final kind =
        choice == ReportChoice.week || choice == ReportChoice.previousWeek
        ? ReportPeriodKind.weekly
        : ReportPeriodKind.monthly;
    if (_busy) return;
    final service = ref.read(reportGenerationProvider).valueOrNull;
    if (service == null) {
      AppToast.show(context, message: context.strings.reportServiceUnavailable);
      return;
    }
    setState(() => _generating = kind);
    try {
      DateTime? date;
      if (choice == ReportChoice.choose) {
        final today = await service.today();
        if (!mounted) return;
        date = await selectReportMonth(context, today);
        if (!mounted || date == null) return;
      }
      final report = await service.generate(
        kind: kind,
        date: date,
        previous:
            choice == ReportChoice.previousWeek ||
            choice == ReportChoice.previousMonth,
      );
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      context.push(AppRoutes.report(report.id));
    } on ReportTimezoneUnavailable {
      if (mounted) {
        AppToast.show(
          context,
          message: context.strings.reportTimezoneUnavailable,
        );
      }
    } on Object {
      if (mounted) {
        AppToast.show(
          context,
          message: context.strings.reportGenerationFailedTryAgain,
        );
      }
    } finally {
      if (mounted) setState(() => _generating = null);
    }
  }

  Future<void> _refresh() async {
    try {
      ref.invalidate(productionReportListProvider);
      await ref.read(productionReportListProvider.future);
    } on Object {
      // The list's error state already offers a retry button.
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    // 生成服务就绪前不渲染操作区（session 非空时它必然解析为服务）。
    // 服务 provider 失败时给出明确错误态，避免停留成无限加载。
    final generation = ref.watch(reportGenerationProvider);
    _maybeHandleReviewRequest(context, generation.valueOrNull);
    if (generation.isLoading || generation.valueOrNull == null) {
      return Scaffold(
        backgroundColor: c.bgGround,
        body: SafeArea(
          child: Column(
            children: [
              WorkspaceNavBar(
                title: context.strings.report,
                onBack: () => context.canPop()
                    ? context.pop()
                    : context.go(AppRoutes.home),
              ),
              Expanded(
                child: !generation.isLoading
                    ? AppEmptyState(
                        icon: LucideIcons.cloudOff,
                        title: context.strings.reportServiceUnavailable,
                        actionLabel: context.strings.retry,
                        onAction: () =>
                            ref.invalidate(reportGenerationProvider),
                      )
                    : const Center(child: CircularProgressIndicator.adaptive()),
              ),
            ],
          ),
        ),
      );
    }
    final reportsAsync = ref
        .watch(productionReportListProvider)
        .whenData(
          (rows) => rows.where((r) => r.isCurrent).toList(growable: false),
        );
    return Scaffold(
      backgroundColor: c.bgGround,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WorkspaceNavBar(
              title: context.strings.report,
              onBack: () =>
                  context.canPop() ? context.pop() : context.go(AppRoutes.home),
              actions: [
                WorkspaceToolbarGroup(
                  children: [
                    Builder(
                      builder: (anchor) => WorkspaceToolbarAction(
                        icon: _busy ? LucideIcons.hourglass : LucideIcons.plus,
                        label: _busy
                            ? context.strings.generatingReport
                            : context.strings.generateReport,
                        text: reportsAsync.valueOrNull?.isEmpty == true
                            ? context.strings.generate
                            : null,
                        onTap: _busy
                            ? null
                            : () async {
                                final kind = await showReportMenu(anchor);
                                if (mounted && kind != null) {
                                  await _generate(kind);
                                }
                              },
                      ),
                    ),
                  ],
                ),
              ],
            ),
            Expanded(
              child: reportsAsync.when(
                skipLoadingOnReload: true,
                skipLoadingOnRefresh: true,
                loading: () =>
                    const Center(child: CircularProgressIndicator.adaptive()),
                error: (_, _) => AppEmptyState(
                  icon: LucideIcons.cloudOff,
                  title: context.strings.couldntReadReport,
                  actionLabel: context.strings.retry,
                  onAction: _refresh,
                ),
                data: (reports) => reports.isEmpty
                    ? AppEmptyState(
                        icon: LucideIcons.fileText,
                        title: context.strings.noReportsYet,
                      )
                    : RefreshIndicator(
                        color: c.brand,
                        backgroundColor: c.bgPrimary,
                        onRefresh: _refresh,
                        child: ListView.builder(
                          key: const ValueKey('production-report-list'),
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.md,
                            0,
                            AppSpacing.md,
                            AppSpacing.lg,
                          ),
                          itemCount: reports.length + 1,
                          itemBuilder: (context, index) {
                            if (index == reports.length) {
                              return Padding(
                                padding: const EdgeInsets.only(
                                  top: AppSpacing.sm,
                                ),
                                child: Center(
                                  child: Text(
                                    context.strings.reportDeviceTimezone,
                                    style: AppTextStyles.caption.copyWith(
                                      color: c.labelSecondary,
                                    ),
                                  ),
                                ),
                              );
                            }
                            return Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.sm,
                              ),
                              child: _ProductionReportCard(
                                report: reports[index],
                                onTap: () => context.push(
                                  AppRoutes.report(reports[index].id),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单份报告卡：周期标签 + 状态 chip + 完成率与三项大数字。
class _ProductionReportCard extends ConsumerWidget {
  const _ProductionReportCard({required this.report, required this.onTap});

  final ReportDocument report;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final m = report.metrics;
    final weekly = report.kind == ReportPeriodKind.weekly;
    final running = ref.watch(
      reportSummaryActivities.select((runs) => runs.containsKey(report.id)),
    );
    final status = running
        ? context.strings.generating
        : productionStatusChip(report);
    return AppPressable(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      semanticLabel: context.strings.reportOverview(
        productionNavTitle(report),
        productionRangeLabel(report),
        '${periodStateLabel(report)} $status',
        '${productionRateHeading(report)} ${productionCompletionLabel(report)}',
        m.completed,
        m.created,
        productionCarryTitle(m),
        m.overdueAtEnd,
      ),
      borderRadius: AppRadii.brPanel,
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: c.bgPrimary,
            borderRadius: AppRadii.brPanel,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ReportPair(
                label: Text(
                  weekly
                      ? productionNavTitle(report)
                      : productionPeriodLabel(report),
                  style: AppTextStyles.displaySmall.copyWith(
                    color: c.labelPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                value: _StatusChip(
                  label: status,
                  status: running
                      ? ReportDocumentStatus.snapshotReady
                      : report.status,
                ),
              ),
              Wrap(
                spacing: 10,
                runSpacing: 2,
                children: [
                  if (weekly)
                    Text(
                      productionRangeLabel(report),
                      style: AppTextStyles.footnote.copyWith(
                        color: c.labelSecondary,
                      ),
                    ),
                  Text(
                    periodStateLabel(report),
                    style: AppTextStyles.footnote.copyWith(
                      color: c.labelSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Divider(color: c.separator, thickness: .7, height: 1),
              const SizedBox(height: AppSpacing.sm),
              ReportMetricsLayout(
                wideFirst: true,
                children: [
                  _metric(
                    context,
                    productionCompletionLabel(report),
                    productionRateHeading(report),
                  ),
                  _metric(context, '${m.completed}', context.strings.complete),
                  _metric(context, '${m.created}', context.strings.add),
                  _metric(
                    context,
                    '${m.overdueAtEnd}',
                    productionCarryTitle(m),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metric(BuildContext context, String value, String label) {
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: AppTextStyles.title2.copyWith(
            color: c.labelPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
        ),
      ],
    );
  }
}

/// 状态 chip：待总结 / 已总结 / 失败。
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.status});
  final String label;
  final ReportDocumentStatus status;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final (Color bg, Color fg) = switch (status) {
      ReportDocumentStatus.snapshotReady => (
        c.brand.withValues(alpha: .1),
        c.brand,
      ),
      ReportDocumentStatus.summaryReady => (
        c.green.withValues(alpha: .12),
        c.green,
      ),
      ReportDocumentStatus.failed => (c.red.withValues(alpha: .12), c.red),
    };
    return Container(
      constraints: const BoxConstraints(minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: AppRadii.brMd),
      child: Text(
        label,
        style: AppTextStyles.caption.copyWith(
          color: fg,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
