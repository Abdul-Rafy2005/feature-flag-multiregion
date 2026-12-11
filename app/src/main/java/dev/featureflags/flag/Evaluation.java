package dev.featureflags.flag;

/**
 * Result of evaluating one flag for one user.
 *
 * @param source  where the flag definition came from: CACHE or DATABASE
 * @param region  region that served the request (shows failover in test output)
 */
public record Evaluation(
        String flagKey,
        String user,
        boolean value,
        Reason reason,
        long version,
        Source source,
        String region) {

    public enum Reason { NOT_FOUND, DISABLED, ALLOW_LIST, ROLLOUT_IN, ROLLOUT_OUT }

    public enum Source { CACHE, DATABASE }
}
