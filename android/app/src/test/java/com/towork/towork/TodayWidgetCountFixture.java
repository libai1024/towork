package com.towork.towork;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.HashMap;
import java.util.Map;

/** Executable on a plain JDK; no emulator, Gradle dependency or Android APIs. */
public final class TodayWidgetCountFixture {
    private static final ZoneId TOKYO = ZoneId.of("Asia/Tokyo");
    private static final Instant NOW = Instant.parse("2026-12-02T09:00:00Z");
    private static int checks;

    public static void main(String[] args) {
        var valid = Map.<String, Object>of(
                "schema_version", 1,
                "local_day", "2026-12-02",
                "generated_at_utc", "2026-12-02T08:50:00.000Z",
                "expires_at_utc", "2026-12-02T15:00:00.000Z",
                "remaining_due_today", 2);
        expectCount("fresh count", valid, NOW, TOKYO, 2);
        expectCount("real zero", change(valid, "remaining_due_today", 0), NOW, TOKYO, 0);
        expectCount("missing snapshot", null, NOW, TOKYO, null);
        expectCount("do not receive titles", change(valid, "title", "fixture"), NOW, TOKYO, null);
        var missing = new HashMap<>(valid);
        missing.remove("remaining_due_today");
        expectCount("missing count is not zero", missing, NOW, TOKYO, null);
        expectCount("unknown schema", change(valid, "schema_version", 2), NOW, TOKYO, null);
        expectCount("strict v1 number type", change(valid, "schema_version", 1L), NOW, TOKYO, null);
        expectCount("negative count", change(valid, "remaining_due_today", -1), NOW, TOKYO, null);
        expectCount("fractional count", change(valid, "remaining_due_today", 2.5), NOW, TOKYO, null);
        expectCount("count outside wire type", change(valid, "remaining_due_today", 2147483648L), NOW, TOKYO, null);
        expectCount("future snapshot", change(valid, "generated_at_utc", "2026-12-02T09:01:00Z"), NOW, TOKYO, null);
        expectCount("prior day generation", change(valid, "generated_at_utc", "2026-12-01T14:59:59Z"), NOW, TOKYO, null);
        expectCount("bad timestamp", change(valid, "generated_at_utc", "not-a-dateZ"), NOW, TOKYO, null);
        expectCount("non-UTC wire timestamp", change(valid, "generated_at_utc", "2026-12-02T17:50:00+09:00"), NOW, TOKYO, null);
        expectCount("wrong expiry", change(valid, "expires_at_utc", "2026-12-02T14:00:00Z"), NOW, TOKYO, null);
        expectCount("expires at midnight", valid, Instant.parse("2026-12-02T15:00:00Z"), TOKYO, null);
        expectCount("invalidate after zone change", valid, NOW, ZoneId.of("Asia/Shanghai"), null);
        expectCount("wrong calendar day", change(valid, "local_day", "2026-12-01"), NOW, TOKYO, null);

        var newYork = ZoneId.of("America/New_York");
        var day = LocalDate.of(2026, 11, 1);
        var start = day.atStartOfDay(newYork).toInstant();
        var next = day.plusDays(1).atStartOfDay(newYork).toInstant();
        if (!Duration.between(start, next).equals(Duration.ofHours(25))) {
            throw new AssertionError("The fixture must exercise a 25-hour day");
        }
        var fallBack = Map.<String, Object>of(
                "schema_version", 1,
                "local_day", day.toString(),
                "generated_at_utc", start.toString(),
                "expires_at_utc", next.toString(),
                "remaining_due_today", 1);
        expectCount("valid 25-hour local day", fallBack, next.minusSeconds(1), newYork, 1);
        expectCount("reject artificial 24-hour expiry", change(fallBack, "expires_at_utc",
                start.plus(Duration.ofHours(24)).toString()), next.minusSeconds(3601), newYork, null);
        System.out.printf("Today widget count fixture: %d PASS%n", checks);
    }

    private static Map<String, Object> change(Map<String, Object> original, String key, Object value) {
        var changed = new HashMap<>(original);
        changed.put(key, value);
        return changed;
    }

    private static void expectCount(
            String scenario, Map<?, ?> wire, Instant now, ZoneId zone, Integer expected) {
        var parsed = TodayWidgetCount.decode(wire, now, zone);
        var actual = parsed == null ? null : parsed.remainingDueToday;
        if (expected == null ? actual != null : !expected.equals(actual)) {
            throw new AssertionError(scenario + ": expected " + expected + ", got " + actual);
        }
        checks++;
    }
}
