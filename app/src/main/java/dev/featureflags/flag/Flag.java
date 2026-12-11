package dev.featureflags.flag;

import java.time.Instant;
import java.util.Set;

/**
 * A feature flag.
 *
 * @param rolloutPercent share of users (0-100) who get {@code true}, by stable hash of flag key + user
 * @param allowList      users who always get {@code true} while the flag is enabled
 * @param version        incremented on every write; used for optimistic locking
 * @param updatedRegion  region that accepted the write (always the writer region)
 */
public record Flag(
        String key,
        boolean enabled,
        int rolloutPercent,
        Set<String> allowList,
        long version,
        Instant updatedAt,
        String updatedRegion) {

    public Flag {
        allowList = allowList == null ? Set.of() : Set.copyOf(allowList);
    }
}
