import 'package:flutter/material.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/membership_plan.dart';
import '../../core/widgets/app_pressable.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';

/// All tiers stay in view. Short tier labels match the account badge and
/// the full musical name is read together with the level.
class MembershipSelector extends StatelessWidget {
  const MembershipSelector({
    super.key,
    required this.family,
    required this.tier,
    required this.onChanged,
  });
  final MembershipFamily family;
  final int tier;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(15);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return LayoutBuilder(
      builder: (context, bounds) {
        final columns = bounds.maxWidth >= 4 * (scale * 2.4 + 16) ? 4 : 2;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: c.fill1,
            borderRadius: BorderRadius.circular(columns == 4 ? 28 : 21),
          ),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int start = 0; start < 4; start += columns)
                  Row(
                    children: [
                      for (int i = start; i < start + columns; i++)
                        Expanded(
                          child: Semantics(
                            selected: tier == i,
                            inMutuallyExclusiveGroup: true,
                            value: membershipLevels[i],
                            child: AppPressable(
                              key: ValueKey(
                                'membership-level-${membershipLevels[i]}',
                              ),
                              semanticLabel: context.strings.selectLabelBuild2(
                                family.englishName(i),
                              ),
                              onTap: () => onChanged(i),
                              borderRadius: BorderRadius.circular(22),
                              child: ExcludeSemantics(
                                child: AnimatedContainer(
                                  duration: duration,
                                  curve: Curves.easeOutCubic,
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  constraints: const BoxConstraints(
                                    minHeight: 44,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tier == i
                                        ? c.bgPrimary
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(22),
                                    border: Border.all(
                                      color: tier == i
                                          ? c.separator
                                          : Colors.transparent,
                                      width: MediaQuery.highContrastOf(context)
                                          ? 1.5
                                          : .5,
                                    ),
                                  ),
                                  child: Text(
                                    membershipLevels[i],
                                    style: AppTextStyles.controlTitle.copyWith(
                                      fontWeight: tier == i
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: tier == i
                                          ? c.labelPrimary
                                          : c.labelSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
