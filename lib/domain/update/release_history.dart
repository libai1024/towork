class ReleaseHistoryEntry {
  const ReleaseHistoryEntry({
    required this.build,
    required this.patch,
    required this.version,
    required this.date,
    required this.title,
    required this.notes,
    this.titleEn,
    this.notesEn,
    this.titleJa,
    this.notesJa,
  });
  final int build, patch;
  final String version, date, title;
  final List<String> notes;
  final String? titleEn, titleJa;
  final List<String>? notesEn, notesJa;
  String titleFor(String language) => switch (language) {
    'ja' => titleJa ?? titleEn ?? title,
    'en' => titleEn ?? title,
    _ => title,
  };
  List<String> notesFor(String language) => switch (language) {
    'ja' => notesJa ?? notesEn ?? notes,
    'en' => notesEn ?? notes,
    _ => notes,
  };
  String get label => patch == 0 ? version : '$version P$patch';
  String get id => '$build/$patch';

  static List<ReleaseHistoryEntry> parse(
    Object? json, {
    Iterable<ReleaseHistoryEntry> bundled = const [],
  }) {
    final localById = {for (final entry in bundled) entry.id: entry};
    if (json is! List || json.length > 5000) throw const FormatException();
    final entries = <ReleaseHistoryEntry>[];
    final ids = <String>{};
    for (final row in json) {
      if (row
          case {
            'build': final int build,
            'patch': final int patch,
            'version': final String version,
            'title': final String title,
            'date': final String date,
            'notes': final List<dynamic> notes,
          }
          when build > 0 &&
              patch >= 0 &&
              version.isNotEmpty &&
              title.isNotEmpty &&
              notes.isNotEmpty &&
              notes.every((n) => n is String && n.isNotEmpty)) {
        final local = localById['$build/$patch'];
        final sameNotes =
            local != null &&
            local.notes.length == notes.length &&
            local.notes.indexed.every((item) => notes[item.$1] == item.$2);
        final entry = ReleaseHistoryEntry(
          build: build,
          patch: patch,
          version: version,
          date: date,
          title: title,
          titleEn: row['titleEn'] is String ? row['titleEn'] as String : null,
          notesEn: _translatedNotes(row['notesEn']),
          titleJa: row['titleJa'] is String
              ? row['titleJa'] as String
              : local?.title == title
              ? local?.titleJa
              : null,
          notesJa:
              _translatedNotes(row['notesJa']) ??
              (sameNotes ? local.notesJa : null),
          notes: List.unmodifiable(notes.cast<String>()),
        );
        if (!ids.add(entry.id)) throw const FormatException();
        entries.add(entry);
      } else {
        throw const FormatException();
      }
    }
    entries.sort(
      (a, b) => a.build != b.build
          ? b.build.compareTo(a.build)
          : b.patch.compareTo(a.patch),
    );
    return entries;
  }

  static List<String>? _translatedNotes(Object? value) => switch (value) {
    final List<dynamic> lines
        when lines.isNotEmpty && lines.every((line) => line is String) =>
      List.unmodifiable(lines.cast<String>()),
    _ => null,
  };
}
