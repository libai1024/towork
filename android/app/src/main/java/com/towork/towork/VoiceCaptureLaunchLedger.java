package com.towork.towork;

import java.util.Iterator;
import java.util.LinkedHashSet;
import java.util.Objects;
import java.util.UUID;
import java.util.function.Supplier;

/**
 * Process-wide deduplication ledger for Android quick voice capture launches.
 *
 * <p>Keeps one-shot widget launches idempotent across rapid double-taps,
 * {@code Activity} configuration/process-hosted recreation, and recents history
 * relaunches without depending on Android framework classes so it can also be
 * verified directly on a plain JDK 17 runtime.
 */
public final class VoiceCaptureLaunchLedger {
    public static final long RAPID_TAP_WINDOW_MS = 900L;
    public static final int MAX_HISTORY = 128;
    private static final int MAX_ID_LENGTH = 128;

    public static final class Ticket {
        public final String requestId;
        public final boolean consumed;

        public Ticket(String requestId, boolean consumed) {
            this.requestId = Objects.requireNonNull(requestId, "requestId");
            this.consumed = consumed;
        }
    }

    private final LinkedHashSet<String> consumedIds = new LinkedHashSet<>();
    private String inflightRequestId;
    private long inflightIssuedElapsedMs = Long.MIN_VALUE;

    public synchronized Ticket issueOrReuse(
            String restoredRequestId,
            boolean launchedFromHistory,
            long nowElapsedMs,
            Supplier<String> idSupplier) {
        String cleanRestored = sanitizeId(restoredRequestId);
        if (launchedFromHistory) {
            String historyId = cleanRestored != null ? cleanRestored : nextId(idSupplier);
            rememberConsumed(historyId);
            return new Ticket(historyId, true);
        }
        if (cleanRestored != null) {
            return new Ticket(cleanRestored, consumedIds.contains(cleanRestored));
        }
        if (inflightRequestId != null && isWithinRapidWindow(nowElapsedMs)) {
            return new Ticket(inflightRequestId, consumedIds.contains(inflightRequestId));
        }
        String freshId = nextId(idSupplier);
        inflightRequestId = freshId;
        inflightIssuedElapsedMs = nowElapsedMs;
        return new Ticket(freshId, consumedIds.contains(freshId));
    }

    public synchronized void acknowledge(String requestId) {
        String clean = sanitizeId(requestId);
        if (clean == null) return;
        rememberConsumed(clean);
    }

    public synchronized boolean isConsumed(String requestId) {
        String clean = sanitizeId(requestId);
        return clean != null && consumedIds.contains(clean);
    }

    /**
     * Clears the rapid-tap coalescing slot once the panel explicitly closes so an
     * intentional subsequent tap starts a fresh capture session immediately.
     */
    public synchronized void releaseInflight() {
        inflightRequestId = null;
        inflightIssuedElapsedMs = Long.MIN_VALUE;
    }

    private boolean isWithinRapidWindow(long nowElapsedMs) {
        if (inflightIssuedElapsedMs == Long.MIN_VALUE) return false;
        long delta = nowElapsedMs - inflightIssuedElapsedMs;
        return delta >= 0L && delta < RAPID_TAP_WINDOW_MS;
    }

    private void rememberConsumed(String id) {
        consumedIds.remove(id);
        consumedIds.add(id);
        while (consumedIds.size() > MAX_HISTORY) {
            Iterator<String> it = consumedIds.iterator();
            if (!it.hasNext()) break;
            it.next();
            it.remove();
        }
    }

    private static String nextId(Supplier<String> supplier) {
        String candidate = supplier == null ? null : sanitizeId(supplier.get());
        if (candidate != null) return candidate;
        return "and_vc_" + UUID.randomUUID();
    }

    static String sanitizeId(String raw) {
        if (raw == null) return null;
        String trimmed = raw.trim();
        if (trimmed.isEmpty() || trimmed.length() > MAX_ID_LENGTH) return null;
        for (int i = 0; i < trimmed.length(); i++) {
            char c = trimmed.charAt(i);
            boolean ok = (c >= '0' && c <= '9')
                    || (c >= 'A' && c <= 'Z')
                    || (c >= 'a' && c <= 'z')
                    || c == '.' || c == '_' || c == ':' || c == '-';
            if (!ok) return null;
        }
        return trimmed;
    }
}
