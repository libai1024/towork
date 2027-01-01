import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/platform/device_time_zone.dart';

/// Injectable wall time shared by time-dependent workspace projections.
final workspaceNowProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Injectable IANA timezone lookup shared by reports, cards, and notifications.
final workspaceTimeZoneProvider = Provider<Future<String> Function()>(
  (ref) => readDeviceTimeZone,
);

final workspaceClockProvider =
    StateNotifierProvider.autoDispose<WorkspaceClock, WorkspaceTime>((ref) {
      final clock = WorkspaceClock(now: ref.watch(workspaceNowProvider));
      // Disposal is deferred until the next frame. Stop the tick as soon as
      // the last view leaves, even in a long-lived external provider scope.
      ref.onCancel(clock._pause);
      ref.onResume(clock._resume);
      return clock;
    });

class WorkspaceTime {
  const WorkspaceTime({required this.now, required this.isActive});
  final DateTime now;
  final bool isActive;
}

/// Invalidates relative dates at minute boundaries and after app resumption.
/// Only exists while a time-dependent view is listening to its provider.
class WorkspaceClock extends StateNotifier<WorkspaceTime>
    with WidgetsBindingObserver {
  factory WorkspaceClock({DateTime Function()? now, WidgetsBinding? binding}) =>
      WorkspaceClock._(now ?? DateTime.now, binding ?? WidgetsBinding.instance);

  WorkspaceClock._(this._now, this._binding)
    : super(
        WorkspaceTime(
          now: _now(),
          isActive: _isActive(_binding.lifecycleState),
        ),
      ) {
    _binding.addObserver(this);
    _schedule();
  }

  final DateTime Function() _now;
  final WidgetsBinding _binding;
  Timer? _timer;
  bool _observed = true;

  void _pause() {
    _observed = false;
    _timer?.cancel();
  }

  void _resume() {
    _observed = true;
    // A new listener can attach during build. Publish fresh time only after
    // that build, and skip it if the listener has already been removed.
    scheduleMicrotask(() {
      if (_observed && mounted && state.isActive) refresh();
    });
  }

  static bool _isActive(AppLifecycleState? lifecycle) =>
      lifecycle == null ||
      lifecycle == AppLifecycleState.resumed ||
      lifecycle == AppLifecycleState.inactive;

  void refresh() {
    if (!mounted) return;
    state = WorkspaceTime(now: _now(), isActive: state.isActive);
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (!_observed || !state.isActive) return;
    final now = state.now;
    final elapsedInMinute = Duration(
      seconds: now.second,
      milliseconds: now.millisecond,
      microseconds: now.microsecond,
    );
    _timer = Timer(const Duration(minutes: 1) - elapsedInMinute, refresh);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    this.state = WorkspaceTime(now: _now(), isActive: _isActive(state));
    _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _binding.removeObserver(this);
    super.dispose();
  }
}
