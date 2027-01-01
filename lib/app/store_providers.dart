import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/repositories/list_store.dart';

final Expando<Provider<Object?>> _storeViews = Expando<Provider<Object?>>(
  'storeView',
);

/// Riverpod [Notifier] adapter that owns a pure-Dart [ValueStore] and forwards
/// its immutable snapshots through a single managed subscription.
class StoreStateNotifier<StoreT extends ValueStore<State>, State>
    extends Notifier<State> {
  StoreStateNotifier(this._create);

  final StoreT Function(Ref ref) _create;
  StoreT? _current;

  StoreT get currentStore => _current!;

  @override
  State build() {
    final next = _create(ref);
    _current = next;
    final detach = next.addListener(
      (value) => state = value,
      fireImmediately: false,
    );
    ref.onDispose(detach);
    ref.onDispose(next.dispose);
    return next.snapshot;
  }
}

/// Application-layer composition handle for a pure-Dart [ValueStore].
///
/// Consumers watch the provider directly for immutable state snapshots and read
/// [notifier] for the underlying domain contract without bringing Riverpod into
/// `lib/domain/`.
extension type StoreProvider<StoreT extends ValueStore<State>, State>._(
  NotifierProvider<StoreStateNotifier<StoreT, State>, State> _provider,
) implements ProviderBase<State> {
  factory StoreProvider(StoreT Function(Ref ref) create, {String? name}) {
    final state = NotifierProvider<StoreStateNotifier<StoreT, State>, State>(
      () => StoreStateNotifier<StoreT, State>(create),
      name: name,
    );
    _storeViews[state] = Provider<StoreT>((ref) {
      final adapter = ref.watch(state.notifier);
      return ref.watch(state.select((_) => adapter.currentStore));
    }, name: name == null ? null : '$name.store');
    return StoreProvider._(state);
  }

  /// Exposes the active [StoreT] contract for queries and mutations.
  Provider<StoreT> get notifier => _storeViews[_provider]! as Provider<StoreT>;

  /// Injects a test or scoped [StoreT] implementation.
  Override overrideWith(StoreT Function(Ref ref) create) =>
      _provider.overrideWith(() => StoreStateNotifier<StoreT, State>(create));
}
