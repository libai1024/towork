import '../domain/reports/report_documents.dart';
import '../domain/workspace/workspace_commands.dart';
import 'local_workspace_session.dart';

class ReportCarryCommands {
  const ReportCarryCommands(this.session, this.endAt);
  final int endAt;
  final LocalWorkspaceSession session;

  Future<ReportCarry?> refresh(String id) async {
    final todo = (await session.store.load()).find(
      WorkspaceEntityKind.todo,
      id,
    );
    if (todo == null ||
        todo.isDeleted ||
        !{'pending', 'inProgress'}.contains(todo.data['status'])) {
      return null;
    }
    final due = DateTime.tryParse(todo.data['due_at'] as String? ?? '');
    if (due == null || due.microsecondsSinceEpoch >= endAt) return null;
    return ReportCarry(todo.id, todo.data['title']! as String, todo.version);
  }

  // Date-only choices follow the same 18:00 convention as the task editor.
  Future<Future<void> Function()> apply(
    ReportCarry displayed, {
    DateTime? moveTo,
  }) async {
    final live = await refresh(displayed.id);
    if (live == null || live.version != displayed.version) {
      throw const WorkspaceFailure(WorkspaceFailureCode.versionConflict);
    }
    final id = newWorkspaceId('carry');
    await session.execute(
      WorkspaceCommand(
        operationId: id,
        actions: [
          WorkspaceMutation(
            actionId: 'carry',
            kind: WorkspaceEntityKind.todo,
            entityId: displayed.id,
            expectedVersion: displayed.version,
            mutation: WorkspaceMutationKind.update,
            patch: moveTo == null
                ? {'status': 'cancelled'}
                : {
                    'due_at': DateTime(
                      moveTo.year,
                      moveTo.month,
                      moveTo.day,
                      18,
                    ).toUtc().toIso8601String(),
                  },
          ),
        ],
      ),
    );
    final undoId = newWorkspaceId('undo');
    return () => session.undo(id, undoId);
  }
}
