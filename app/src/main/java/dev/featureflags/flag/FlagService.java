package dev.featureflags.flag;

import dev.featureflags.config.FlagProperties;
import dev.featureflags.flag.Evaluation.Reason;
import dev.featureflags.flag.Evaluation.Source;
import dev.featureflags.flag.FlagRepository.WriteResult;
import java.util.Optional;
import org.springframework.stereotype.Service;

@Service
public class FlagService {

    private final FlagRepository repository;
    private final FlagCache cache;
    private final FlagProperties props;

    public FlagService(FlagRepository repository, FlagCache cache, FlagProperties props) {
        this.repository = repository;
        this.cache = cache;
        this.props = props;
    }

    /** Read-through: Redis, then this region's DynamoDB replica. */
    public Evaluation evaluate(String key, String user) {
        Source source = Source.CACHE;
        Optional<Flag> flag;
        Optional<Optional<Flag>> cached = cache.get(key);
        if (cached.isPresent()) {
            flag = cached.get();
        } else {
            source = Source.DATABASE;
            flag = repository.find(key);
            cache.put(key, flag);
        }

        Reason reason = FlagEvaluator.evaluate(flag.orElse(null), user);
        return new Evaluation(key, user, FlagEvaluator.isOn(reason), reason,
                flag.map(Flag::version).orElse(0L), source, props.region());
    }

    /** Uncached read of the flag definition, for admin use. */
    public Optional<Flag> get(String key) {
        return repository.find(key);
    }

    /**
     * Single-writer rule: only the writer region accepts changes. The other region's
     * cache is not touched; it catches up when its TTL expires (the measured stale window).
     */
    public WriteResult save(String key, FlagUpdate update, String idempotencyKey) {
        if (!props.isWriter()) {
            throw new NotWriterRegionException(props.region(), props.writerRegion());
        }
        WriteResult result = repository.save(key, update, idempotencyKey);
        cache.evict(key);
        return result;
    }

    public static class NotWriterRegionException extends RuntimeException {
        public NotWriterRegionException(String region, String writerRegion) {
            super("Region " + region + " is read-only; writes go to " + writerRegion);
        }
    }
}
