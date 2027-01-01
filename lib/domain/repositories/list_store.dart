import 'dart:collection';

typedef StoreListener<S> = void Function(S state);
typedef RemoveStoreListener = void Function();

final class _StoreListenerEntry<S>
    extends LinkedListEntry<_StoreListenerEntry<S>> {
  _StoreListenerEntry(this.listener);

  final StoreListener<S> listener;
}

/// Pure-Dart observable state contract for domain repositories.
///
/// Application composition bridges snapshots into Riverpod `Notifier` state
/// without coupling `lib/domain/` to Flutter or Riverpod packages.
abstract class ValueStore<S> {
  ValueStore(this._state);

  S _state;
  bool _mounted = true;
  final LinkedList<_StoreListenerEntry<S>> _listeners =
      LinkedList<_StoreListenerEntry<S>>();

  /// Whether [dispose] has not yet been called.
  bool get mounted => _mounted;

  /// Number of currently active listener subscriptions (0 after [dispose]).
  int get activeListenerCount => _listeners.length;

  /// Whether at least one listener is currently subscribed.
  bool get hasListeners => _listeners.isNotEmpty;

  S get state {
    assert(_mounted, 'Tried to use $runtimeType after dispose was called.');
    return _state;
  }

  S get snapshot => state;

  bool updateShouldNotify(S old, S current) => !identical(old, current);

  set state(S value) {
    if (!_mounted) {
      throw StateError('Tried to use $runtimeType after dispose was called.');
    }
    final previous = _state;
    _state = value;
    if (!updateShouldNotify(previous, value)) return;
    for (final entry in _listeners.toList(growable: false)) {
      if (entry.list != null) {
        entry.listener(value);
      }
    }
  }

  RemoveStoreListener addListener(
    StoreListener<S> listener, {
    bool fireImmediately = true,
  }) {
    if (!_mounted) {
      throw StateError('Tried to use $runtimeType after dispose was called.');
    }
    final entry = _StoreListenerEntry<S>(listener);
    _listeners.add(entry);
    if (fireImmediately) {
      try {
        listener(_state);
      } catch (_) {
        if (entry.list != null) entry.unlink();
        rethrow;
      }
    }
    return () {
      if (entry.list != null) {
        entry.unlink();
      }
    };
  }

  void dispose() {
    if (!_mounted) return;
    _listeners.clear();
    _mounted = false;
  }
}

/// Pure-Dart repository contract with immutable collection snapshots.
abstract class ListStore<T> extends ValueStore<List<T>> {
  ListStore(Iterable<T> initial) : super(List<T>.unmodifiable(initial));

  @override
  set state(List<T> value) => super.state = List<T>.unmodifiable(value);
}
