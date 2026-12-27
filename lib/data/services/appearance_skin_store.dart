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

/// Separate from the user's theme and skin. Regular builds never read this key.
class SharedWhitePreviewStore implements AppearanceSettingStore<bool> {
  SharedWhitePreviewStore({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const key = 'towork.preview.light.white.v1';
  final SharedPreferencesAsync _preferences;

  @override
  Future<bool> load() async => await _preferences.getBool(key) ?? true;

  @override
  Future<void> save(bool value) => _preferences.setBool(key, value);
}
