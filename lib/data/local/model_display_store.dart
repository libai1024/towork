import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/settings/model_accounts.dart';
import 'app_database.dart';

/// Preference rows 1 and 2 hold app settings and the active endpoint.
/// Row 3 is local account presentation, keyed by account ID, never by URL.
class ModelDisplayStore {
  ModelDisplayStore(this.db);
  final AppDatabase db;

  static const _id = 3;

  Future<Map<String, ModelDisplay>> read() async {
    final row = await (db.select(
      db.appPreferenceRows,
    )..where((r) => r.singletonId.equals(_id))).getSingleOrNull();
    final result = <String, ModelDisplay>{};
    if (row == null) return result;
    try {
      final data = jsonDecode(row.payload);
      if (data is! Map<String, dynamic>) return result;
      for (final entry in data.entries) {
        final value = entry.value;
        if (value is! Map<String, dynamic>) continue;
        final icons = value['icons'];
        result[entry.key] = ModelDisplay(
          name: value['name'] is String ? value['name'] as String : '',
          icons: {
            if (icons is Map<String, dynamic>)
              for (final icon in icons.entries)
                if (icon.value is String) icon.key: icon.value as String,
          },
        );
      }
    } on FormatException {
      // A damaged preference must not prevent loading saved connections.
    }
    return result;
  }

  /// Called inside the account transaction so a failed save leaves no orphan.
  Future<void> put(String id, ModelDisplay display) async {
    final entries = await read();
    if (display.isEmpty) {
      if (entries.remove(id) == null) return;
    } else {
      entries[id] = display;
    }
    if (entries.isEmpty) {
      await (db.delete(
        db.appPreferenceRows,
      )..where((r) => r.singletonId.equals(_id))).go();
      return;
    }
    await db
        .into(db.appPreferenceRows)
        .insertOnConflictUpdate(
          AppPreferenceRowsCompanion.insert(
            singletonId: const Value(_id),
            version: DateTime.now().microsecondsSinceEpoch,
            payload: jsonEncode({
              for (final e in entries.entries)
                e.key: {'name': e.value.name, 'icons': e.value.icons},
            }),
          ),
        );
  }
}
