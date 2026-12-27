import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/settings/appearance_skin.dart';

/// Keep cosmetic values out of the versioned business preferences payload so
/// older Android code patches can still reopen the same workspace.
class SharedAppearanceSkinStore implements AppearanceSkinStore {
  SharedAppearanceSkinStore({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const key = 'towork.appearance.skin.v1';
  final SharedPreferencesAsync _preferences;

  @override
  Future<AppearanceSkin> load() async =>
      AppearanceSkin.fromKey(await _preferences.getString(key));

  @override
  Future<void> save(AppearanceSkin skin) =>
      _preferences.setString(key, skin.storageKey);
}
