package dev.featureflags.flag;

import dev.featureflags.flag.Evaluation.Reason;
import java.nio.charset.StandardCharsets;
import java.util.zip.CRC32;

/** Pure evaluation logic: no I/O, so it is the same in every region and easy to test. */
public final class FlagEvaluator {

    private FlagEvaluator() {
    }

    public static Reason evaluate(Flag flag, String user) {
        if (flag == null) {
            return Reason.NOT_FOUND;
        }
        if (!flag.enabled()) {
            return Reason.DISABLED;
        }
        if (user != null && flag.allowList().contains(user)) {
            return Reason.ALLOW_LIST;
        }
        if (user == null) {
            // No user to bucket: only a full rollout turns the flag on.
            return flag.rolloutPercent() >= 100 ? Reason.ROLLOUT_IN : Reason.ROLLOUT_OUT;
        }
        return bucket(flag.key(), user) < flag.rolloutPercent() ? Reason.ROLLOUT_IN : Reason.ROLLOUT_OUT;
    }

    public static boolean isOn(Reason reason) {
        return reason == Reason.ALLOW_LIST || reason == Reason.ROLLOUT_IN;
    }

    /**
     * Stable bucket 0-99 for a user on a flag. Keyed by flag too, so the same users are not
     * always the first 10% of every rollout.
     */
    static int bucket(String flagKey, String user) {
        CRC32 crc = new CRC32();
        crc.update((flagKey + ":" + user).getBytes(StandardCharsets.UTF_8));
        return (int) (crc.getValue() % 100);
    }
}
