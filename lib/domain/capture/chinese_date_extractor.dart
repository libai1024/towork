import 'dart:math' as math;

import 'capture_models.dart';
import 'chinese_numerals.dart';

const String chineseNumPattern = r'[0-9零〇一二两三四五六七八九十]+';

CivilWallClock nextMonthlyDay(CivilWallClock base, int dom) {
  final lastThis = DateTime.utc(base.year, base.month + 1, 0).day;
  final clampedThis = math.min(dom, lastThis);
  if (clampedThis >= base.day) {
    return CivilWallClock(base.year, base.month, clampedThis, 18, 0);
  }
  final nextMonth = DateTime.utc(base.year, base.month + 1, 1);
  final lastNext = DateTime.utc(nextMonth.year, nextMonth.month + 1, 0).day;
  return CivilWallClock(
    nextMonth.year,
    nextMonth.month,
    math.min(dom, lastNext),
    18,
    0,
  );
}

({CivilWallClock day, CaptureDayPeriod? period, int start, int end})?
extractChineseDate(String text, CivilWallClock base) {
  final compound = RegExp(r'(今早|今晚|明早|明晚|今天|今日|明天|明日|后天|大后天)').firstMatch(text);
  if (compound != null) {
    final (offset, period) = switch (compound.group(1)!) {
      '今早' => (0, CaptureDayPeriod.morning),
      '今晚' => (0, CaptureDayPeriod.evening),
      '明早' => (1, CaptureDayPeriod.morning),
      '明晚' => (1, CaptureDayPeriod.evening),
      '今天' || '今日' => (0, null),
      '明天' || '明日' => (1, null),
      '后天' => (2, null),
      _ => (3, null),
    };
    return (
      day: base.addDays(offset),
      period: period,
      start: compound.start,
      end: compound.end,
    );
  }

  final nextWeek = RegExp(r'(下下周|下周|下星期|下礼拜|这周|本周|本星期|周|星期|礼拜)([一二三四五六日天1-7])')
      .firstMatch(text);
  if (nextWeek != null) {
    final prefix = nextWeek.group(1)!;
    final wd = parseWeekdayToken(nextWeek.group(2)!);
    if (wd != null) {
      final monday = base.addDays(1 - base.weekday);
      final day = prefix == '下下周'
          ? monday.addDays(14 + wd - 1)
          : prefix.startsWith('下')
          ? monday.addDays(7 + wd - 1)
          : (prefix == '这周' || prefix.startsWith('本'))
          ? monday.addDays(wd - 1)
          : base.addDays(
              wd >= base.weekday ? wd - base.weekday : 7 - base.weekday + wd,
            );
      return (day: day, period: null, start: nextWeek.start, end: nextWeek.end);
    }
  }

  final monthEnd = RegExp(r'(下个?月底|本?月底)').firstMatch(text);
  if (monthEnd != null) {
    final next = monthEnd.group(1)!.startsWith('下');
    final m = DateTime.utc(base.year, base.month + (next ? 2 : 1), 0);
    return (
      day: CivilWallClock(m.year, m.month, m.day, 18, 0),
      period: null,
      start: monthEnd.start,
      end: monthEnd.end,
    );
  }

  final nextMonthDay = RegExp('下个?月\\s*($chineseNumPattern)\\s*[号日]')
      .firstMatch(text);
  if (nextMonthDay != null) {
    final d = parseChineseNumber(nextMonthDay.group(1)!);
    if (d != null && d >= 1 && d <= 31) {
      final m = DateTime.utc(base.year, base.month + 1, 1);
      final last = DateTime.utc(m.year, m.month + 1, 0).day;
      return (
        day: CivilWallClock(m.year, m.month, math.min(d, last), 18, 0),
        period: null,
        start: nextMonthDay.start,
        end: nextMonthDay.end,
      );
    }
  }

  final explicitDate = RegExp(
    '($chineseNumPattern)\\s*月\\s*($chineseNumPattern)\\s*[号日]',
  ).firstMatch(text);
  if (explicitDate != null) {
    final m = parseChineseNumber(explicitDate.group(1)!);
    final d = parseChineseNumber(explicitDate.group(2)!);
    if (m != null && d != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
      var year = base.year;
      if (m < base.month || (m == base.month && d < base.day)) year += 1;
      if (d <= DateTime.utc(year, m + 1, 0).day) {
        return (
          day: CivilWallClock(year, m, d, 18, 0),
          period: null,
          start: explicitDate.start,
          end: explicitDate.end,
        );
      }
    }
  }

  final daysLater = RegExp('($chineseNumPattern)\\s*天(?:后|之后|以后)')
      .firstMatch(text);
  if (daysLater != null) {
    final d = parseChineseNumber(daysLater.group(1)!);
    if (d != null && d > 0 && d <= 366) {
      return (
        day: base.addDays(d),
        period: null,
        start: daysLater.start,
        end: daysLater.end,
      );
    }
  }
  return null;
}
