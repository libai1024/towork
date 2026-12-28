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

/// A trial can be turned on by default without opting anyone into the stable
/// palette. Upgrading or switching packages leaves both choices intact.
class SharedLightToneStore implements AppearanceSettingStore<bool> {
  SharedLightToneStore({
    required this.trial,
    SharedPreferencesAsync? preferences,
  }) : _preferences = preferences ?? SharedPreferencesAsync();

  final bool trial;
  final SharedPreferencesAsync _preferences;
  String get _key => trial
      ? 'towork.preview.light.white.v1'
      : 'towork.appearance.light.warm_white.v1';

  @override
  Future<bool> load() async => await _preferences.getBool(_key) ?? trial;

  @override
  Future<void> save(bool value) => _preferences.setBool(_key, value);
}
