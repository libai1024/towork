import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/platform/android_today_widget_entry.dart';
import '../domain/workspace/workspace_commands.dart';
import 'navigation_requests.dart';
import 'routes.dart';

final androidTodayWidgetEntryProvider = Provider<void>((ref) {
  final bridge = AndroidTodayWidgetEntry();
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
