import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/membership_plan.dart';
import '../../core/membership/membership_mark.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';

/// The level lives in the selector. Its matching name and actual allowances
/// stay together, with no artwork or banner separating them from the price.
class MembershipCard extends StatelessWidget {
  const MembershipCard({
    super.key,
    required this.plan,
    required this.currentTier,
    required this.currentName,
    this.billing,
  });
  final MembershipPlan plan;
  final int currentTier;
  final String currentName;
  final Widget? billing;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    final delta =
        membershipCreditAmounts[plan.tier] -
        membershipCreditAmounts[currentTier];
    final amount = NumberFormat.decimalPattern(
      Localizations.localeOf(context).toString(),
    ).format(delta.abs());
    Widget fact(String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Icon(LucideIcons.check, size: 16, color: c.labelSecondary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 3,
              children: [
                Text(
                  label,
                  style: AppTextStyles.callout.copyWith(
                    color: c.labelSecondary,
                  ),
                ),
                Text(
                  value,
                  style: AppTextStyles.controlTitle.copyWith(
                    color: c.labelPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                liveRegion: true,
                child: Text(
                  plan.name,
                  style: AppTextStyles.display.copyWith(
                    fontSize: 26,
                    height: 1.2,
                    color: c.labelPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            MembershipMark(plan: plan, size: 28, color: c.accentText),
          ],
        ),
        if (delta != 0) ...[
          const SizedBox(height: 4),
          Text(
            delta > 0
                ? s.membershipMoreCredits(currentName, amount)
                : s.membershipFewerCredits(currentName, amount),
            style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
          ),
        ],
        const SizedBox(height: 4),
        fact(s.monthlyCredits, s.credits(plan.credits)),
        if (plan.tier == 0) fact(s.modelAccess, s.yourOwnApiKey),
        if (plan.tier == 1) fact(s.context, s.shortContext),
        if (billing != null) ...[const SizedBox(height: 14), billing!],
      ],
    );
  }
}
