import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local/workspace_model_codec.dart';
import '../data/local/workspace_snapshot_reader.dart';
import '../data/local/workspace_command_store.dart';
import '../domain/repositories/todo_store.dart';
import '../data/repositories/category_repository.dart';
import '../domain/models/models.dart';
import '../domain/workspace/workspace_commands.dart';

class LocalTodoProjection extends TodoReadStore {
  LocalTodoProjection() : super([]);
  void _accept(List<Todo> value) => state = value;
}

class LocalCategoryProjection extends CategoryRepository {
  LocalCategoryProjection() : super(initial: []);
  @override
  set state(List<Category> value) =>
      throw StateError('Use awaited workspace commands');
  void accept(List<Category> value) => super.state = value;
}

final localWorkspaceSessionProvider = StateProvider<LocalWorkspaceSession?>(
  (ref) => null,
);

/// Holds only committed projections. The store remains authoritative.
class LocalWorkspaceSession {
  LocalWorkspaceSession(
    this.store,
    WorkspaceSnapshot initial, {
    Duration Function()? elapsed,
    this.activeOnly = false,
  }) : _elapsedOverride = elapsed {
    accept(initial);
    final source = activeOnly && store is SqliteWorkspaceCommandStore
        ? (store as SqliteWorkspaceCommandStore).watchActive()
        : store.watch();
    _subscription = source.listen(
      _receive,
      onError: (Object error) {
        // Keep the last committed workspace visible; callers can explicitly reload.
        readError = error;
      },
    );
  }
  final WorkspaceCommandStore store;
  final bool activeOnly;

  static Future<WorkspaceSnapshot> current(WorkspaceCommandStore store) =>
      store is SqliteWorkspaceCommandStore ? store.loadActive() : store.load();

  Future<void> refresh() async {
    await _receive(await (activeOnly ? current(store) : store.load()));
  }

  final Duration Function()? _elapsedOverride;
  final _uptime = Stopwatch()..start();
  Duration get _elapsed => _elapsedOverride?.call() ?? _uptime.elapsed;
  final _events = StreamController<void>.broadcast();
  Stream<void> get events => _events.stream;
  int _automaticHolds = 0;
  Duration? _quietUntil;
  bool get automaticWorkHeld => _automaticHolds > 0 || _disposed;
  Duration get automaticWorkDelay {
    final remaining = (_quietUntil ?? _elapsed) - _elapsed;
    return remaining.isNegative ? Duration.zero : remaining;
  }

  /// A confirmation sheet owns this lease until it closes. The callback is
  /// idempotent so cancellation/disposal cannot prematurely release another UI.
  void Function() holdAutomaticWork() {
    _automaticHolds++;
    _notify();
    var released = false;
    return () {
      if (released) return;
      released = true;
      _automaticHolds--;
      _notify();
    };
  }

  void _notify() {
    if (!_disposed) _events.add(null);
  }

  /// Coordinate transactional chat writes without separating their atomic journal
  /// from the business commit. Callers own the existing store transaction.
  Future<T> foreground<T>(Future<T> Function() action) async {
    final release = holdAutomaticWork();
    try {
      return await action();
    } finally {
      // Longer than the longest current (10-second) undo toast. Generation
      // must not immediately bump a series version and invalidate that undo.
      _quietUntil = _elapsed + const Duration(seconds: 15);
      release();
    }
  }

  final todos = LocalTodoProjection();
  final categories = LocalCategoryProjection();
  WorkspaceSnapshot snapshot = WorkspaceSnapshot([]);
  StreamSubscription<WorkspaceSnapshot>? _subscription;
  Object? readError;
  bool _disposed = false;

  final _pins = <String, int>{};
  final _details = <StreamSubscription<WorkspaceSnapshot>>{};

  // An active row can leave the window after a backdated edit in another
  // engine. Check only missing IDs, so a delayed read cannot evict a newer edit.
  Future<void> _receive(WorkspaceSnapshot incoming) async {
    final source = store;
    if (activeOnly && source is SqliteWorkspaceCommandStore && !_disposed) {
      final missing = snapshot.todos
          .where(
            (e) =>
                !incoming.entities.containsKey(e.key) &&
                !_pins.containsKey(e.id),
          )
          .map((e) => e.id)
          .toList();
      if (missing.isNotEmpty) {
        try {
          final reader = WorkspaceSnapshotReader(source.db);
          for (var i = 0; i < missing.length; i += 400) {
            accept(
              WorkspaceSnapshotReader.decode(
                await reader.todosById(missing.skip(i).take(400)).get(),
              ),
            );
          }
        } catch (error) {
          readError = error;
          return;
        }
      }
    }
    accept(incoming);
  }

  // A sheet leases one historic record. Keep edits and deletion visible until
  // its last viewer closes, then drop it unless it returned to the active set.
  Future<void Function()> pinTodo(String id) async {
    final source = store;
    if (!activeOnly || source is! SqliteWorkspaceCommandStore || _disposed) {
      return () {};
    }
    final query = WorkspaceSnapshotReader(source.db).todosById([id]);
    final initial = WorkspaceSnapshotReader.decode(await query.get());
    if (_disposed) return () {};
    _pins[id] = (_pins[id] ?? 0) + 1;
    accept(initial);
    final subscription = query
        .watch()
        .map(WorkspaceSnapshotReader.decode)
        .listen(
          accept,
          onError: (Object error) {
            readError = error;
          },
        );
    _details.add(subscription);
    return () {
      if (!_details.remove(subscription)) return;
      unawaited(subscription.cancel());
      if (_pins[id] == 1) {
        _pins.remove(id);
      } else {
        _pins[id] = _pins[id]! - 1;
      }
      accept(WorkspaceSnapshot([]));
    };
  }

  void accept(WorkspaceSnapshot incoming) {
    if (_disposed) return;
    final merged = {...snapshot.entities};
    var changed = readError != null;
    var todosChanged = changed, categoriesChanged = changed;
    final source = store;
    final cutoff = activeOnly && source is SqliteWorkspaceCommandStore
        ? source.recentCutoff
        : null;
    if (cutoff != null) {
      merged.removeWhere((_, e) {
        if (_isHistory(e, cutoff)) {
          changed = todosChanged = true;
          return true;
        }
        return false;
      });
    }
    for (final e in incoming.entities.values) {
      final prior = merged[e.key];
      if (prior != null && prior.version > e.version) continue;
      if (cutoff != null && _isHistory(e, cutoff)) {
        if (merged.remove(e.key) != null) changed = todosChanged = true;
        continue;
      }
      if (prior?.version == e.version &&
          e.kind == WorkspaceEntityKind.todo &&
          prior?.data['cancelled_at'] == null &&
          e.data['cancelled_at'] != null) {
        changed = true;
      }
      if (merged[e.key]?.version != e.version &&
          (merged[e.key]?.version ?? 0) <= e.version) {
        changed = true;
      }
      if (prior?.version != e.version ||
          prior?.data['cancelled_at'] != e.data['cancelled_at']) {
        if (e.kind == WorkspaceEntityKind.todo) todosChanged = true;
        if (e.kind == WorkspaceEntityKind.category) categoriesChanged = true;
      }
      if ((merged[e.key]?.version ?? 0) <= e.version) merged[e.key] = e;
    }
    if (!changed) return;
    snapshot = WorkspaceSnapshot(merged.values);
    readError = null;
    // Both lists are assigned synchronously before Flutter's next frame.
    if (categoriesChanged) {
      categories.accept(
        snapshot.categories.map(workspaceCategory).toList()..sort(
          (a, b) => a.sortOrder == b.sortOrder
              ? a.id.compareTo(b.id)
              : a.sortOrder.compareTo(b.sortOrder),
        ),
      );
    }
    if (todosChanged) {
      todos._accept(
        snapshot.todos.map(workspaceTodo).toList()..sort(
          (a, b) => b.createdAt == a.createdAt
              ? a.id.compareTo(b.id)
              : b.createdAt.compareTo(a.createdAt),
        ),
      );
    }
    _notify();
  }

  bool _isHistory(WorkspaceEntity e, int cutoff) {
    if (e.kind != WorkspaceEntityKind.todo || _pins.containsKey(e.id)) {
      return false;
    }
    final date = switch (e.data['status']) {
      'done' => e.data['completed_at'],
      'cancelled' => e.data['cancelled_at'],
      _ => null,
    };
    final closed = const ['done', 'cancelled'].contains(e.data['status']);
    final end =
        e.deletedAt ??
        (date is String ? DateTime.tryParse(date) : null) ??
        (closed ? e.updatedAt : null);
    return end != null && end.microsecondsSinceEpoch < cutoff;
  }

  Future<WorkspaceReceipt> execute(WorkspaceCommand command) async {
    Future<WorkspaceReceipt> apply() async {
      final receipt = await store.execute(command);
      accept(WorkspaceSnapshot(receipt.affected));
      return receipt;
    }

    return command.source == 'system' ? apply() : foreground(apply);
  }

  Future<void> undo(String id, String undoId) async {
    await foreground(() async {
      final receipt = await store.undo(id, operationId: undoId);
      accept(WorkspaceSnapshot(receipt.affected));
    });
  }

  Future<void> dispose() async {
    _disposed = true;
    await _subscription?.cancel();
    await Future.wait(_details.map((s) => s.cancel()));
    _details.clear();
    await _events.close();
    // Projections are owned/disposed by their scoped Riverpod providers.
  }
}
