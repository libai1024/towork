import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:towork/l10n/strings.dart';

import '../core/widgets/app_toast.dart';
import '../data/local/app_preferences_store.dart';
import '../domain/settings/app_preferences.dart';
import 'local_database_provider.dart';

final appPreferencesStoreProvider = FutureProvider<AppPreferencesStore>(
  (ref) async =>
      SqliteAppPreferencesStore(await ref.watch(localDatabaseProvider.future)),
);
final activePreferencesStoreProvider = StateProvider<AppPreferencesStore?>(
  (ref) => null,
);
final appPreferencesSnapshotProvider = StateProvider<AppPreferences>(
  (ref) => const AppPreferences(),
);
final appPreferencesControllerProvider = Provider<AppPreferencesController>((
  ref,
) {
  var alive = true;
  ref.onDispose(() => alive = false);
  return AppPreferencesController(
    current: () => ref.read(appPreferencesSnapshotProvider),
    store: () => ref.read(activePreferencesStoreProvider),
    publish: (value) {
      if (alive) {
        ref.read(appPreferencesSnapshotProvider.notifier).state = value;
      }
    },
  );
});

/// Ordered partial updates read the latest committed revision, so unrelated
/// switches changed in quick succession cannot overwrite one another.
class AppPreferencesController {
  AppPreferencesController({
    required this.current,
    required this.store,
    required this.publish,
  });
  final AppPreferences Function() current;
  final AppPreferencesStore? Function() store;
  final void Function(AppPreferences) publish;
  Future<void> _pending = Future.value();

  Future<AppPreferences> _ordered(Future<AppPreferences> Function() work) {
    final result = _pending.then((_) => work());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  /// The main activity and Quick Ask own different Flutter engines. Order
  /// external reads with our own saves so a late read cannot undo a save.
  Future<AppPreferences> refresh() => _ordered(_reload);

  /// Persisted manual selection owns both rows. Publish only the committed
  /// preference, never the transient state of a rolled-back transaction.
  Future<AppPreferences> selectManual(
    Future<void> Function(int version) commit,
  ) => _ordered(() async {
    final before = await _reload();
    try {
      await commit(before.version);
    } catch (_) {
      await _reload();
      rethrow;
    }
    return _reload();
  });

  Future<bool> readAutoRoute() async => (await refresh()).autoRoute;

  Future<AppPreferences> _reload() async {
    final before = current();
    final storage = store();
    if (storage == null) return before;
    final latest = await storage.loadOrCreate();
    if (latest.version == before.version) return before;
    publish(latest);
    return latest;
  }

  Future<AppPreferences> save(
    Map<String, Object?> changes, {
    int? expectedVersion,
  }) {
    final patch = Map<String, Object?>.unmodifiable(changes);
    return _ordered(() async {
      final before = current();
      if (expectedVersion != null && before.version != expectedVersion) {
        throw const PreferenceFailure(PreferenceFailureCode.conflict);
      }
      final storage = store();
      final AppPreferences after;
      if (storage == null) {
        // Isolated UI fixtures only. Production bootstrap always binds a store.
        after = before.patch(patch, nextVersion: before.version + 1);
      } else {
        try {
          after = await storage.update(patch, expectedVersion: before.version);
        } on PreferenceFailure catch (error) {
          // Expose the peer's current settings for a deliberate retry. Never
          // replay the rejected edit, which may contain a permission change.
          if (error.code == PreferenceFailureCode.conflict) await _reload();
          rethrow;
        }
      }
      publish(after);
      return after;
    });
  }
}

Future<bool> savePreferences(
  BuildContext context,
  WidgetRef ref,
  Map<String, Object?> changes,
) async {
  try {
    await ref.read(appPreferencesControllerProvider).save(changes);
    return true;
  } catch (error) {
    if (context.mounted) {
      AppToast.show(
        context,
        message:
            error is PreferenceFailure &&
                error.code == PreferenceFailureCode.conflict
            ? context.strings.settingsHaveChangedReopenAndTryAgain
            : context.strings.couldntSaveSettingsTryAgain,
      );
    }
    return false;
  }
}
