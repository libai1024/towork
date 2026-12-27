/// Count-only companion schema. The wire fields are explicit, not a Todo
/// serialization. No identifiers, titles, account keys, or records cross it.
final class TodayCountSnapshot {
  TodayCountSnapshot({
    required DateTime observedAt,
    required this.remainingDueToday,
  }) : generatedAt = observedAt.toUtc(),
       localDay = _localDay(observedAt),
       expiresAt = _nextMidnight(observedAt).toUtc() {
    if (remainingDueToday < 0) {
      throw ArgumentError.value(remainingDueToday, 'remainingDueToday');
    }
  }

  static const schemaVersion = 1;
  final DateTime generatedAt;
  final DateTime expiresAt;
  final String localDay;
  final int remainingDueToday;

  bool isFreshAt(DateTime now) =>
      !now.isBefore(generatedAt) && now.isBefore(expiresAt);

  Map<String, Object> toJson() => {
    'schema_version': schemaVersion,
    'local_day': localDay,
    'generated_at_utc': generatedAt.toIso8601String(),
    'expires_at_utc': expiresAt.toIso8601String(),
    'remaining_due_today': remainingDueToday,
  };

  static DateTime _nextMidnight(DateTime instant) {
    final local = instant.toLocal();
    return DateTime(local.year, local.month, local.day + 1);
  }

  static String _localDay(DateTime instant) {
    final local = instant.toLocal();
    return [
      local.year.toString().padLeft(4, '0'),
      local.month.toString().padLeft(2, '0'),
      local.day.toString().padLeft(2, '0'),
    ].join('-');
  }
}
