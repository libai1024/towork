import 'package:towork/l10n/strings.dart';
import 'package:flutter/cupertino.dart' show CupertinoPage;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/widgets/app_empty_state.dart';
import '../core/widgets/plush_edge.dart';
import '../core/widgets/workspace_reading_pane.dart';
import '../features/activity/activity_timeline_page.dart';
import '../features/categories/categories_page.dart';
import '../features/chat/chat_page.dart';
import '../features/data_tables/data_table_detail_page.dart';
import '../features/data_tables/data_tables_page.dart';
import '../features/data_tables/widgets/row_detail_page.dart';
import '../features/memory/memory_page.dart';
import '../features/reports/report_detail_page.dart';
import '../features/reports/reports_page.dart';
import '../features/routines/routines_page.dart';
import '../features/settings/model_accounts_page.dart';
import 'membership_sheet_page.dart';
import '../features/settings/appearance_page.dart';
import '../features/settings/assistant_preferences_page.dart';
import '../features/settings/quick_assist_settings_page.dart';
import 'model_account_sheet_page.dart';
import '../features/settings/local_profile_page.dart';
import '../features/settings/settings_page.dart';
import '../features/update/update_page.dart';
import '../features/update/version_history_page.dart';
import '../features/todo/todo_list_page.dart';
import '../features/visualization/visualization_page.dart';
import '../theme/app_spacing.dart';
import '../app/navigation_requests.dart';
import '../app/routes.dart';
import '../app/apple_distribution.dart';
import 'workspace_shell.dart';
import 'home_skin_frame.dart';
import 'startup_update_notice.dart';
import 'voice_shortcut_host.dart';

/// Null preserves GoRouter's platform-provided initial location.
final initialAppLocationProvider = Provider<String?>((ref) => null);

/// Navigation state lives with the app's ProviderScope, not the Dart process.
/// This keeps app instances and widget tests isolated and disposes listeners.
final appRouterProvider = Provider<GoRouter>((ref) {
  final router = createAppRouter(
    initialLocation: ref.read(initialAppLocationProvider),
  );
  // 应用层的跳转请求（通知点击、快捷唤醒）由路由器接管；应用层不反向
  // 依赖外壳。
  final requests = ref.read(appNavigationRequestsProvider);
  final entry = _WorkspaceEntry(router);
  final go = entry.open;
  requests.attach(
    go,
    currentPage: entry.currentPage,
    preservesPage: entry.preservesPage,
  );
  ref.onDispose(() {
    requests.detach(go);
    entry.dispose();
    router.dispose();
  });
  return router;
});

/// A reminder is a temporary visit. Keep the original chat (including its
/// scroll position) underneath and replace only a previous task destination.
class _WorkspaceEntry {
  _WorkspaceEntry(this.router);

  final GoRouter router;
  String? _pending;
  bool _scheduled = false;
  bool _disposed = false;

  bool _taskEntry(String location) {
    final uri = Uri.tryParse(location);
    return uri != null &&
        uri.path == AppRoutes.todos &&
        (uri.queryParameters.containsKey('notice') ||
            uri.queryParameters.containsKey('todayEntry'));
  }

  bool _reviewEntry(String location) {
    final uri = Uri.tryParse(location);
    return uri != null &&
        uri.path == AppRoutes.reports &&
        uri.queryParameters.containsKey('reviewMonth') &&
        uri.queryParameters.containsKey('notice');
  }

  bool _transientEntry(String location) =>
      _taskEntry(location) || _reviewEntry(location);

  Object? currentPage() => router.routerDelegate.currentConfiguration.isEmpty
      ? null
      : router.state.pageKey;

  bool preservesPage(String location, Object? page) {
    if (!_transientEntry(location)) return false;
    final targetPath = Uri.tryParse(location)?.path;
    return currentPage() != page ||
        page == null ||
        router.state.uri.path != targetPath;
  }

  void open(String location) {
    if (!_transientEntry(location)) {
      _pending = null;
      router.go(location);
      return;
    }
    // At a cold start there is no root page yet. A burst of platform intents
    // before that first frame only needs to open the most recent target.
    _pending = location;
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      final target = _pending;
      _pending = null;
      if (_disposed || target == null) return;
      if (router.routerDelegate.currentConfiguration.isEmpty) {
        open(target);
        return;
      }
      final targetPath = Uri.tryParse(target)?.path;
      if (router.state.uri.path == targetPath) {
        router.pushReplacement<void>(target);
      } else {
        router.push<void>(target);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void dispose() {
    _disposed = true;
    _pending = null;
  }
}

GoRouter createAppRouter({String? initialLocation}) => GoRouter(
  initialLocation: initialLocation,
  errorBuilder: (context, state) => const _RouteNotFoundPage(),
  routes: [
    ShellRoute(
      builder: (context, state, child) => PlushEdgeScope(
        quietInwardEdges: state.uri.path == AppRoutes.home,
        child: HomeSkinFrame(
          child: VoiceShortcutHost(
            child: StartupUpdateNotice(child: WorkspaceShell(child: child)),
          ),
        ),
      ),
      routes: [
        GoRoute(
          name: AppRouteNames.home,
          path: AppRoutes.home,
          builder: (context, state) => const ChatPage(),
        ),
        GoRoute(
          name: AppRouteNames.todos,
          path: AppRoutes.todos,
          builder: (context, state) => TodoListPage(
            notificationTodo: state.uri.queryParameters['notificationTodo'],
            notificationToken: state.uri.queryParameters['notice'],
            notificationKind: state.uri.queryParameters['notificationKind'],
            todayEntryToken: state.uri.queryParameters['todayEntry'],
            key: state.pageKey,
            categoryId: state.uri.queryParameters['categoryId'],
          ),
        ),
        GoRoute(
          name: AppRouteNames.activityTimeline,
          path: AppRoutes.activityTimeline,
          builder: (context, state) => ActivityTimelinePage(
            key: state.pageKey,
            initialUnit: state.uri.queryParameters['unit'],
            initialDate: state.uri.queryParameters['date'],
            initialCategoryId: state.uri.queryParameters['categoryId'],
          ),
        ),
        GoRoute(
          name: AppRouteNames.routines,
          path: AppRoutes.routines,
          builder: (context, state) => const RoutinesPage(),
        ),
        GoRoute(
          name: AppRouteNames.categories,
          path: AppRoutes.categories,
          builder: (context, state) => const CategoriesPage(),
        ),
        GoRoute(
          name: AppRouteNames.visualization,
          path: AppRoutes.visualization,
          builder: (context, state) => const VisualizationPage(),
        ),
        GoRoute(
          name: AppRouteNames.reports,
          path: AppRoutes.reports,
          builder: (context, state) => const ReportsPage(),
          routes: [
            GoRoute(
              name: AppRouteNames.reportDetail,
              path: ':id',
              builder: (context, state) => WorkspaceReadingPane(
                child: ReportDetailPage(
                  key: ValueKey('report-${state.pathParameters['id']}'),
                  reportId: state.pathParameters['id']!,
                ),
              ),
            ),
          ],
        ),
        GoRoute(
          name: AppRouteNames.dataTables,
          path: AppRoutes.dataTables,
          builder: (context, state) => const DataTablesPage(),
          routes: [
            GoRoute(
              name: AppRouteNames.dataTableDetail,
              path: ':id',
              builder: (context, state) => DataTableDetailPage(
                key: ValueKey('table-${state.pathParameters['id']}'),
                tableId: state.pathParameters['id']!,
              ),
              routes: [
                GoRoute(
                  name: AppRouteNames.dataRowDetail,
                  path: 'rows/:rowId',
                  builder: (context, state) => WorkspaceReadingPane(
                    child: RowDetailPage(
                      key: state.pageKey,
                      tableId: state.pathParameters['id']!,
                      rowId: state.pathParameters['rowId']!,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        GoRoute(
          name: AppRouteNames.memory,
          path: AppRoutes.memory,
          builder: (context, state) => const MemoryPage(),
        ),
        GoRoute(
          name: AppRouteNames.settings,
          path: AppRoutes.settings,
          builder: (context, state) => const SettingsPage(),
          routes: [
            GoRoute(
              name: AppRouteNames.membership,
              path: 'membership',
              redirect: (context, state) =>
                  usesAppleDistribution ? AppRoutes.settings : null,
              pageBuilder: membershipSheetPage,
            ),
            GoRoute(
              name: AppRouteNames.update,
              path: 'update',
              builder: (context, state) =>
                  Theme.of(context).platform == TargetPlatform.iOS
                  ? const VersionHistoryPage()
                  : const UpdatePage(),
            ),
            GoRoute(
              name: AppRouteNames.localProfile,
              path: 'local-profile',
              pageBuilder: (context, state) => settingsEditorSheetPage(
                context,
                state,
                barrierLabel: context.strings.closeProfile,
                child: const LocalProfilePage(),
              ),
            ),
            GoRoute(
              name: AppRouteNames.assistantPreferences,
              path: 'assistant',
              builder: (context, state) => const AssistantPreferencesPage(),
            ),
            GoRoute(
              name: AppRouteNames.quickAssist,
              path: 'quick-assist',
              // The default-assistant and launcher integrations are Android-only.
              redirect: (context, state) =>
                  Theme.of(context).platform == TargetPlatform.iOS
                  ? AppRoutes.settings
                  : null,
              builder: (context, state) => const QuickAssistSettingsPage(),
            ),
            GoRoute(
              name: AppRouteNames.modelAccounts,
              path: 'models',
              builder: (context, state) => const ModelAccountsPage(),
              routes: [
                GoRoute(
                  name: AppRouteNames.modelConnection,
                  path: 'edit',
                  pageBuilder: (context, state) =>
                      modelAccountSheetPage(context, state),
                ),
                GoRoute(
                  name: AppRouteNames.modelAccountNew,
                  path: 'new',
                  pageBuilder: (context, state) =>
                      modelAccountSheetPage(context, state, create: true),
                ),
              ],
            ),
            GoRoute(
              name: AppRouteNames.appearance,
              path: 'appearance',
              pageBuilder: (context, state) {
                if (Theme.of(context).platform == TargetPlatform.iOS &&
                    !MediaQuery.disableAnimationsOf(context)) {
                  return CupertinoPage<void>(
                    key: state.pageKey,
                    title: context.strings.appearance,
                    child: const AppearancePage(),
                  );
                }
                return CustomTransitionPage<void>(
                  key: state.pageKey,
                  transitionDuration: AppMotion.enter,
                  reverseTransitionDuration: AppMotion.exit,
                  child: const AppearancePage(),
                  transitionsBuilder: (context, animation, secondary, child) {
                    if (MediaQuery.disableAnimationsOf(context)) return child;
                    final curved = animation.drive(
                      CurveTween(curve: Curves.easeOut),
                    );
                    return SlideTransition(
                      position: Tween(
                        begin: const Offset(1, 0),
                        end: Offset.zero,
                      ).animate(curved),
                      child: FadeTransition(opacity: curved, child: child),
                    );
                  },
                );
              },
            ),
          ],
        ),
      ],
    ),
  ],
);

class _RouteNotFoundPage extends StatelessWidget {
  const _RouteNotFoundPage();

  @override
  Widget build(BuildContext context) => Scaffold(
    key: const ValueKey('route-not-found'),
    body: SafeArea(
      child: AppEmptyState(
        icon: LucideIcons.fileQuestion,
        title: context.strings.pageNotFound,
        message: context.strings.thisPageMayHaveMovedOrBeen,
        actionLabel: context.strings.backToHome,
        onAction: () => context.go(AppRoutes.home),
      ),
    ),
  );
}
