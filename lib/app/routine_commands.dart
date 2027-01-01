import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/recurrence/recurrence_plans.dart';
import '../domain/workspace/workspace_commands.dart';
import 'local_workspace_session.dart';
import 'workspace_clock.dart';
import 'workspace_ui_commands.dart';

final routineCommandsProvider = Provider<RoutineCommands?>((ref) {
  final session = ref.watch(localWorkspaceSessionProvider);
  if (session == null) return null;
  return RoutineCommands(session, clock: ref.watch(workspaceNowProvider));
});

class RoutineCommands {
  RoutineCommands(this.session, {required this.clock});

  final LocalWorkspaceSession session;
  final DateTime Function() clock;

  DateTime _through() => clock().toUtc().add(const Duration(days: 90));

  Future<WorkspaceSnapshot> _authoritative() async =>
      session.activeOnly ? session.store.load() : session.snapshot;

  Future<UiWorkspaceChange<WorkspaceReceipt>> _run(
    WorkspaceCommand Function(RecurrencePlans plans) build,
  ) async {
    final snapshot = await _authoritative();
    final command = build(RecurrencePlans(snapshot, now: clock().toUtc()));
    final receipt = await session.execute(command);
    final undoId = newWorkspaceId('undo');
    return UiWorkspaceChange(
      receipt,
      () => session.undo(receipt.changesetId, undoId),
    );
  }

  Future<UiWorkspaceChange<WorkspaceReceipt>> pause(
    String seriesId, {
    required int fromIndex,
    int? untilIndex,
  }) => _run(
    (p) => p.pause(
      seriesId,
      fromIndex: fromIndex,
      untilIndex: untilIndex,
      operationId: newWorkspaceId('pause'),
    ),
  );

  Future<UiWorkspaceChange<WorkspaceReceipt>> resume(
    String seriesId, {
    int? fromIndex,
  }) => _run(
    (p) => p.resume(
      seriesId,
      fromIndex: fromIndex,
      through: _through(),
      operationId: newWorkspaceId('resume'),
    ),
  );

  Future<UiWorkspaceChange<WorkspaceReceipt>> skip(
    String seriesId, {
    required int occurrenceIndex,
    String reason = 'manual',
  }) => _run(
    (p) => p.skip(
      seriesId,
      occurrenceIndex: occurrenceIndex,
      reason: reason,
      through: _through(),
      operationId: newWorkspaceId('skip'),
    ),
  );

  Future<UiWorkspaceChange<WorkspaceReceipt>> updatePolicy(
    String seriesId, {
    Object? group = keepRoutineField,
    RoutineCatchUp? catchUp,
    int? leadDays,
  }) => _run(
    (p) => p.updateRoutine(
      seriesId,
      group: group,
      catchUp: catchUp,
      leadDays: leadDays,
      through: _through(),
      operationId: newWorkspaceId('routine'),
    ),
  );

  Future<UiWorkspaceChange<WorkspaceReceipt>> editFuture(
    String seriesId, {
    required int fromIndex,
    required Map<String, Object?> patch,
  }) => _run(
    (p) => p.editSeriesFrom(
      seriesId,
      fromIndex: fromIndex,
      patch: patch,
      through: _through(),
      operationId: newWorkspaceId('repeat'),
    ),
  );
}
