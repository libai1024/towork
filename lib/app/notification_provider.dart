import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/jobs/local_job_store.dart';
import '../data/notifications/native_notification_service.dart';
import '../domain/notifications/notification_service.dart';
import 'local_database_provider.dart';
import 'local_workspace_session.dart';
import 'navigation_requests.dart';
import 'notification_coordinator.dart';
import 'notification_open_handler.dart';
import 'workspace_clock.dart';

final notificationStateProvider = StreamProvider.autoDispose<NotificationState>(
  (ref) {
    final worker = ref.watch(notificationCoordinatorProvider);
    return worker?.stream ?? const Stream.empty();
  },
);

final notificationServiceProvider = Provider<NotificationService>(
  (ref) => NativeNotificationService(),
);
final notificationCoordinatorProvider = Provider<NotificationCoordinator?>((
  ref,
) {
  if (ref.watch(localWorkspaceSessionProvider) == null) return null;
  final db = ref.watch(localDatabaseProvider).valueOrNull;
  if (db == null) return null;
  final clock = ref.watch(workspaceNowProvider);
  final deviceTimezone = ref.watch(workspaceTimeZoneProvider);
  final service = ref.watch(notificationServiceProvider);
  var disposed = false;
  final jobs = LocalJobStore(db, clock: clock);
  final openHandler = NotificationOpenHandler(
    jobs,
    clock: clock,
    isDisposed: () => disposed,
    inspectAccess: service.inspect,
    onNavigate: (location) =>
        ref.read(appNavigationRequestsProvider).go(location),
  );
  final coordinator = NotificationCoordinator(
    jobs,
    service,
    clock: clock,
    deviceTimezone: deviceTimezone,
    onOpen: (raw) => unawaited(openHandler.handle(raw)),
  );
  final lifecycle = _NotificationLifecycle(coordinator);
  ref.onDispose(() {
    disposed = true;
    lifecycle.dispose();
    coordinator.dispose();
  });
  return coordinator;
});

class _NotificationLifecycle with WidgetsBindingObserver {
  _NotificationLifecycle(this.coordinator) {
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null) {
      _lastState = state;
      coordinator.setActive(_isActive(state));
    }
  }
  final NotificationCoordinator coordinator;
  AppLifecycleState? _lastState;

  static bool _isActive(AppLifecycleState state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final previous = _lastState;
    _lastState = state;
    final active = _isActive(state);
    coordinator.setActive(active);
    if (state == AppLifecycleState.resumed &&
        previous != null &&
        previous != AppLifecycleState.resumed) {
      coordinator.request();
    }
  }

  void dispose() => WidgetsBinding.instance.removeObserver(this);
}
