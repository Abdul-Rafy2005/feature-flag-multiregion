package dev.featureflags.flag;

import dev.featureflags.config.FlagProperties;
import io.micrometer.core.instrument.Counter;
import io.micrometer.core.instrument.MeterRegistry;
import java.time.Instant;
import java.util.Arrays;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.stream.Collectors;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.data.redis.core.StringRedisTemplate;
import org.springframework.stereotype.Component;

/**
 * Regional Redis cache in front of DynamoDB. Fail-open: any Redis error is treated as a
 * miss, so a broken cache costs latency, never availability.
 *
 * <p>Flags are stored as Redis hashes. A flag that does not exist is cached as a hash with
 * only {@code missing=1}, for a shorter TTL, so unknown keys do not hammer DynamoDB.
 */
@Component
public class FlagCache {

    private static final Logger log = LoggerFactory.getLogger(FlagCache.class);

    private final StringRedisTemplate redis;
    private final FlagProperties props;
    private final Counter hits;
    private final Counter misses;
    private final Counter errors;

    public FlagCache(StringRedisTemplate redis, FlagProperties props, MeterRegistry meters) {
        this.redis = redis;
        this.props = props;
        this.hits = meters.counter("flags.cache", "result", "hit");
        this.misses = meters.counter("flags.cache", "result", "miss");
        this.errors = meters.counter("flags.cache", "result", "error");
    }

    /** Empty = not cached. Present but empty inner = cached as "does not exist". */
    public Optional<Optional<Flag>> get(String key) {
        try {
            Map<Object, Object> hash = redis.opsForHash().entries(redisKey(key));
            if (hash.isEmpty()) {
                misses.increment();
                return Optional.empty();
            }
            hits.increment();
            if (hash.containsKey("missing")) {
                return Optional.of(Optional.empty());
            }
            return Optional.of(Optional.of(fromHash(key, hash)));
        } catch (RuntimeException e) {
            errors.increment();
            log.warn("Redis read failed for {}: {}", key, e.toString());
            return Optional.empty();
        }
    }

    public void put(String key, Optional<Flag> flag) {
        try {
            String rk = redisKey(key);
            redis.opsForHash().putAll(rk, flag.map(FlagCache::toHash).orElse(Map.of("missing", "1")));
            redis.expire(rk, flag.isPresent() ? props.cacheTtl() : props.missingTtl());
        } catch (RuntimeException e) {
            errors.increment();
            log.warn("Redis write failed for {}: {}", key, e.toString());
        }
    }

    public void evict(String key) {
        try {
            redis.delete(redisKey(key));
        } catch (RuntimeException e) {
            errors.increment();
            log.warn("Redis evict failed for {}: {}", key, e.toString());
        }
    }

    private static String redisKey(String key) {
        return "flag:" + key;
    }

    private static Map<String, String> toHash(Flag f) {
        return Map.of(
                "enabled", Boolean.toString(f.enabled()),
                "rolloutPercent", Integer.toString(f.rolloutPercent()),
                "allowList", String.join(",", f.allowList()),
                "version", Long.toString(f.version()),
                "updatedAt", f.updatedAt().toString(),
                "updatedRegion", f.updatedRegion());
    }

    private static Flag fromHash(String key, Map<Object, Object> h) {
        String allow = (String) h.get("allowList");
        Set<String> allowList = allow == null || allow.isEmpty()
                ? Set.of()
                : Arrays.stream(allow.split(",")).collect(Collectors.toSet());
        return new Flag(
                key,
                Boolean.parseBoolean((String) h.get("enabled")),
                Integer.parseInt((String) h.get("rolloutPercent")),
                allowList,
                Long.parseLong((String) h.get("version")),
                Instant.parse((String) h.get("updatedAt")),
                (String) h.get("updatedRegion"));
    }
}
