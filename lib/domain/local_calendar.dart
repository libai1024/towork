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
