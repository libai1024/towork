import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef NavigationGuard = FutureOr<bool> Function();
typedef _Request = ({String location, void Function()? accepted});

/// Platform entry points submit destinations without depending on a router.
/// Wait for the shell at cold start. Only replace a page after its editors
/// agree to leave, including a session change accompanying a handoff.
class AppNavigationRequests {
  void Function(String location)? _handler;
  Object? Function()? _page;
  bool Function(String location, Object? page)? _preservesPage;
  final _pending = <_Request>[];
  // Associate a pageless editor with the page that opened it. A second
  // reminder replaces the tasks page only, not forms in earlier history.
  final _guards = <NavigationGuard, Object?>{};
  Object? _checking;
  _Request? _latest;

  void Function() guard(NavigationGuard check) {
    _guards[check] = _page?.call();
    return () => _guards.remove(check);
  }

  void go(String location, {void Function()? onAccepted}) {
    final request = (location: location, accepted: onAccepted);
    if (_handler == null) {
      _pending.add(request);
    } else if (_checking != null) {
      _latest = request;
    } else {
      unawaited(_deliver(request));
    }
  }

  Future<void> _deliver(_Request request) async {
    final handler = _handler;
    if (handler == null) return;
    final check = _checking = Object();
    try {
      for (final entry in _guards.entries.toList().reversed) {
        if (!_guards.containsKey(entry.key) ||
            _preservesPage?.call(request.location, entry.value) == true) {
          continue;
        }
        final result = entry.key();
        final allowed = result is bool ? result : await result;
        if (!identical(_checking, check)) return;
        if (!allowed) {
          _latest = null;
          return;
        }
      }
    } finally {
      if (identical(_checking, check)) _checking = null;
    }
    // Only the newest reminder matters if several arrive during a save.
    // Recheck it independently. Approval never transfers to another action.
    final latest = _latest;
    _latest = null;
    if (latest != null) {
      await _deliver(latest);
      return;
    }
    request.accepted?.call();
    handler(request.location);
  }

  void attach(
    void Function(String location) handler, {
    Object? Function()? currentPage,
    bool Function(String location, Object? page)? preservesPage,
  }) {
    _checking = null;
    _latest = null;
    _handler = handler;
    _page = currentPage;
    _preservesPage = preservesPage;
    final queued = List<_Request>.of(_pending);
    _pending.clear();
    for (final request in queued) {
      go(request.location, onAccepted: request.accepted);
    }
  }

  void detach(void Function(String location) handler) {
    if (_handler == handler) {
      _checking = null;
      _latest = null;
      _handler = null;
      _page = null;
      _preservesPage = null;
    }
  }
}

final appNavigationRequestsProvider = Provider<AppNavigationRequests>(
  (ref) => AppNavigationRequests(),
);
