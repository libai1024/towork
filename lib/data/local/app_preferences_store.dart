import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/settings/app_preferences.dart';
import 'app_database.dart';

class SqliteAppPreferencesStore implements AppPreferencesStore {
  SqliteAppPreferencesStore(this.db);
  final AppDatabase db;

  Future<AppPreferenceRow?> _row() => (db.select(
    db.appPreferenceRows,
  )..where((r) => r.singletonId.equals(1))).getSingleOrNull();
  AppPreferences _decode(AppPreferenceRow row) {
    if (row.version < 1) {
      throw const PreferenceFailure(PreferenceFailureCode.invalid);
    }
    return AppPreferences.fromJson(
      (jsonDecode(row.payload) as Map).cast<String, Object?>(),
      version: row.version,
    );
  }

  @override
  Future<AppPreferences> loadOrCreate({
    String legacyInputMode = 'voice',
  }) async {
    try {
      final existing = await _row();
      if (existing != null) return _decode(existing);
      final initial = const AppPreferences().patch({
        'input_mode': legacyInputMode,
      }, nextVersion: 1);
      await db
          .into(db.appPreferenceRows)
          .insert(
            AppPreferenceRowsCompanion.insert(
              singletonId: const Value(1),
              version: 1,
              payload: jsonEncode(initial.toJson()),
            ),
            mode: InsertMode.insertOrIgnore,
          );
      return _decode((await _row())!);
    } on PreferenceFailure {
      rethrow;
    } catch (_) {
      throw const PreferenceFailure(PreferenceFailureCode.storage);
    }
  }

  /// Older Settings saved pause in the application preference snapshot,
  /// while the vault used its singleton. Preserve either recorded pause before
  /// any production surface/Agent starts, then retire the legacy true bit.
  Future<AppPreferences> adoptLegacyMemoryPause(AppPreferences loaded) async {
    if (!loaded.memoryPaused) return loaded;
    try {
      return await db.transaction(() async {
        // Start with a write statement: two engine startups must not both
        // take a read snapshot before attempting to acquire the write lock.
        // The predicate reads the live preference; a stale caller cannot
        // restore a previously adopted pause once the user resumes.
        await db.customStatement(
          "INSERT INTO local_memory_state (id, epoch, paused, updated_at) "
          "SELECT 1, 1, 1, ? FROM app_preference_rows WHERE singleton_id = 1 "
          "AND json_extract(payload, ?) = 1 "
          "ON CONFLICT(id) DO UPDATE SET epoch = local_memory_state.epoch + 1, "
          "paused = 1, updated_at = excluded.updated_at "
          "WHERE local_memory_state.paused = 0",
          [DateTime.now().microsecondsSinceEpoch, r'$.memory_paused'],
        );
        final row = await _row();
        if (row == null) {
          throw const PreferenceFailure(PreferenceFailureCode.storage);
        }
        final current = _decode(row);
        if (!current.memoryPaused) return current;
        return update({
          'memory_paused': false,
        }, expectedVersion: current.version);
      });
    } on PreferenceFailure {
      rethrow;
    } catch (_) {
      throw const PreferenceFailure(PreferenceFailureCode.storage);
    }
  }

  @override
  Future<AppPreferences> update(
    Map<String, Object?> changes, {
    required int expectedVersion,
  }) async {
    try {
      return await db.transaction(() async {
        final row = await _row();
        if (row == null || row.version != expectedVersion) {
          throw const PreferenceFailure(PreferenceFailureCode.conflict);
        }
        final updated = _decode(row)
            .patch(changes, nextVersion: expectedVersion + 1);
        final count =
            await (db.update(db.appPreferenceRows)..where(
                  (r) =>
                      r.singletonId.equals(1) &
                      r.version.equals(expectedVersion),
                ))
                .write(
                  AppPreferenceRowsCompanion(
                    version: Value(updated.version),
                    payload: Value(jsonEncode(updated.toJson())),
                  ),
                );
        if (count != 1) {
          throw const PreferenceFailure(PreferenceFailureCode.conflict);
        }
        return updated;
      });
    } on PreferenceFailure {
      rethrow;
    } catch (_) {
      throw const PreferenceFailure(PreferenceFailureCode.storage);
    }
  }
}
