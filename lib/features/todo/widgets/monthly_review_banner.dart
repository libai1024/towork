import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/app_preferences_provider.dart';
import '../../../app/monthly_review_provider.dart';
import '../../../app/navigation_requests.dart';
import '../../../app/report_generation.dart';
import '../../../app/routes.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../domain/reports/report_documents.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';

/// Early-month (days 1-7) dismissible banner on the Todo list showing last
/// month's review entry and this month's scheduled routine count.
class MonthlyReviewBanner extends ConsumerStatefulWidget {
  const MonthlyReviewBanner({super.key});

  @override
  ConsumerState<MonthlyReviewBanner> createState() =>
      _MonthlyReviewBannerState();
}

class _MonthlyReviewBannerState extends ConsumerState<MonthlyReviewBanner> {
  bool _opening = false;
  bool _dismissing = false;

  Future<void> _open(MonthlyReviewBannerState banner) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final service = await ref.read(reportGenerationProvider.future);
      if (!mounted) return;
      if (service == null) {
        AppToast.show(
          context,
          message: context.strings.reportServiceUnavailable,
        );
        return;
      }
      final report = await service.generate(
        kind: ReportPeriodKind.monthly,
        date: banner.target.firstDay,
        timezone: banner.timezone,
      );
      if (!mounted) return;
      final destination = AppRoutes.report(report.id);
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        await router.push(destination);
      } else {
        ref.read(appNavigationRequestsProvider).go(destination);
      }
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
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _dismiss(MonthlyReviewBannerState banner) async {
    if (_dismissing) return;
    setState(() => _dismissing = true);
    try {
      await savePreferences(context, ref, {
        'dismissed_monthly_review': banner.target.ym,
      });
    } finally {
      if (mounted) setState(() => _dismissing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final banner = ref.watch(monthlyReviewBannerStateProvider);
    if (banner == null) return const SizedBox.shrink();
    final c = AppColors.of(context);
    final s = context.strings;
    final title = s.monthlyReviewCardTitle(
      banner.target.year,
      banner.target.month,
    );
    final summary = s.monthlyReviewCardSummary(
      banner.lastMonthCompleted,
      banner.thisMonthRoutines,
    );
    final action = _opening ? s.generatingReport : s.monthlyReviewOpenAction;
    return Padding(
      key: const ValueKey('monthly-review-card'),
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
      child: Row(
        children: [
          Expanded(
            child: AppPressable(
              key: const ValueKey('monthly-review-open'),
              semanticLabel: '$action, $title, $summary',
              onTap: _opening ? null : () => _open(banner),
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.calendarCheck2,
                      size: 18,
                      color: c.labelSecondary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: AppTextStyles.controlTitle.copyWith(
                              color: c.labelPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _opening ? action : summary,
                            style: AppTextStyles.caption.copyWith(
                              color: c.labelSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      LucideIcons.chevronRight,
                      size: 16,
                      color: c.labelSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('monthly-review-dismiss'),
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: s.monthlyReviewDismissSemantics,
            onPressed: _dismissing ? null : () => _dismiss(banner),
            icon: Icon(LucideIcons.x, size: 16, color: c.labelSecondary),
          ),
        ],
      ),
    );
  }
}
