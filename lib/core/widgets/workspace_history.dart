import 'package:flutter/widgets.dart';

/// Local overlays do not push a Navigator route. Announce both changes in
/// local history so Android can send predictive Back to the nested Navigator.
LocalHistoryEntry addWorkspaceHistory(
  ModalRoute<Object?> route, {
  required VoidCallback onRemove,
}) {
  void notify() {
    // Removal can coincide with reparenting, route replacement or disposal.
    // Use the current route state and let ancestor navigators contribute.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!route.isCurrent) return;
      final origin = route.subtreeContext;
      if (origin == null || !origin.mounted) return;
      NavigationNotification(canHandlePop: route.willHandlePopInternally)
          .dispatch(origin);
    });
  }

  final entry = LocalHistoryEntry(
    impliesAppBarDismissal: false,
    onRemove: () {
      notify();
      onRemove();
    },
  );
  route.addLocalHistoryEntry(entry);
  notify();
  return entry;
}
