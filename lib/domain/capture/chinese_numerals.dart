import 'package:timezone/timezone.dart' as tz;

import '../recurrence/recurrence_schedule.dart';
import 'capture_models.dart';

/// Resolves a trustworthy IANA timezone identifier for deterministic calendar
/// arithmetic and recurring series creation.
String? resolveCaptureIanaZone(String zoneName, Duration offset) {
  final trimmed = zoneName.trim();
  final candidate = trimmed.contains('/')
      ? trimmed
      : switch ((trimmed.toUpperCase(), offset.inMinutes)) {
          ('CST' || '中国标准时间' || 'CHINA STANDARD TIME', 480) => 'Asia/Shanghai',
          ('HKT' || '香港标准时间' || 'HONG KONG STANDARD TIME', 480) =>
            'Asia/Hong_Kong',
          ('JST', 540) => 'Asia/Tokyo',
          ('SGT', 480) => 'Asia/Singapore',
          ('UTC' || 'GMT', 0) => 'Etc/UTC',
          _ => null,
        };
  if (candidate == null) return null;
  try {
    RecurrenceTimeZones.location(candidate);
    return candidate;
  } on FormatException {
    return null;
  }
}

class CivilWallClock {
  const CivilWallClock(
    this.year,
    this.month,
    this.day, [
    this.hour = 18,
    this.minute = 0,
  ]);

  final int year;
  final int month;
  final int day;
  final int hour;
  final int minute;

  int get weekday => DateTime.utc(year, month, day).weekday;

  CivilWallClock addDays(int delta) {
    final s = DateTime.utc(year, month, day + delta);
    return CivilWallClock(s.year, s.month, s.day, hour, minute);
  }

  CivilWallClock withTime(int nextHour, [int nextMinute = 0]) =>
      CivilWallClock(year, month, day, nextHour, nextMinute);

  DateTime toInstant(String? ianaZone) {
    if (ianaZone != null) {
      final location = RecurrenceTimeZones.location(ianaZone);
      return DateTime.fromMicrosecondsSinceEpoch(
        tz.TZDateTime(
          location,
          year,
          month,
          day,
          hour,
          minute,
        ).microsecondsSinceEpoch,
        isUtc: true,
      );
    }
    return DateTime(year, month, day, hour, minute);
  }
}

CivilWallClock currentCivilClock(DateTime now, String? ianaZone) {
  if (ianaZone != null) {
    final c = RecurrenceTimeZones.civil(now.toUtc(), ianaZone);
    return CivilWallClock(c.year, c.month, c.day, c.hour, c.minute);
  }
  final local = now.toLocal();
  return CivilWallClock(
    local.year,
    local.month,
    local.day,
    local.hour,
    local.minute,
  );
}

int? parseChineseNumber(String raw) {
  final clean = raw.trim();
  if (clean.isEmpty) return null;
  final arabic = int.tryParse(clean);
  if (arabic != null) return arabic;
  const digits = {
    '零': 0,
    '〇': 0,
    '一': 1,
    '二': 2,
    '两': 2,
    '俩': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '七': 7,
    '八': 8,
    '九': 9,
  };
  if (clean == '十') return 10;
  if (clean == '半') return 30;
  if (clean.contains('十')) {
    final parts = clean.split('十');
    if (parts.length != 2) return null;
    final tens = parts[0].isEmpty ? 1 : digits[parts[0]];
    final ones = parts[1].isEmpty ? 0 : digits[parts[1]];
    if (tens == null || ones == null) return null;
    return tens * 10 + ones;
  }
  if (clean.length == 1) return digits[clean];
  var acc = 0;
  for (final rune in clean.runes) {
    final d = digits[String.fromCharCode(rune)];
    if (d == null) return null;
    acc = acc * 10 + d;
  }
  return acc;
}

int? parseWeekdayToken(String char) => switch (char) {
  '一' || '1' => 1,
  '二' || '2' => 2,
  '三' || '3' => 3,
  '四' || '4' => 4,
  '五' || '5' => 5,
  '六' || '6' => 6,
  '日' || '天' || '末' || '7' => 7,
  _ => null,
};

class ParsedTemporalSpec {
  const ParsedTemporalSpec({
    required this.cleanedText,
    this.day,
    this.hour,
    this.minute = 0,
    this.hasExplicitTime = false,
    this.hasDateOrTimeToken = false,
    this.isVague = false,
    this.ambiguousRawHour,
    this.remindRequested = false,
    this.remindOffsetMinutes,
    this.repeatRule,
    this.dayPeriod,
  });

  final String cleanedText;
  final CivilWallClock? day;
  final int? hour;
  final int minute;
  final bool hasExplicitTime;
  final bool hasDateOrTimeToken;
  final bool isVague;
  final int? ambiguousRawHour;
  final bool remindRequested;
  final int? remindOffsetMinutes;
  final String? repeatRule;
  final CaptureDayPeriod? dayPeriod;
}
