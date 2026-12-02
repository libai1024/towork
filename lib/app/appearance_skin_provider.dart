import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/services/appearance_skin_store.dart';
import '../domain/settings/appearance_skin.dart';

final appearanceSkinStoreProvider = Provider<AppearanceSkinStore>(
  (ref) => SharedAppearanceSkinStore(),
);

final appearanceSkinProvider =
    AsyncNotifierProvider<AppearanceSkinController, AppearanceSkin>(
      AppearanceSkinController.new,
    );

final currentAppearanceSkinProvider = Provider<AppearanceSkin>(
  (ref) =>
      ref.watch(appearanceSkinProvider).valueOrNull ?? AppearanceSkin.standard,
);

class AppearanceSkinController extends AsyncNotifier<AppearanceSkin> {
  Future<void> _pending = Future.value();
  int _epoch = 0;

  @override
  Future<AppearanceSkin> build() {
    ref.onDispose(() => _epoch++);
    return ref.watch(appearanceSkinStoreProvider).load();
  }

  Future<void> select(AppearanceSkin skin) {
    final store = ref.read(appearanceSkinStoreProvider);
    final epoch = _epoch;
    final result = _pending.then((_) async {
      await store.save(skin);
      if (epoch == _epoch) state = AsyncData(skin);
    });
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}
