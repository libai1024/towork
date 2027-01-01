import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/capture/quick_capture_service.dart';
import '../../../core/capture/capture_copy_labels.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../domain/capture/capture_models.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_spacing.dart';
import '../../../theme/app_text_styles.dart';
import 'settings_row.dart';

SettingsRow captureMetricsSettingsRow(BuildContext context) => SettingsRow(
  key: const ValueKey('settings-quick-capture-metrics'),
  compact: true,
  icon: LucideIcons.gauge,
  title: context.strings.quickCaptureMetricsTitle,
  showChevron: true,
  onTap: () => showCaptureMetricsSheet(context),
);

Future<void> showCaptureMetricsSheet(BuildContext context) =>
    AppSheet.show<void>(
      context,
      title: context.strings.quickCaptureMetricsTitle,
      child: const CaptureMetricsSheet(),
    );

/// Displays local-only quick-capture latency, first-pass success rate, undo
/// rate, and failure reasons grouped by entrypoint (V1 3.2, C1 2.3).
/// Never queries or displays user transcripts, and never uploads telemetry.
class CaptureMetricsSheet extends ConsumerWidget {
  const CaptureMetricsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final l = context.strings;
    final asyncSummary = ref.watch(captureMetricsSummaryProvider);

    return SingleChildScrollView(
      key: const ValueKey('capture-metrics-scroll'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l.quickCaptureMetricsScopeNotice,
            style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            l.quickCaptureMetricsDenominatorNote,
            style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
          ),
          const SizedBox(height: AppSpacing.sm),
          asyncSummary.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
              child: Center(child: CircularProgressIndicator.adaptive()),
            ),
            error: (_, _) => Text(
              l.quickCaptureMetricsEmpty,
              style: AppTextStyles.footnote.copyWith(color: c.labelTertiary),
            ),
            data: (summary) {
              final overall = summary.overall;
              final hasAny =
                  overall.validCaptures > 0 ||
                  overall.cancelledCount > 0 ||
                  overall.interruptedCount > 0 ||
                  overall.failureCounts.isNotEmpty;
              if (!hasAny) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Text(
                    l.quickCaptureMetricsEmpty,
                    key: const ValueKey('capture-metrics-empty'),
                    style: AppTextStyles.footnote.copyWith(
                      color: c.labelTertiary,
                    ),
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _MetricsCard(
                    cardKey: const ValueKey('capture-metrics-overall'),
                    heading: l.quickCaptureMetricsOverall,
                    metrics: overall,
                    emphasized: true,
                  ),
                  for (final source in CaptureSource.values)
                    if (_hasSourceActivity(summary.bySource[source])) ...[
                      const SizedBox(height: AppSpacing.xs),
                      _MetricsCard(
                        cardKey: ValueKey(
                          'capture-metrics-source-${source.wire}',
                        ),
                        heading: captureSourceLabel(l, source),
                        metrics: summary.bySource[source]!,
                      ),
                    ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  bool _hasSourceActivity(CaptureSourceMetrics? m) =>
      m != null &&
      (m.validCaptures > 0 ||
          m.cancelledCount > 0 ||
          m.interruptedCount > 0 ||
          m.failureCounts.isNotEmpty);
}

class _MetricsCard extends StatelessWidget {
  const _MetricsCard({
    required this.cardKey,
    required this.heading,
    required this.metrics,
    this.emphasized = false,
  });

  final Key cardKey;
  final String heading;
  final CaptureSourceMetrics metrics;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = context.strings;
    final median = metrics.medianLatencyMs;
    final avg = metrics.averageLatencyMs;

    return Container(
      key: cardKey,
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: emphasized ? c.bgPrimary : c.bgSecondary,
        borderRadius: AppRadii.brLg,
        border: emphasized ? Border.all(color: c.separator, width: 0.6) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            heading,
            style: AppTextStyles.subhead.copyWith(
              color: c.labelPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: 4,
            children: [
              Text(
                l.quickCaptureMetricsFirstPass(
                  metrics.firstPassSucceeded,
                  metrics.validCaptures,
                ),
                style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
              ),
              Text(
                l.quickCaptureMetricsUndoRate(
                  metrics.undoneOperations,
                  metrics.committedOperations,
                ),
                style: AppTextStyles.footnote.copyWith(color: c.labelPrimary),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            median != null && avg != null
                ? l.quickCaptureMetricsLatency(median, avg)
                : l.quickCaptureMetricsLatencyEmpty,
            style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
          ),
          if (metrics.cancelledCount > 0 || metrics.interruptedCount > 0) ...[
            const SizedBox(height: 4),
            Text(
              l.quickCaptureMetricsCancelledAndInterrupted(
                metrics.cancelledCount,
                metrics.interruptedCount,
              ),
              style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
            ),
          ],
          if (metrics.failureCounts.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final entry in metrics.failureCounts.entries)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: c.fill1,
                      borderRadius: AppRadii.brFull,
                    ),
                    child: Text(
                      l.quickCaptureFailureCountItem(
                        captureFailureReasonLabel(l, entry.key),
                        entry.value,
                      ),
                      style: AppTextStyles.caption.copyWith(
                        color: c.labelSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
