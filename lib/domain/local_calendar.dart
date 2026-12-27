/// Local calendar boundaries. A calendar day may be shorter or longer than
/// 24 hours. Always project the instant into local time before picking a date.
DateTime dayOnly(DateTime instant, {int offset = 0}) {
  final local = instant.toLocal();
  return DateTime(local.year, local.month, local.day + offset);
}

bool isSameDay(DateTime a, DateTime b) {
  final first = a.toLocal(), second = b.toLocal();
  return first.year == second.year &&
      first.month == second.month &&
      first.day == second.day;
}

/// Move a timestamp by calendar date, retaining local time and precision.
/// Returning the original local value on the same day also preserves which
/// occurrence of a repeated hour was chosen.
DateTime localTimeOnDay(DateTime instant, DateTime day) {
  final value = instant.toLocal(), date = day.toLocal();
  if (isSameDay(value, date)) return value;
  return value.copyWith(year: date.year, month: date.month, day: date.day);
}

DateTime weekStart(DateTime instant) =>
    dayOnly(instant, offset: DateTime.monday - instant.toLocal().weekday);

DateTime weekEnd(DateTime instant) =>
    dayOnly(instant, offset: DateTime.sunday - instant.toLocal().weekday);

/// Compare local day numbers without rounding a daylight-saving transition.
int calendarDaysBetween(DateTime start, DateTime end) {
  DateTime number(DateTime value) {
    final local = value.toLocal();
    return DateTime.utc(local.year, local.month, local.day);
  }

  return number(end).difference(number(start)).inDays;
}
