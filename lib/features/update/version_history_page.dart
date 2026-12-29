import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/routes.dart';
import '../../app/update/release_history_provider.dart';
import '../../app/update/update_provider.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../core/widgets/workspace_nav_bar.dart';
import '../../l10n/strings.dart';
import '../../theme/app_colors.dart';
import 'release_history_view.dart';

/// On iOS, version details are read from the app bundle. This route never
/// starts the installer controller or its background polling timer.
class VersionHistoryPage extends ConsumerWidget {
  const VersionHistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final installed = ref.watch(installedAppProvider).valueOrNull;
    final history = ref.watch(releaseHistoryProvider);
    final unavailable = AppEmptyState(
      icon: Icons.history,
      title: context.strings.couldntLoadChangeHistory,
      actionLabel: context.strings.retry,
      onAction: () => ref.invalidate(releaseHistoryProvider),
    );
    return Scaffold(
      backgroundColor: AppColors.of(context).bgGround,
      body: SafeArea(
        child: Column(
          children: [
            WorkspaceNavBar(
              title: context.strings.versionHistory,
              onBack: () => context.popOrGo(AppRoutes.settings),
            ),
            Expanded(
              child: history.when(
                loading: () =>
                    const Center(child: CircularProgressIndicator.adaptive()),
                error: (_, _) => unavailable,
                data: (entries) {
                  if (entries.isEmpty) return unavailable;
                  final current = entries
                      .where(
                        (entry) =>
                            entry.build == installed?.versionCode &&
                            entry.version == installed?.versionName,
                      )
                      .firstOrNull;
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    child: ReleaseHistoryView(
                      entries: entries,
                      currentId: current?.id ?? '',
                      showHistoryLabel: current != null,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
