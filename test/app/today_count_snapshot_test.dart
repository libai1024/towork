import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/providers.dart';
import 'package:towork/app/todo/daily_overview.dart';
import 'package:towork/app/todo/today_count_snapshot_provider.dart';
import 'package:towork/app/workspace_clock.dart';
import 'package:towork/data/repositories/todo_repository.dart';
import 'package:towork/domain/companion/today_count_snapshot.dart';
import 'package:towork/domain/models/todo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 2, 15);

  Todo task(
    String id, {
    DateTime? due,
    TodoStatus status = TodoStatus.pending,
  }) => Todo(
    id: id,
    title: 'fixture title with ID $id',
    note: 'fixture note',
    dueAt: due,
    status: status,
    createdAt: now,
  );

  final todos = [
    task('late-today', due: DateTime(2026, 12, 2, 10)),
    task(
      'later-today',
      due: DateTime(2026, 12, 2, 17),
      status: TodoStatus.inProgress,
    ),
    task('done', due: now, status: TodoStatus.done),
    task('cancelled', due: now, status: TodoStatus.cancelled),
    task('carried', due: DateTime(2026, 12, 1)),
    task('future', due: DateTime(2026, 12, 3)),
    task('undated'),
  ];

  test(
    'shared projection uses only today and serializes the exact allowlist',
    () {
      final container = ProviderContainer(
        overrides: [
          workspaceNowProvider.overrideWithValue(() => now),
          todoListProvider.overrideWith(
            (ref) => TodoRepository(initial: todos, clock: () => now),
          ),
        ],
      );
      addTearDown(container.dispose);
      final snapshot = container.read(todayCountSnapshotProvider);
      expect(snapshot.toJson(), {
        'schema_version': 1,
        'local_day': '2026-12-02',
        'generated_at_utc': now.toUtc().toIso8601String(),
        'expires_at_utc': DateTime(2026, 12, 3).toUtc().toIso8601String(),
        'remaining_due_today': 2,
      });
      final payload = jsonEncode(snapshot.toJson());
      expect(payload, isNot(contains('fixture')));
      expect(payload, isNot(contains('late-today')));
    },
  );

  test('zero is real and valid only until the next local midnight', () {
    final empty = snapshotFromDailyOverview(
      DailyOverview.from(todos: const [], day: now, now: now),
    );
    expect(empty.remainingDueToday, 0);
    expect(empty.isFreshAt(now.subtract(const Duration(seconds: 1))), isFalse);
    expect(empty.isFreshAt(DateTime(2026, 12, 2, 23, 59, 59)), isTrue);
    expect(empty.isFreshAt(DateTime(2026, 12, 3)), isFalse);
    expect(
      () => TodayCountSnapshot(observedAt: now, remainingDueToday: -1),
      throwsArgumentError,
    );
  });

  test('historical or future views cannot be exported as Today', () {
    for (final day in [DateTime(2026, 12, 1), DateTime(2026, 12, 3)]) {
      expect(
        () => snapshotFromDailyOverview(
          DailyOverview.from(todos: todos, day: day, now: now),
        ),
        throwsArgumentError,
      );
    }
  });
}
