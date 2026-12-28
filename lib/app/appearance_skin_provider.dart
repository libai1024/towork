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
    AsyncNotifierProvider<AppearanceController<AppearanceSkin>, AppearanceSkin>(
      () => AppearanceController(appearanceSkinStoreProvider),
    );

final currentAppearanceSkinProvider = Provider<AppearanceSkin>(
  (ref) =>
      ref.watch(appearanceSkinProvider).valueOrNull ?? AppearanceSkin.standard,
);

/// Only a dedicated comparison build exposes the alternate light palette.
/// A normal upgrade ignores the experiment even when its preference remains.
final lightPreviewBuildProvider = Provider<bool>(
  (ref) => const bool.fromEnvironment('TOWORK_LIGHT_PREVIEW'),
);

final whitePreviewStoreProvider = Provider<AppearanceSettingStore<bool>>(
  (ref) => SharedWhitePreviewStore(),
);

final whitePreviewProvider =
    AsyncNotifierProvider<AppearanceController<bool>, bool>(
      () => AppearanceController(whitePreviewStoreProvider),
    );

final whiteLightEnabledProvider = Provider<bool>(
  (ref) =>
      ref.watch(lightPreviewBuildProvider) &&
      (ref.watch(whitePreviewProvider).valueOrNull ?? true),
);

/// Read the same providers the main window and Quick Ask will watch.
/// Cosmetic storage can be unavailable independently of the workspace.
Future<void> prepareAppearance(WidgetRef ref) async {
  Future<void> load(Future<void> Function() read) async {
    try {
      await read();
    } catch (_) {
      // The UI providers supply their own fallbacks for failed reads.
    }
  }

  await Future.wait<void>([
    load(() async {
      final skin = await ref.read(appearanceSkinProvider.future);
      if (skin == AppearanceSkin.winterPlush) await ReferenceFelt.prepare();
    }),
    if (ref.read(lightPreviewBuildProvider))
      load(() async {
        await ref.read(whitePreviewProvider.future);
      }),
  ]).timeout(const Duration(seconds: 1), onTimeout: () => const []);
}

/// A retained Quick Ask engine cannot observe another engine's preferences
/// via SQLite. Refresh both cosmetic settings when its window returns.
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
      if (ref.exists(whitePreviewProvider)) {
        unawaited(ref.read(whitePreviewProvider.notifier).refresh());
      }
    },
  );
  ref.onDispose(listener.dispose);
});

class AppearanceController<T> extends AsyncNotifier<T> {
  AppearanceController(this._source);
  final Provider<AppearanceSettingStore<T>> _source;
  Future<void> _pending = Future.value();
  int _epoch = 0;

  @override
  Future<T> build() {
    ref.onDispose(() => _epoch++);
    final initial = ref.watch(_source).load();
    _pending = initial.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return initial;
  }

  Future<void> select(T choice) => _ordered((store) async {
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

  Future<void> _ordered(Future<T> Function(AppearanceSettingStore<T>) work) {
    final store = ref.read(_source);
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
