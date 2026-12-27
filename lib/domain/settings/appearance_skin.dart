/// A surface recipe, independent of light/dark/system and text size.
enum AppearanceSkin {
  standard('standard'),
  winterPlush('winter_plush');

  const AppearanceSkin(this.storageKey);
  final String storageKey;

  static AppearanceSkin fromKey(String? key) => switch (key) {
    'winter_plush' => winterPlush,
    _ => standard,
  };
}

abstract interface class AppearanceSettingStore<T> {
  Future<T> load();
  Future<void> save(T value);
}

typedef AppearanceSkinStore = AppearanceSettingStore<AppearanceSkin>;
