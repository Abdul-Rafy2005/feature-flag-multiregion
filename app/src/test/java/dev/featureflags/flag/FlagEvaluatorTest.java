package dev.featureflags.flag;

import static org.assertj.core.api.Assertions.assertThat;

import dev.featureflags.flag.Evaluation.Reason;
import java.time.Instant;
import java.util.Set;
import java.util.stream.IntStream;
import org.junit.jupiter.api.Test;

class FlagEvaluatorTest {

    private static Flag flag(boolean enabled, int rollout, Set<String> allow) {
        return new Flag("new-checkout", enabled, rollout, allow, 1, Instant.EPOCH, "us-east-1");
    }

    @Test
    void missingFlagIsOff() {
        assertThat(FlagEvaluator.evaluate(null, "u1")).isEqualTo(Reason.NOT_FOUND);
    }

    @Test
    void disabledFlagIsOffEvenForAllowListedUsers() {
        assertThat(FlagEvaluator.evaluate(flag(false, 100, Set.of("u1")), "u1"))
                .isEqualTo(Reason.DISABLED);
    }

    @Test
    void allowListWinsOverZeroRollout() {
        assertThat(FlagEvaluator.evaluate(flag(true, 0, Set.of("u1")), "u1"))
                .isEqualTo(Reason.ALLOW_LIST);
    }

    @Test
    void zeroAndFullRolloutAreAbsolute() {
        IntStream.range(0, 500).mapToObj(i -> "user-" + i).forEach(u -> {
            assertThat(FlagEvaluator.evaluate(flag(true, 0, Set.of()), u)).isEqualTo(Reason.ROLLOUT_OUT);
            assertThat(FlagEvaluator.evaluate(flag(true, 100, Set.of()), u)).isEqualTo(Reason.ROLLOUT_IN);
        });
    }

    @Test
    void sameUserAlwaysGetsSameAnswer() {
        Flag f = flag(true, 37, Set.of());
        Reason first = FlagEvaluator.evaluate(f, "user-42");
        IntStream.range(0, 100).forEach(i -> assertThat(FlagEvaluator.evaluate(f, "user-42")).isEqualTo(first));
    }

    @Test
    void rolloutShareIsCloseToTarget() {
        Flag f = flag(true, 25, Set.of());
        long on = IntStream.range(0, 20_000)
                .filter(i -> FlagEvaluator.isOn(FlagEvaluator.evaluate(f, "user-" + i)))
                .count();
        assertThat(on / 20_000.0).isBetween(0.23, 0.27);
    }

    @Test
    void anonymousUserOnlyGetsFullRollout() {
        assertThat(FlagEvaluator.evaluate(flag(true, 99, Set.of()), null)).isEqualTo(Reason.ROLLOUT_OUT);
        assertThat(FlagEvaluator.evaluate(flag(true, 100, Set.of()), null)).isEqualTo(Reason.ROLLOUT_IN);
    }
}
