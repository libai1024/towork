import 'package:flutter/widgets.dart';

import '../../app/todo/todo_view_model.dart';
import '../../l10n/strings.dart';
import '../widgets/app_toast.dart';
import '../workspace_actions.dart';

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
        report(strings.undone);
      } catch (error) {
        report(workspaceErrorMessage(error));
      }
    },
  );
}
