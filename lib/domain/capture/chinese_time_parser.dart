import '../recurrence/recurrence_rule.dart';
import 'capture_models.dart';
import 'chinese_date_extractor.dart';
import 'chinese_numerals.dart';

export 'chinese_numerals.dart';

final _vaguePattern = RegExp(
  r'(过阵子|过几天|改天|有空|抽空|回头|以后再|某天|某个时候|待定|看情况|过段时间|有时间再|找时间)',
);

final _advanceReminderPattern = RegExp(
  '提前\\s*($chineseNumPattern|半|一刻)\\s*(分钟|分|小时|个小时|钟头|天)(?:提醒(?:我)?|通知(?:我)?|叫我)?',
);

final _remindPrefixPattern = RegExp(r'(提醒我|叫我一下|叫我|通知我|设个闹钟|定个闹钟|闹钟提醒|到时候说一声)');

final _politePrefixPattern = RegExp(
  r'^(帮我记一下|帮我记一条|帮我记|记一下|记一条|记得|别忘了|麻烦记一下|待办)[:：，,\s]*',
);

ParsedTemporalSpec parseChineseTemporal(
  String clause, {
  required DateTime now,
  required String? ianaZone,
  CivilWallClock? fallbackDay,
}) {
  var working = clause.trim().replaceFirst(_politePrefixPattern, '').trim();
  final base = currentCivilClock(now, ianaZone);

  var remindRequested = false;
  int? remindOffset;

  final advanceMatch = _advanceReminderPattern.firstMatch(working);
  if (advanceMatch != null) {
    remindRequested = true;
    final rawQty = advanceMatch.group(1)!;
    final unit = advanceMatch.group(2)!;
    if (rawQty == '半' && unit.contains('小时')) {
      remindOffset = 30;
    } else if (rawQty == '一刻') {
      remindOffset = 15;
    } else {
      final n = parseChineseNumber(rawQty) ?? 0;
      remindOffset = switch (unit) {
        '天' => n * 1440,
        '小时' || '个小时' || '钟头' => n * 60,
        _ => n,
      };
    }
    working = working.replaceRange(advanceMatch.start, advanceMatch.end, ' ');
  }

  if (_remindPrefixPattern.hasMatch(working)) {
    remindRequested = true;
    remindOffset ??= 0;
    working = working.replaceAll(_remindPrefixPattern, ' ');
  }

  final isVague = _vaguePattern.hasMatch(clause);

  final relDuration = RegExp(
    '($chineseNumPattern|半)\\s*(分钟|分|小时|个小时|钟头)(?:后|之后|以后)',
  ).firstMatch(working);
  if (relDuration != null) {
    final rawQty = relDuration.group(1)!;
    final unit = relDuration.group(2)!;
    final isHours = unit.contains('小时') || unit == '钟头';
    final minutes = rawQty == '半' && isHours
        ? 30
        : (parseChineseNumber(rawQty) ?? 0) * (isHours ? 60 : 1);
    if (minutes > 0) {
      final targetInstant = now.toUtc().add(Duration(minutes: minutes));
      final targetCivil = currentCivilClock(targetInstant, ianaZone);
      return ParsedTemporalSpec(
        cleanedText: _cleanActionText(
          working.replaceRange(relDuration.start, relDuration.end, ' '),
        ),
        day: targetCivil,
        hour: targetCivil.hour,
        minute: targetCivil.minute,
        hasExplicitTime: true,
        hasDateOrTimeToken: true,
        remindRequested: remindRequested,
        remindOffsetMinutes: remindRequested ? (remindOffset ?? 0) : null,
      );
    }
  }

  String? repeatRule;
  CivilWallClock? resolvedDay;
  var hasToken = false;

  final monthlyDay = RegExp(
    '(?:每|每个)月\\s*(?:($chineseNumPattern)\\s*[号日]|(月底|最后一天))',
  ).firstMatch(working);
  final weeklyRule = RegExp('(每两周|隔周|每周|每星期|每礼拜)\\s*([一二三四五六日天末1-7、和与,，]+)')
      .firstMatch(working);
  final workdayRule = RegExp(r'(每个?工作日|每周工作日)').firstMatch(working);
  final dailyRule = RegExp(r'(每天|每日)').firstMatch(working);

  if (monthlyDay != null) {
    hasToken = true;
    final dom = monthlyDay.group(2) != null
        ? 31
        : parseChineseNumber(monthlyDay.group(1)!);
    if (dom != null && dom >= 1 && dom <= 31) {
      repeatRule = 'FREQ=MONTHLY;BYMONTHDAY=$dom';
      resolvedDay = nextMonthlyDay(base, dom);
      working = working.replaceRange(monthlyDay.start, monthlyDay.end, ' ');
    }
  } else if (workdayRule != null) {
    hasToken = true;
    repeatRule = 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR';
    resolvedDay = base.weekday <= 5 ? base : base.addDays(8 - base.weekday);
    working = working.replaceRange(workdayRule.start, workdayRule.end, ' ');
  } else if (weeklyRule != null) {
    hasToken = true;
    final prefix = weeklyRule.group(1)!;
    final interval = (prefix == '每两周' || prefix == '隔周') ? 2 : 1;
    final rawDays = weeklyRule.group(2)!;
    final days = <int>{
      if (rawDays.contains('末')) ...[6, 7],
    };
    for (final rune in rawDays.runes) {
      final d = parseWeekdayToken(String.fromCharCode(rune));
      if (d != null) days.add(d);
    }
    if (days.isNotEmpty) {
      final sorted = days.toList()..sort();
      final byDay = sorted
          .map((d) => RecurrenceRule.dayTokens[d - 1])
          .join(',');
      repeatRule = interval == 2
          ? 'FREQ=WEEKLY;INTERVAL=2;BYDAY=$byDay'
          : 'FREQ=WEEKLY;BYDAY=$byDay';
      final upcoming = sorted.firstWhere(
        (d) => d >= base.weekday,
        orElse: () => sorted.first,
      );
      final delta = upcoming >= base.weekday
          ? upcoming - base.weekday
          : 7 - base.weekday + upcoming;
      resolvedDay = base.addDays(delta);
      working = working.replaceRange(weeklyRule.start, weeklyRule.end, ' ');
    }
  } else if (dailyRule != null) {
    hasToken = true;
    repeatRule = 'FREQ=DAILY';
    resolvedDay = base;
    working = working.replaceRange(dailyRule.start, dailyRule.end, ' ');
  }

  CaptureDayPeriod? impliedPeriod;
  if (resolvedDay == null) {
    final dateMatch = extractChineseDate(working, base);
    if (dateMatch != null) {
      hasToken = true;
      resolvedDay = dateMatch.day;
      impliedPeriod = dateMatch.period;
      working = working.replaceRange(dateMatch.start, dateMatch.end, ' ');
    }
  }

  final timeMatch = _extractTimeOfDay(working, impliedPeriod);
  int? resolvedHour;
  var resolvedMinute = 0;
  var hasExplicitTime = false;
  int? ambiguousHour;
  var effectivePeriod = impliedPeriod;

  if (timeMatch != null) {
    hasToken = true;
    working = working.replaceRange(timeMatch.start, timeMatch.end, ' ');
    resolvedHour = timeMatch.hour;
    resolvedMinute = timeMatch.minute;
    hasExplicitTime = timeMatch.explicit;
    ambiguousHour = timeMatch.ambiguousRawHour;
    effectivePeriod = timeMatch.period ?? impliedPeriod;
    resolvedDay ??= fallbackDay ?? base;
  } else if (impliedPeriod != null) {
    hasExplicitTime = true;
    resolvedHour = switch (impliedPeriod) {
      CaptureDayPeriod.morning => 8,
      CaptureDayPeriod.afternoon => 15,
      CaptureDayPeriod.evening => 20,
    };
  }

  if (repeatRule == 'FREQ=DAILY' &&
      resolvedDay != null &&
      resolvedHour != null &&
      (resolvedHour < base.hour ||
          (resolvedHour == base.hour && resolvedMinute <= base.minute))) {
    resolvedDay = resolvedDay.addDays(1);
  }

  return ParsedTemporalSpec(
    cleanedText: _cleanActionText(working),
    day: isVague && resolvedDay == null ? null : resolvedDay,
    hour: resolvedHour,
    minute: resolvedMinute,
    hasExplicitTime: hasExplicitTime,
    hasDateOrTimeToken: hasToken,
    isVague: isVague && resolvedDay == null && repeatRule == null,
    ambiguousRawHour: ambiguousHour,
    remindRequested: remindRequested,
    remindOffsetMinutes: remindRequested ? (remindOffset ?? 0) : null,
    repeatRule: repeatRule,
    dayPeriod: effectivePeriod,
  );
}

({
  int? hour,
  int minute,
  bool explicit,
  int? ambiguousRawHour,
  CaptureDayPeriod? period,
  int start,
  int end,
})?
_extractTimeOfDay(String text, CaptureDayPeriod? inheritedPeriod) {
  final match = RegExp(
    '(凌晨|早上|早晨|上午|中午|下午|午后|傍晚|下班前|晚上|夜里)?\\s*'
    '($chineseNumPattern)\\s*(?:[:：](\\d{1,2})|点(?:(半|一刻|三刻)|($chineseNumPattern)分?)?)(?:钟|整)?',
  ).firstMatch(text);
  if (match != null) {
    final periodWord = match.group(1);
    final rawHourText = match.group(2)!;
    final rawHour = parseChineseNumber(rawHourText);
    if (rawHour != null && rawHour >= 0 && rawHour <= 23) {
      final minute = match.group(3) != null
          ? (int.tryParse(match.group(3)!) ?? 0)
          : match.group(4) == '半'
          ? 30
          : match.group(4) == '一刻'
          ? 15
          : match.group(4) == '三刻'
          ? 45
          : match.group(5) != null
          ? (parseChineseNumber(match.group(5)!) ?? 0)
          : 0;
      if (minute >= 0 && minute < 60) {
        final leadingZero =
            rawHourText.length == 2 && rawHourText.startsWith('0');
        if (periodWord != null) {
          final (h, p) = _applyPeriodWord(periodWord, rawHour);
          return (
            hour: h,
            minute: minute,
            explicit: true,
            ambiguousRawHour: null,
            period: p,
            start: match.start,
            end: match.end,
          );
        }
        if (inheritedPeriod != null) {
          final h = switch (inheritedPeriod) {
            CaptureDayPeriod.morning => rawHour,
            CaptureDayPeriod.afternoon || CaptureDayPeriod.evening =>
              rawHour >= 1 && rawHour <= 11 ? rawHour + 12 : rawHour,
          };
          return (
            hour: h,
            minute: minute,
            explicit: true,
            ambiguousRawHour: null,
            period: inheritedPeriod,
            start: match.start,
            end: match.end,
          );
        }
        if (rawHour == 0 || rawHour >= 13 || leadingZero) {
          return (
            hour: rawHour,
            minute: minute,
            explicit: true,
            ambiguousRawHour: null,
            period: rawHour < 12
                ? CaptureDayPeriod.morning
                : rawHour < 18
                ? CaptureDayPeriod.afternoon
                : CaptureDayPeriod.evening,
            start: match.start,
            end: match.end,
          );
        }
        return (
          hour: null,
          minute: minute,
          explicit: false,
          ambiguousRawHour: rawHour,
          period: null,
          start: match.start,
          end: match.end,
        );
      }
    }
  }

  final periodOnly = RegExp(r'(早上|早晨|上午|中午|下午|傍晚|下班前|晚上)').firstMatch(text);
  if (periodOnly != null) {
    final (h, p) = switch (periodOnly.group(1)!) {
      '早上' || '早晨' => (8, CaptureDayPeriod.morning),
      '上午' => (9, CaptureDayPeriod.morning),
      '中午' => (12, CaptureDayPeriod.afternoon),
      '下午' => (15, CaptureDayPeriod.afternoon),
      '傍晚' || '下班前' => (18, CaptureDayPeriod.evening),
      _ => (20, CaptureDayPeriod.evening),
    };
    return (
      hour: h,
      minute: 0,
      explicit: true,
      ambiguousRawHour: null,
      period: p,
      start: periodOnly.start,
      end: periodOnly.end,
    );
  }
  return null;
}

(int, CaptureDayPeriod) _applyPeriodWord(String word, int rawHour) =>
    switch (word) {
      '凌晨' ||
      '早上' ||
      '早晨' => (rawHour == 12 ? 0 : rawHour, CaptureDayPeriod.morning),
      '上午' => (rawHour, CaptureDayPeriod.morning),
      '中午' => (
        rawHour >= 1 && rawHour <= 3 ? rawHour + 12 : rawHour,
        CaptureDayPeriod.afternoon,
      ),
      '下午' || '午后' => (
        rawHour >= 1 && rawHour <= 11 ? rawHour + 12 : rawHour,
        CaptureDayPeriod.afternoon,
      ),
      '傍晚' || '下班前' => (
        rawHour >= 1 && rawHour <= 11 ? rawHour + 12 : rawHour,
        CaptureDayPeriod.evening,
      ),
      _ => (
        rawHour == 12
            ? 0
            : (rawHour >= 1 && rawHour <= 11 ? rawHour + 12 : rawHour),
        CaptureDayPeriod.evening,
      ),
    };

String _cleanActionText(String input) => input
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .replaceFirst(RegExp(r'^[，,、：:\s]+'), '')
    .replaceFirst(RegExp(r'[，,。；;！!？?\s]+$'), '')
    .trim();
