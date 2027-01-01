import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/model_settings_provider.dart';
import '../../../app/routes.dart';
import '../../../core/ai/brand_logos.dart';
import '../../../core/ai/model_identity.dart';
import '../../../core/widgets/app_button.dart';
import '../../../domain/reports/report_documents.dart';
import '../../../domain/settings/model_accounts.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import '../report_summary_activity.dart';
import 'report_common.dart';

ReportModelTarget _target(ModelAccountsSnapshot snapshot) {
  final config = snapshot.configuration;
  final account = snapshot.active;
  if (account != null &&
      account.matchesConnection(config.profile, config.credentialRef)) {
    return (
      version: config.version,
      label: snapshot.connectionModel(account),
      brand: account.iconFor(),
    );
  }
  return (
    version: config.version,
    label: config.credentialRef == null ? null : config.profile.model,
    brand: modelBrand(config.profile.product, config.profile.model, const {}),
  );
}

/// Bind the button to the connection shown before sending. Historical reports
/// do not record a model, so never attribute them to today's active account.
class ProductionReportSummary extends ConsumerWidget {
  const ProductionReportSummary({
    super.key,
    required this.report,
    required this.pending,
    required this.onStop,
    required this.onGenerate,
  });

  final ReportDocument report;
  final ReportModelTarget? pending;
  final VoidCallback? onStop;
  final ValueChanged<ReportModelTarget> onGenerate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final strings = context.strings;
    final failed = report.status == ReportDocumentStatus.failed;
    final ready =
        !report.summaryStale &&
        report.status == ReportDocumentStatus.summaryReady &&
        report.summary?.trim().isNotEmpty == true;
    final models = ready || pending != null
        ? null
        : ref.watch(
            modelAccountsProvider.select((value) => value.whenData(_target)),
          );
    final unavailable = models != null && models.hasError && !models.isLoading;
    final target = pending ?? models?.asData?.value;
    final missingKey = target != null && target.label == null && !unavailable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const ExcludeSemantics(child: AiBadge()),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                strings.aiSummary,
                style: AppTextStyles.caption.copyWith(
                  color: c.labelSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: c.bgPrimary,
            borderRadius: AppRadii.brPanel,
          ),
          child: ready
              ? Text(
                  report.summary!,
                  key: const ValueKey('report-summary'),
                  style: AppTextStyles.response.copyWith(color: c.labelPrimary),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (report.summaryStale) ...[
                      Text(
                        strings.reportSummaryStaleBody,
                        style: AppTextStyles.footnote.copyWith(
                          color: c.labelPrimary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        report.summary!,
                        style: AppTextStyles.body.copyWith(
                          color: c.labelSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    if (failed && pending == null) ...[
                      Row(
                        children: [
                          Icon(
                            LucideIcons.triangleAlert,
                            size: 14,
                            color: c.overdueForeground,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: Text(
                              strings.summaryFailedSnapshotRetained,
                              style: AppTextStyles.footnote.copyWith(
                                color: c.labelPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    if (target case (
                      label: final label?,
                      brand: final brand,
                      version: _,
                    )) ...[
                      Row(
                        children: [
                          BrandLogo(brand: brand),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: Text(
                              label,
                              style: AppTextStyles.footnote.copyWith(
                                color: c.labelPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                    ],
                    Text(
                      unavailable
                          ? strings.couldntLoadModelSettings
                          : missingKey
                          ? strings.modelApiKeyRequired
                          : strings.reportSummaryDisclosure,
                      style: AppTextStyles.footnote.copyWith(
                        color: c.labelSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    if (onStop != null)
                      Wrap(
                        spacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          AppButton(
                            key: const ValueKey('report-summary-stop'),
                            label: strings.stopGenerating,
                            icon: LucideIcons.square,
                            type: AppButtonType.secondary,
                            maxLabelLines: null,
                            onPressed: onStop,
                          ),
                          Semantics(
                            container: true,
                            liveRegion: true,
                            child: Text(
                              strings.generating,
                              style: AppTextStyles.footnote.copyWith(
                                color: c.labelSecondary,
                              ),
                            ),
                          ),
                        ],
                      )
                    else if (missingKey)
                      AppButton(
                        label: strings.modelsAndUsageBuild,
                        type: AppButtonType.secondary,
                        onPressed: () => context.push(AppRoutes.modelAccounts),
                      )
                    else
                      AppButton(
                        label: unavailable
                            ? strings.retry
                            : failed
                            ? strings.retrySummary
                            : strings.generateSummary,
                        type: AppButtonType.secondary,
                        onPressed: unavailable
                            ? () => ref.invalidate(modelAccountsProvider)
                            : target == null
                            ? null
                            : () => onGenerate(target),
                        loading: pending != null || models?.isLoading == true,
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
