import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/membership_plan.dart';
import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../core/widgets/app_button.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import 'membership_details.dart';
import 'membership_selector.dart';
import 'membership_success.dart';

/// A single package-selection surface, presented by the router as a sheet.
class MembershipPage extends ConsumerStatefulWidget {
  const MembershipPage({super.key});
  @override
  ConsumerState<MembershipPage> createState() => _MembershipPageState();
}

class _MembershipPageState extends ConsumerState<MembershipPage> {
  late int tier = ref.read(membershipSelectionProvider)?.tier ?? 1;
  late bool annual = ref.read(membershipSelectionProvider)?.annual ?? false;
  bool opening = false;
  double headerDrag = 0;

  void select(int value) {
    if (value == tier || opening) return;
    HapticFeedback.selectionClick();
    setState(() {
      tier = value;
    });
  }

  Future<void> apply(MembershipPlan plan) async {
    if (opening) return;
    setState(() => opening = true);
    ref.read(membershipSelectionProvider.notifier).state = plan;
    await Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        fullscreenDialog: true,
        transitionDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        pageBuilder: (_, _, _) => MembershipSuccess(plan: plan),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
    if (mounted) context.popOrGo(AppRoutes.home);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    const family = MembershipFamily.music;
    final active = ref.watch(membershipSelectionProvider);
    final currentTier =
        active?.tier ??
        membershipTierForLabel(ref.watch(userProfileProvider).tier);
    final plan = MembershipPlan(
      family: family,
      tier: tier,
      annual: tier >= 2 && annual,
    );
    final current =
        currentTier == tier &&
        (active == null || active.family == family) &&
        (tier < 2 || (active?.annual ?? false) == annual);
    final strings = context.strings;
    final currentName = (active?.family ?? family).englishName(currentTier);
    final currentPeriod = currentTier < 2
        ? ''
        : '  ${(active?.annual ?? false) ? strings.yearlyBuild : strings.monthlyBuild2}';
    final dense =
        MediaQuery.sizeOf(context).height < 740 ||
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(14) > 16.8;
    final heading = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            strings.membershipChoosePlan,
            textAlign: TextAlign.center,
            style: AppTextStyles.display.copyWith(
              fontSize: dense ? 22 : 27,
              height: 1.23,
              color: c.labelPrimary,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${strings.currentPlan}  $currentName$currentPeriod',
          style: AppTextStyles.footnote.copyWith(color: c.labelSecondary),
          textAlign: TextAlign.center,
        ),
        SizedBox(height: dense ? 10 : 18),
      ],
    );
    return Material(
      key: const ValueKey('membership-sheet'),
      color: c.bgGround,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                key: const ValueKey('membership-sheet-header'),
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: (_) => headerDrag = 0,
                onVerticalDragUpdate: (details) =>
                    headerDrag += details.delta.dy,
                onVerticalDragEnd: (details) {
                  if (headerDrag >= 48 ||
                      (headerDrag > 0 &&
                          (details.primaryVelocity ?? 0) > 600)) {
                    context.popOrGo(AppRoutes.home);
                  }
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 28,
                      height: 4,
                      decoration: BoxDecoration(
                        color: c.separator,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: IconButton.filled(
                        tooltip: strings.closeMembership,
                        style: IconButton.styleFrom(
                          backgroundColor: c.bgPrimary,
                          foregroundColor: c.labelPrimary,
                          minimumSize: const Size.square(44),
                        ),
                        icon: const Icon(LucideIcons.x, size: 20),
                        onPressed: () => context.popOrGo(AppRoutes.home),
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      heading,
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 342),
                        child: MembershipSelector(
                          family: family,
                          tier: tier,
                          onChanged: select,
                        ),
                      ),
                      SizedBox(height: dense ? 10 : 18),
                      MembershipDetails(
                        plan: plan,
                        currentTier: currentTier,
                        currentName: currentName,
                        onAnnualChanged: (value) =>
                            setState(() => annual = value),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              AppButton(
                key: const ValueKey('membership-apply'),
                label: current
                    ? context.strings.currentPlan
                    : context.strings.switchTo(plan.name),
                expand: true,
                maxLabelLines: null,
                enabled: !current && !opening,
                onPressed: () => apply(plan),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
