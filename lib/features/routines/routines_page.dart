import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/routes.dart';
import '../../app/routines_provider.dart';
import '../../app/workspace_clock.dart';
import '../../app/workspace_state.dart';
import '../../core/todo/create_todo_sheet.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../core/widgets/workspace_nav_bar.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text_styles.dart';
import 'widgets/routine_card.dart';

class RoutinesPage extends ConsumerWidget {
  const RoutinesPage({super.key});

  void _openCreate(BuildContext context, DateTime now) {
    final day = now.toLocal().day;
    showCreateTodoSheet(
      context,
      initialRepeatRule: 'FREQ=MONTHLY;BYMONTHDAY=$day',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final s = context.strings;
    final now = ref.watch(workspaceClockProvider).now;
    final overview = ref.watch(routinesOverviewProvider);
    final desktop = usesDesktopWorkspace(MediaQuery.sizeOf(context));
    final addAction = WorkspaceToolbarAction(
      icon: LucideIcons.plus,
      label: s.routineNewAction,
      onTap: () => _openCreate(context, now),
    );

    return Scaffold(
      backgroundColor: c.bgGround,
      body: SafeArea(
        child: Column(
          children: [
            if (desktop)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    WorkspaceToolbarAction(
                      icon: LucideIcons.arrowLeft,
                      label: s.backToTasks,
                      onTap: () => context.popOrGo(AppRoutes.todos),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.reportMonthlyRoutines,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.title3.copyWith(
                          color: c.labelPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    addAction,
                  ],
                ),
              )
            else
              WorkspaceNavBar(
                title: s.reportMonthlyRoutines,
                onBack: () => context.popOrGo(AppRoutes.todos),
                actions: [addAction],
              ),
            Expanded(
              child: overview.items.isEmpty
                  ? AppEmptyState(
                      icon: LucideIcons.calendarSync,
                      title: s.routineEmptyTitle,
                      message: s.routineEmptyBody,
                      actionLabel: s.routineNewAction,
                      onAction: () => _openCreate(context, now),
                    )
                  : ListView(
                      key: const ValueKey('routines-list'),
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.xs,
                        AppSpacing.md,
                        AppSpacing.xxl,
                      ),
                      children: [
                        for (final section in overview.groups) ...[
                          Semantics(
                            header: true,
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.xs,
                                bottom: AppSpacing.xs,
                              ),
                              child: Text(
                                '${section.group ?? s.routineUngrouped} (${section.items.length})',
                                style: AppTextStyles.caption.copyWith(
                                  color: c.labelSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          for (final item in section.items) ...[
                            RoutineCard(
                              item: item,
                              existingGroups: overview.groupNames,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                          ],
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
