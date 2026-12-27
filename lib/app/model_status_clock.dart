import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/settings/model_accounts.dart';
import 'workspace_clock.dart';

/// Only subscribe to elapsed time when an account has an upcoming change.
/// Take a fresh wall time on every build, including the first frame of a menu
/// opened between two ticks of an already-running workspace clock.
DateTime watchModelStatusTime(WidgetRef ref, Iterable<ModelAccount> accounts) {
  final readNow = ref.watch(workspaceNowProvider);
  final now = readNow().toUtc();
  DateTime? next;
  void consider(DateTime? deadline) {
    if (deadline != null &&
        deadline.isAfter(now) &&
        (next == null || deadline.isBefore(next!))) {
      next = deadline;
    }
  }

  for (final account in accounts) {
    if (!account.hasCredential) continue;
    consider(account.cooldownUntil);
    final quota = account.quota;
    if (quota == null) continue;
    for (final window in quota.windows) {
      consider(window.resetAt);
    }
  }
  final deadline = next;
  if (deadline == null) return now;
  final pulse = ref.watch(workspaceClockProvider);
  if (pulse.isActive &&
      deadline.difference(now) < const Duration(minutes: 1) &&
      ref.watch(_expired(deadline.toUtc()))) {
    return readNow().toUtc();
  }
  return now;
}

/// A sub-minute reset can happen before the next clock tick. Share a single
/// wake-up for the same deadline across the drawer, model menu and settings.
final _expired = Provider.autoDispose.family<bool, DateTime>((ref, deadline) {
  final readNow = ref.watch(workspaceNowProvider);
  if (!deadline.isAfter(readNow())) return true;
  Timer? timer;
  void cancel() => timer?.cancel();
  void arm() {
    cancel();
    timer = Timer(deadline.difference(readNow()), ref.invalidateSelf);
  }

  arm();
  ref.onCancel(cancel);
  ref.onResume(arm);
  ref.onDispose(cancel);
  return false;
});
