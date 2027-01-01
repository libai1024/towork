/// A surface recipe, independent of light/dark/system and text size.
enum AppearanceSkin {
  standard('standard'),
  winterPlush('winter_plush'),
  summerSurf('summer_surf');

  const AppearanceSkin(this.storageKey);
  final String storageKey;

  static AppearanceSkin fromKey(String? key) => switch (key) {
    'winter_plush' => winterPlush,
    'summer_surf' => summerSurf,
    _ => standard,
  };
}

abstract interface class AppearanceSkinStore {
  Future<AppearanceSkin> load();
  Future<void> save(AppearanceSkin skin);
}
