import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../app/navigation_requests.dart';

/// Editors may also live in standalone sheets without an application router.
class NavigationGuardScope extends InheritedWidget {
  const NavigationGuardScope({
    super.key,
    required this.requests,
    required super.child,
  });
  final AppNavigationRequests requests;

  @override
  bool updateShouldNotify(NavigationGuardScope oldWidget) =>
      oldWidget.requests != requests;
}

/// Protect declarative navigation as well as the local PopScope gesture.
mixin GuardExternalNavigation<T extends StatefulWidget> on State<T> {
  AppNavigationRequests? _navigation;
  VoidCallback? _unregister;
  FutureOr<bool> canLeaveForNavigation();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final navigation = context
        .dependOnInheritedWidgetOfExactType<NavigationGuardScope>()
        ?.requests;
    if (identical(navigation, _navigation)) return;
    _unregister?.call();
    _navigation = navigation;
    _unregister = navigation?.guard(() {
      // A detail sheet can finish its own save, pop and invoke navigation
      // within the same callback. It is mounted until the reverse animation ends.
      if (!mounted || ModalRoute.of(context)?.isActive == false) return true;
      return canLeaveForNavigation();
    });
  }

  @override
  void dispose() {
    _unregister?.call();
    super.dispose();
  }
}
