import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/companion/today_count_snapshot.dart';
import 'daily_overview.dart';

/// Opt-in only at a future host boundary. Merely declaring this provider
/// neither reads permissions nor exports data.
final todayCountSnapshotProvider = Provider.autoDispose<TodayCountSnapshot>(
  (ref) => snapshotFromDailyOverview(
    ref.watch(dailyOverviewProvider((day: null, categoryId: null))),
  ),
);

TodayCountSnapshot snapshotFromDailyOverview(DailyOverview overview) {
  if (!overview.isToday) {
    throw ArgumentError('A companion snapshot must use the current day');
  }
  return TodayCountSnapshot(
    observedAt: overview.now,
    // Both include tasks due today only. The separate overdue list can
    // contain older tasks and therefore must not determine this count.
    remainingDueToday: overview.total - overview.completed.length,
  );
}
