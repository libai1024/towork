package com.towork.towork;

import java.util.concurrent.atomic.AtomicInteger;

/** Executable on a plain JDK 17 runtime without Gradle or Android framework stubs. */
public final class VoiceCaptureLaunchLedgerFixture {
    private static int checks;

    public static void main(String[] args) {
        var seq = new AtomicInteger(0);
        var ledger = new VoiceCaptureLaunchLedger();

        // 1. Fresh tap issues a new unconsumed ticket.
        var first = ledger.issueOrReuse(null, false, 1_000L, () -> "and_vc_" + seq.incrementAndGet());
        expect("fresh tap id", "and_vc_1", first.requestId);
        expect("fresh tap unconsumed", false, first.consumed);

        // 2. Rapid double-tap within 900ms reuses the exact same requestId.
        var rapidBeforeAck = ledger.issueOrReuse(
                null, false, 1_250L, () -> "and_vc_" + seq.incrementAndGet());
        expect("rapid tap reuses id", "and_vc_1", rapidBeforeAck.requestId);
        expect("rapid tap before ack still unconsumed", false, rapidBeforeAck.consumed);

        // 3. Pre-interactive rotation preserves unacknowledged requestId once.
        var rotatedBeforeAck = ledger.issueOrReuse(
                "and_vc_1", false, 1_400L, () -> "and_vc_" + seq.incrementAndGet());
        expect("pre-ack rotation id", "and_vc_1", rotatedBeforeAck.requestId);
        expect("pre-ack rotation unconsumed", false, rotatedBeforeAck.consumed);

        // 4. Acknowledge consumption once Flutter claims the request in interactive foreground.
        ledger.acknowledge("and_vc_1");
        expect("acknowledged status", true, ledger.isConsumed("and_vc_1"));

        // 5. Post-claim host rebuild or rapid second bounce marks ticket consumed.
        var rebuiltAfterAck = ledger.issueOrReuse(
                "and_vc_1", false, 2_500L, () -> "and_vc_" + seq.incrementAndGet());
        expect("post-ack rebuild keeps id", "and_vc_1", rebuiltAfterAck.requestId);
        expect("post-ack rebuild marked consumed", true, rebuiltAfterAck.consumed);

        var rapidAfterAck = ledger.issueOrReuse(
                null, false, 1_850L, () -> "and_vc_" + seq.incrementAndGet());
        expect("rapid bounce after ack keeps id", "and_vc_1", rapidAfterAck.requestId);
        expect("rapid bounce after ack marked consumed", true, rapidAfterAck.consumed);

        // 6. Intentional tap after debounce window (or after explicit panel close) gets a new ID.
        var second = ledger.issueOrReuse(
                null, false, 2_000L, () -> "and_vc_" + seq.incrementAndGet());
        expect("later tap issues new id", "and_vc_2", second.requestId);
        expect("later tap unconsumed", false, second.consumed);

        ledger.acknowledge("and_vc_2");
        ledger.releaseInflight();
        var immediateAfterClose = ledger.issueOrReuse(
                null, false, 2_100L, () -> "and_vc_" + seq.incrementAndGet());
        expect("tap right after close issues new id", "and_vc_3", immediateAfterClose.requestId);
        expect("tap right after close unconsumed", false, immediateAfterClose.consumed);

        // 7. Recents / history relaunch never triggers automatic voice capture.
        var history = ledger.issueOrReuse(
                "and_vc_3", true, 5_000L, () -> "and_vc_" + seq.incrementAndGet());
        expect("history launch consumed", true, history.consumed);
        expect("history launch remembered", true, ledger.isConsumed("and_vc_3"));

        // 8. Malformed IDs are rejected safely.
        expect("reject blank id", null, VoiceCaptureLaunchLedger.sanitizeId("   "));
        expect("reject space in id", null, VoiceCaptureLaunchLedger.sanitizeId("bad id"));
        expect("reject oversized id", null, VoiceCaptureLaunchLedger.sanitizeId("a".repeat(129)));

        System.out.printf("Voice capture launch ledger fixture: %d PASS%n", checks);
    }

    private static void expect(String scenario, Object expected, Object actual) {
        if (expected == null ? actual != null : !expected.equals(actual)) {
            throw new AssertionError(scenario + ": expected " + expected + ", got " + actual);
        }
        checks++;
    }
}
