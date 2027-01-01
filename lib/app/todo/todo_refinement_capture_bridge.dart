import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/capture/capture_models.dart';
import '../../domain/models/todo.dart';
import '../../domain/repositories/todo_store.dart';
import '../capture/quick_capture_service.dart';
import '../capture/quick_capture_session_controller.dart';

/// Queue bridge implementing V1's [CaptureRefinementGateway] contract so
/// [captureRefinementGatewayProvider] can trigger UI presentation cleanly.
class PendingCaptureRefinementNotifier
    extends StateNotifier<CaptureRefinementTarget?> {
  PendingCaptureRefinementNotifier() : super(null);

  void request(CaptureRefinementTarget target) {
    if (target.items.isEmpty) return;
    state = target;
  }

  CaptureRefinementTarget? claim() {
    final current = state;
    state = null;
    return current;
  }
}

final pendingCaptureRefinementTargetProvider =
    StateNotifierProvider<
      PendingCaptureRefinementNotifier,
      CaptureRefinementTarget?
    >((_) => PendingCaptureRefinementNotifier());

class TodoCaptureRefinementBridge implements CaptureRefinementGateway {
  const TodoCaptureRefinementBridge(this._notifier);
  final PendingCaptureRefinementNotifier _notifier;

  @override
  Future<void> requestRefinement(CaptureRefinementTarget target) async {
    _notifier.request(target);
  }
}

final todoCaptureRefinementBridgeProvider = Provider<CaptureRefinementGateway>(
  (ref) => TodoCaptureRefinementBridge(
    ref.watch(pendingCaptureRefinementTargetProvider.notifier),
  ),
);

/// Read-only extensions on V1 quick-capture state for V2.2 hookup without
/// editing V1 capture files.
extension QuickCaptureCommitRefinementX on QuickCaptureCommitResult {
  /// Builds a live [CaptureRefinementTarget] from currently active committed
  /// tasks in [todoReader] while keeping [captureId] and [operationId] intact.
  CaptureRefinementTarget? liveRefinementTarget(TodoReadStore todoReader) {
    final items = <CaptureRefinementItem>[];
    for (final committedTodo in todos) {
      final current = todoReader.byId(committedTodo.id) ?? committedTodo;
      if (current.status == TodoStatus.done ||
          current.status == TodoStatus.cancelled) {
        continue;
      }
      items.add(
        CaptureRefinementItem(
          todoId: current.id,
          expectedVersion: current.version,
          title: current.title,
          dueAt: current.dueAt,
          categoryId: current.categoryId,
        ),
      );
    }
    if (items.isEmpty) return null;
    return CaptureRefinementTarget(
      captureId: captureId,
      operationId: operationId,
      items: items,
    );
  }
}

extension QuickCaptureSessionRefinementX on QuickCaptureSessionState {
  bool get canRefineCommitted =>
      phase == QuickCapturePhase.committed &&
      !undone &&
      committed != null &&
      committed!.todos.isNotEmpty;

  CaptureRefinementTarget? get committedRefinementTarget =>
      canRefineCommitted ? committed!.refinementTarget : null;
}
