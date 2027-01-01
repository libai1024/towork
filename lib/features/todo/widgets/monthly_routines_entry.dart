import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../../app/local_workspace_session.dart';
import '../../../app/monthly_review_provider.dart';
import '../../../app/routes.dart';
import '../../../app/routines_provider.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_radii.dart';
import '../../../theme/app_text_styles.dart';
import 'monthly_review_banner.dart';
import 'todo_option_menu_row.dart';

/// The board scrolls horizontally. Leave room for its columns at large type.
class MonthlyBoardHeader extends ConsumerWidget {
  const MonthlyBoardHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showReview = ref.watch(monthlyReviewBannerStateProvider) != null;
    final showRoutines = ref.watch(monthlyRoutineCountProvider) > 0;
    if (!showReview && !showRoutines) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.3,
      ),
      child: SingleChildScrollView(
        primary: false,
        child: Column(
          children: [
            if (showReview) const MonthlyReviewBanner(),
            if (showRoutines) const MonthlyRoutinesBanner(),
          ],
        ),
      ),
    );
  }
}

/// Compact summary row on the Todo page when active monthly routines exist.
class MonthlyRoutinesBanner extends ConsumerWidget {
  const MonthlyRoutinesBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(monthlyRoutineCountProvider);
    if (count == 0) return const SizedBox.shrink();
    final c = AppColors.of(context);
    final s = context.strings;
    final label = s.routineEntryCount(count);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
      child: Semantics(
        button: true,
        label: '$label, ${s.routineManageAction}',
        child: AppPressable(
          key: const ValueKey('todo-monthly-routines-banner'),
          borderRadius: AppRadii.brXxl,
          onTap: () => context.push(AppRoutes.routines),
          child: ExcludeSemantics(
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.separator, width: .5)),
              ),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.calendarSync,
                    size: 18,
                    color: c.labelSecondary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      style: AppTextStyles.callout.copyWith(
                        color: c.labelPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: c.labelTertiary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Persistent menu item inside the Todo page's list settings sheet.
class MonthlyRoutinesMenuEntry extends ConsumerWidget {
  const MonthlyRoutinesMenuEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(localWorkspaceSessionProvider) == null) {
      return const SizedBox.shrink();
    }
    return TodoOptionMenuRow(
      icon: LucideIcons.calendarSync,
      label: context.strings.reportMonthlyRoutines,
      onTap: () {
        Navigator.of(context).pop();
        context.push(AppRoutes.routines);
      },
    );
  }
}
