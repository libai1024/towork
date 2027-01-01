import 'package:flutter/material.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/membership_plan.dart';
import '../../core/widgets/app_pressable.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import 'membership_card.dart';

class MembershipDetails extends StatelessWidget {
  const MembershipDetails({
    super.key,
    required this.plan,
    required this.currentTier,
    required this.currentName,
    required this.onAnnualChanged,
  });
  final MembershipPlan plan;
  final int currentTier;
  final String currentName;
  final ValueChanged<bool> onAnnualChanged;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final compact = MediaQuery.sizeOf(context).height < 540 || scale > 1.35;
    Widget page(int tier) {
      final item = MembershipPlan(
        family: plan.family,
        tier: tier,
        annual: plan.annual,
      );
      return MembershipCard(
        plan: item,
        currentTier: currentTier,
        currentName: currentName,
        billing: tier < 2
            ? null
            : _Billing(plan: item, onChanged: onAnnualChanged),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: double.infinity,
          padding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width < 360 ? 14 : 18,
          ),
          decoration: BoxDecoration(
            color: c.bgPrimary,
            border: Border.all(color: c.separator, width: .5),
            borderRadius: BorderRadius.circular(22),
          ),
          // At standard sizes all tiers share a footprint. A reading aid
          // should never have to scroll past another plan's invisible rows.
          child: compact
              ? page(plan.tier)
              : IndexedStack(
                  index: plan.tier,
                  children: [for (var tier = 0; tier < 4; tier++) page(tier)],
                ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 3),
          child: Text(
            context.strings.membershipSessionNotice,
            textAlign: TextAlign.center,
            style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
          ),
        ),
      ],
    );
  }
}

class _Billing extends StatelessWidget {
  const _Billing({required this.plan, required this.onChanged});

  final MembershipPlan plan;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final monthly = MembershipPlan(family: plan.family, tier: plan.tier);
    final annual = MembershipPlan(
      family: plan.family,
      tier: plan.tier,
      annual: true,
    );
    final savings = monthly.price * 12 - annual.price;
    final options = [
      for (final item in [monthly, annual])
        _Price(
          key: ValueKey(
            item.annual ? 'membership-yearly' : 'membership-monthly',
          ),
          period: item.annual ? s.yearlyBuild : s.monthlyBuild2,
          price: '¥${item.price}',
          selected: item.annual == plan.annual,
          onTap: () => onChanged(item.annual),
          saving: item.annual && savings > 0
              ? s.membershipAnnualSaving(savings)
              : null,
        ),
    ];
    return LayoutBuilder(
      builder: (context, bounds) {
        if (bounds.maxWidth < MediaQuery.textScalerOf(context).scale(14) * 12) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [options.first, const SizedBox(height: 8), options.last],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: options.first),
              const SizedBox(width: 10),
              Expanded(child: options.last),
            ],
          ),
        );
      },
    );
  }
}

class _Price extends StatelessWidget {
  const _Price({
    super.key,
    required this.period,
    required this.price,
    required this.selected,
    required this.onTap,
    this.saving,
  });
  final String period, price;
  final String? saving;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final radius = BorderRadius.circular(15);
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: AppPressable(
        semanticLabel: [period, price, ?saving].join(' '),
        borderRadius: radius,
        onTap: onTap,
        child: ExcludeSemantics(
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: radius,
              color: selected ? c.accentSoft : c.bgPrimary,
              border: Border.all(color: selected ? c.accentText : c.separator),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      size: 18,
                      color: selected ? c.accentText : c.labelSecondary,
                    ),
                    if (saving != null)
                      Text(
                        saving!,
                        style: AppTextStyles.caption.copyWith(
                          color: c.accentText,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  price,
                  style: AppTextStyles.title3.copyWith(color: c.labelPrimary),
                ),
                Text(
                  period,
                  style: AppTextStyles.footnote.copyWith(
                    color: c.labelSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
