import '../../../domain/models/memory.dart';
import '../../../l10n/strings.dart';

String memoryDate(
  AppLocalizations l,
  DateTime instant, {
  bool withTime = false,
}) {
  final d = instant.toLocal();
  final date = l.formattedValueDate(d.year, d.month, d.day);
  if (!withTime || (d.hour == 0 && d.minute == 0 && d.second == 0)) return date;
  String two(int value) => value.toString().padLeft(2, '0');
  final seconds = d.second == 0 ? '' : ':${two(d.second)}';
  return '$date ${two(d.hour)}:${two(d.minute)}$seconds';
}

String memoryExpiry(AppLocalizations l, DateTime expiry, DateTime now) {
  final date = memoryDate(l, expiry, withTime: true);
  return expiry.isAfter(now)
      ? l.memoryExpiresOn(date)
      : l.memoryExpiredOn(date);
}

String memoryRemaining(AppLocalizations l, MemoryEntry entry, DateTime now) {
  final days = entry.daysUntilExpiry(now);
  return days == 0 ? l.memoryExpiresToday : l.expiresInDays(days);
}
