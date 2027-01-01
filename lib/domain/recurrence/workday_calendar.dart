import 'package:lunar/lunar.dart';

/// Offline workday resolver backed by the bundled holiday and make-up workday
/// table. Years without published schedules fall back to Monday–Friday and
/// flag the fallback explicitly for preview surfaces.
class WorkdayCalendar {
  const WorkdayCalendar._();

  static const int _firstCompleteYear = 2002;

  /// True when the bundled calendar carries the full statutory holiday schedule
  /// for [year]. 2001 only contains year-end adjustments for 2002 New Year.
  static bool hasHolidaySchedule(int year) =>
      year >= _firstCompleteYear &&
      HolidayUtil.getHolidaysByYear(year).isNotEmpty;

  static bool isWorkday(int year, int month, int day) {
    final weekday = DateTime.utc(year, month, day).weekday;
    if (hasHolidaySchedule(year)) {
      final holiday = HolidayUtil.getHolidayByYmd(year, month, day);
      if (holiday != null) return holiday.isWork();
    }
    return weekday >= DateTime.monday && weekday <= DateTime.friday;
  }

  /// Resolves the last workday in `(year, month)` and reports whether [year]
  /// lacked a published holiday table.
  static ({int day, bool usedFallback}) lastWorkdayOfMonth(
    int year,
    int month,
  ) {
    final last = DateTime.utc(year, month + 1, 0).day;
    final usedFallback = !hasHolidaySchedule(year);
    for (var day = last; day >= 1; day--) {
      if (isWorkday(year, month, day)) {
        return (day: day, usedFallback: usedFallback);
      }
    }
    // Defensive fallback if an external override ever marked a whole month off.
    for (var day = last; day >= 1; day--) {
      final weekday = DateTime.utc(year, month, day).weekday;
      if (weekday >= DateTime.monday && weekday <= DateTime.friday) {
        return (day: day, usedFallback: true);
      }
    }
    return (day: last, usedFallback: true);
  }
}
