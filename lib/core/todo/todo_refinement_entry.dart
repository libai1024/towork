import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/capture/quick_capture_service.dart';
import '../../app/capture/quick_capture_session_controller.dart';
import '../../app/local_workspace_session.dart';
import '../../app/providers.dart';
import '../../app/todo/todo_refinement_service.dart';
import '../../domain/capture/capture_models.dart';
import '../../domain/models/todo.dart';
import '../../domain/todo/todo_refinement.dart';
import '../widgets/app_button.dart';
import 'todo_field_row.dart';
import 'todo_refinement_sheet.dart';

/// Opens the optional refinement sheet for a saved [Todo] from task detail,
/// binding any quick-capture `captureId` and `operationId` when present.
Future<TodoRefinementAdoptionResult?> openTodoRefinementFromDetail(
  BuildContext context,
  WidgetRef ref,
  Todo todo,
) async {
  final latest = ref.read(todoListProvider.notifier).byId(todo.id) ?? todo;
  if (latest.status == TodoStatus.done ||
      latest.status == TodoStatus.cancelled) {
    return null;
  }
  CaptureTrace? trace;
  if (ref.read(localWorkspaceSessionProvider) != null) {
    try {
      trace = await ref
          .read(quickCaptureServiceProvider)
          .traceForTodo(latest.id);
    } on Object {
      trace = null;
    }
  }
  if (!context.mounted) return null;
  final target = CaptureRefinementTarget(
    captureId: trace?.captureId ?? '',
    operationId: trace?.operationId ?? '',
    items: [
      CaptureRefinementItem(
        todoId: latest.id,
        expectedVersion: latest.version,
        title: latest.title,
        dueAt: latest.dueAt,
        categoryId: latest.categoryId,
      ),
    ],
  );
  return showTodoRefinementSheet(context, target: target);
}

/// Production task-detail entry row rendered in [TodoDetailSheet].
class TodoDetailRefinementRow extends ConsumerWidget {
  const TodoDetailRefinementRow({
    super.key,
    required this.todo,
    required this.onOpen,
  });

  final Todo todo;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(todoRefinementAvailableProvider)) {
      return const SizedBox.shrink();
    }
    if (todo.status == TodoStatus.done || todo.status == TodoStatus.cancelled) {
      return const SizedBox.shrink();
    }
    final s = context.strings;
    return TodoFieldRow(
      key: const ValueKey('todo-detail-refine-entry'),
      icon: LucideIcons.sparkles,
      label: s.todoRefineTitle,
      value: s.todoRefineEntryValue,
      onTap: onOpen,
    );
  }
}

/// Standalone entry button for committed V1 quick-capture result cards.
class QuickCaptureRefinementAction extends ConsumerWidget {
  const QuickCaptureRefinementAction({
    super.key,
    required this.committed,
    this.undone = false,
    this.onAdopted,
  });

  final QuickCaptureCommitResult committed;
  final bool undone;
  final ValueChanged<TodoRefinementAdoptionResult>? onAdopted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(todoListProvider);
    if (undone || !ref.watch(todoRefinementAvailableProvider)) {
      return const SizedBox.shrink();
    }
    final liveTarget = committed.liveRefinementTarget(
      ref.read(todoListProvider.notifier),
    );
    if (liveTarget == null) return const SizedBox.shrink();
    return AppButton(
      key: ValueKey('quick-capture-refine-${committed.captureId}'),
      label: context.strings.todoRefineTitle,
      icon: LucideIcons.sparkles,
      type: AppButtonType.chip,
      maxLabelLines: null,
      onPressed: () async {
        final refreshed = committed.liveRefinementTarget(
          ref.read(todoListProvider.notifier),
        );
        if (refreshed == null || !context.mounted) return;
        final result = await showTodoRefinementSheet(
          context,
          target: refreshed,
        );
        if (result != null) onAdopted?.call(result);
      },
    );
  }
}

/// Listener wrapper that opens [showTodoRefinementSheet] whenever
/// [captureRefinementGatewayProvider] forwards a [CaptureRefinementTarget].
class CaptureRefinementSheetHost extends ConsumerWidget {
  const CaptureRefinementSheetHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<CaptureRefinementTarget?>(
      pendingCaptureRefinementTargetProvider,
      (_, next) {
        if (next == null) return;
        final claimed = ref
            .read(pendingCaptureRefinementTargetProvider.notifier)
            .claim();
        if (claimed == null || !context.mounted) return;
        unawaited(showTodoRefinementSheet(context, target: claimed));
      },
    );
    return child;
  }
}

/// Turn-key UI getters for V1 quick-capture result surfaces.
extension QuickCaptureResultRefinementUiX on QuickCaptureCommitResult {
  Widget get refinementEntryButton =>
      QuickCaptureRefinementAction(committed: this);
}

extension QuickCaptureSessionRefinementUiX on QuickCaptureSessionState {
  Widget? get refinementEntryWidget => canRefineCommitted
      ? QuickCaptureRefinementAction(committed: committed!, undone: undone)
      : null;
}
