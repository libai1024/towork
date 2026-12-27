import 'package:characters/characters.dart';

/// Storage and the native channel use UTF-16 lengths. If the limit falls in
/// the middle of a user-perceived character, omit that character in full.
String prefixWithinCodeUnits(String text, int limit) {
  if (limit <= 0) return '';
  if (text.length <= limit) return text;
  return CharacterRange.at(text, limit).stringBefore;
}

/// For display-only labels the budget is in visible characters instead.
String shortenLabel(String text, int limit, {int? keep}) {
  if (text.length <= limit) return text;
  final head = text.characters.take(limit);
  if (head.string.length == text.length) return text;
  return '${keep == null ? head : head.take(keep)}…';
}
