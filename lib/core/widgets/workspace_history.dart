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

/// An in-page panel occupies a back-stack entry only while it is visible.
/// Layout changes can replace an overlay with a persistent panel.
class WorkspaceOverlayBack extends StatefulWidget {
  const WorkspaceOverlayBack({
    super.key,
    required this.onClose,
    required this.child,
  });

  final VoidCallback onClose;
  final Widget child;

  @override
  State<WorkspaceOverlayBack> createState() => _WorkspaceOverlayBackState();
}

class _WorkspaceOverlayBackState extends State<WorkspaceOverlayBack> {
  LocalHistoryEntry? _entry;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route == null) return;
      _entry = addWorkspaceHistory(
        route,
        onRemove: () {
          if (_entry == null) return;
          _entry = null;
          widget.onClose();
        },
      );
    });
  }

  @override
  void dispose() {
    final entry = _entry;
    _entry = null;
    entry?.remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
