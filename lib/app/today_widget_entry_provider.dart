import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/platform/today_widget_entry.dart';
import '../domain/workspace/workspace_commands.dart';
import 'navigation_requests.dart';
import 'routes.dart';

final todayWidgetHostProvider = Provider<TodayWidgetEntry>(
  (ref) => TodayWidgetEntry(),
);

final todayWidgetEntryProvider = Provider<void>((ref) {
  final bridge = ref.watch(todayWidgetHostProvider);
  final navigation = ref.read(appNavigationRequestsProvider);
  ref.onDispose(bridge.dispose);
  unawaited(
    bridge.start(() {
      final location = Uri(
        path: AppRoutes.todos,
        queryParameters: {'todayEntry': newWorkspaceId('widget')},
      ).toString();
      navigation.go(location);
    }),
  );
});
