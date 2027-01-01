import 'package:flutter/widgets.dart';

import '../../app/todo/async_todo_commands.dart';
import '../../app/todo/todo_view_model.dart';
import '../../domain/models/todo.dart';
import '../../l10n/strings.dart';
import '../widgets/app_toast.dart';
import '../workspace_actions.dart';
import 'todo_step_actions.dart';

Future<void> toggleTodoWithUndo(
  BuildContext context,
  AsyncTodoCommands commands,
  Todo todo, {
  bool includeTitle = false,
}) async {
  if (!await confirmRemainingSteps(context, [todo]) || !context.mounted) return;
  final mutation = await workspaceUi(
    context,
    () => commands.editSelection([todo], const TodoFieldEdit.toggleDone()),
  );
  if (!context.mounted || mutation == null) return;
  final completed = todo.status != TodoStatus.done;
  final l = context.strings;
  showTodoMutation(
    context,
    mutation,
    completed
        ? (includeTitle ? l.completedToggledone(todo.title) : l.completed)
        : (includeTitle ? l.restoredToPending : l.restored),
    completion: completed,
  );
}

/// The toast can outlive the view that issued the command. Use the captured
/// overlay and the receipt for undo without reading a disposed provider.
void showTodoMutation(
  BuildContext context,
  TodoMutation mutation,
  String message, {
  bool completion = false,
}) {
  if (mutation.count == 0) return;
  final report = AppToast.presenter(context);
  AppToast.show(
    context,
    message: message,
    completion: completion,
    duration: const Duration(seconds: 10),
    actionLabel: context.strings.undo,
    onAction: () async {
      try {
        await mutation.undo();
      } catch (error) {
        report(workspaceErrorMessage(error));
      }
    },
  );
}
