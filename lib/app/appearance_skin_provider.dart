import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/widgets/felt_face.dart';
import '../data/services/appearance_skin_store.dart';
import '../domain/settings/appearance_skin.dart';

final appearanceSkinStoreProvider = Provider<AppearanceSkinStore>(
  (ref) => SharedAppearanceSkinStore(),
);

final appearanceSkinProvider =
    AsyncNotifierProvider<AppearanceController, AppearanceSkin>(
      AppearanceController.new,
    );

final currentAppearanceSkinProvider = Provider<AppearanceSkin>(
  (ref) =>
      ref.watch(appearanceSkinProvider).valueOrNull ?? AppearanceSkin.standard,
);

/// A slow or unavailable preference store must not delay the workspace.
Future<void> prepareAppearance(WidgetRef ref) async {
  Future<void> load() async {
    final skin = await ref.read(appearanceSkinProvider.future);
    if (skin == AppearanceSkin.winterPlush) await ReferenceFelt.prepare();
  }

  try {
    await load().timeout(const Duration(seconds: 1));
  } catch (_) {
    // The default skin remains usable while the provider recovers.
  }
}

/// Refresh a retained Quick Ask window after a skin change in another engine.
final appearanceLifecycleProvider = Provider<void>((ref) {
  final listener = AppLifecycleListener(
    onStateChange: (state) {
      if (state != AppLifecycleState.resumed &&
          state != AppLifecycleState.inactive) {
        return;
      }
      if (ref.exists(appearanceSkinProvider)) {
        unawaited(ref.read(appearanceSkinProvider.notifier).refresh());
      }
    },
  );
  ref.onDispose(listener.dispose);
});

class AppearanceController extends AsyncNotifier<AppearanceSkin> {
  Future<void> _pending = Future.value();
  int _epoch = 0;

  @override
  Future<AppearanceSkin> build() {
    ref.onDispose(() => _epoch++);
    final initial = ref.watch(appearanceSkinStoreProvider).load();
    _pending = initial.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return initial;
  }

  Future<void> select(AppearanceSkin choice) => _ordered((store) async {
    await store.save(choice);
    return choice;
  });

  Future<void> refresh() async {
    try {
      await _ordered((store) => store.load());
    } catch (_) {
      // A temporary host failure must not reset a working appearance.
    }
  }

  Future<void> _ordered(
    Future<AppearanceSkin> Function(AppearanceSkinStore) work,
  ) {
    final store = ref.read(appearanceSkinStoreProvider);
    final epoch = _epoch;
    final result = _pending.then((_) async {
      final value = await work(store);
      if (epoch == _epoch && (state.hasError || state.valueOrNull != value)) {
        state = AsyncData(value);
      }
    });
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}
