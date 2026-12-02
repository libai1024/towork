package com.towork.towork;

import java.time.DateTimeException;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.Arrays;
import java.util.List;
import java.util.Map;

/**
 * Validates the private, count-only v1 payload before an Android host could
 * display it. No channel, storage, permissions, or launcher UI use it yet.
 */
final class TodayWidgetCount {
    private static final List<String> FIELDS = Arrays.asList(
            "schema_version",
            "local_day",
            "generated_at_utc",
            "expires_at_utc",
            "remaining_due_today");

    final int remainingDueToday;

    private TodayWidgetCount(int remainingDueToday) {
        this.remainingDueToday = remainingDueToday;
    }

    /** Returns null for unavailable/invalid/expired data, never a fake zero. */
    static TodayWidgetCount decode(Map<?, ?> wire, Instant now, ZoneId zone) {
        if (wire == null || wire.size() != FIELDS.size() || !wire.keySet().containsAll(FIELDS)
                || !Integer.valueOf(1).equals(wire.get("schema_version"))
                || !(wire.get("remaining_due_today") instanceof Integer count)
                || count < 0
                || !(wire.get("local_day") instanceof String dayText)) {
            return null;
        }
        try {
            var day = LocalDate.parse(dayText);
            if (!day.equals(now.atZone(zone).toLocalDate())) return null;
            var generated = utcInstant(wire.get("generated_at_utc"));
            var expires = utcInstant(wire.get("expires_at_utc"));
            if (generated == null || expires == null) return null;

            var start = day.atStartOfDay(zone).toInstant();
            var next = day.plusDays(1).atStartOfDay(zone).toInstant();
            if (generated.isBefore(start) || generated.isAfter(now)
                    || !expires.equals(next) || !now.isBefore(expires)) {
                return null;
            }
            return new TodayWidgetCount(count);
        } catch (DateTimeException ignored) {
            return null;
        }
    }

    private static Instant utcInstant(Object wireValue) {
        return wireValue instanceof String text && text.endsWith("Z")
                ? Instant.parse(text) : null;
    }
}
