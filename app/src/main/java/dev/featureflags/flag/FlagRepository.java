package dev.featureflags.flag;

import dev.featureflags.config.FlagProperties;
import java.time.Duration;
import java.time.Instant;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import org.springframework.stereotype.Repository;
import software.amazon.awssdk.services.dynamodb.DynamoDbClient;
import software.amazon.awssdk.services.dynamodb.model.AttributeValue;
import software.amazon.awssdk.services.dynamodb.model.CancellationReason;
import software.amazon.awssdk.services.dynamodb.model.GetItemRequest;
import software.amazon.awssdk.services.dynamodb.model.Put;
import software.amazon.awssdk.services.dynamodb.model.TransactWriteItem;
import software.amazon.awssdk.services.dynamodb.model.TransactWriteItemsRequest;
import software.amazon.awssdk.services.dynamodb.model.TransactionCanceledException;

/**
 * DynamoDB access. One table, two item types under the same partition key:
 * {@code FLAG#<key>} holds a flag, {@code IDEM#<idempotency key>} records an applied write.
 */
@Repository
public class FlagRepository {

    private static final String FLAG_PREFIX = "FLAG#";
    private static final String IDEM_PREFIX = "IDEM#";
    private static final Duration IDEMPOTENCY_WINDOW = Duration.ofHours(24);

    private final DynamoDbClient dynamo;
    private final FlagProperties props;

    public FlagRepository(DynamoDbClient dynamo, FlagProperties props) {
        this.dynamo = dynamo;
        this.props = props;
    }

    public Optional<Flag> find(String key) {
        return find(key, false);
    }

    /** Strongly consistent reads are only consistent within this region's replica. */
    private Optional<Flag> find(String key, boolean consistent) {
        Map<String, AttributeValue> item = dynamo.getItem(GetItemRequest.builder()
                .tableName(props.tableName())
                .key(Map.of("pk", s(FLAG_PREFIX + key)))
                .consistentRead(consistent)
                .build()).item();
        return item == null || item.isEmpty() ? Optional.empty() : Optional.of(toFlag(item));
    }

    /**
     * Replaces a flag exactly once per idempotency key, in one transaction:
     * <ol>
     *   <li>insert {@code IDEM#<idempotencyKey>}, failing if it already exists (a retry);</li>
     *   <li>write the flag with version + 1, failing if someone else changed it meanwhile.</li>
     * </ol>
     */
    public WriteResult save(String key, FlagUpdate update, String idempotencyKey) {
        Optional<Flag> current = find(key, true);
        long nextVersion = current.map(Flag::version).orElse(0L) + 1;
        Instant now = Instant.now();

        Flag flag = new Flag(key, update.enabled(), update.rolloutPercent(), update.allowList(),
                nextVersion, now, props.region());

        Map<String, AttributeValue> idemItem = Map.of(
                "pk", s(IDEM_PREFIX + idempotencyKey),
                "flagKey", s(key),
                "version", n(nextVersion),
                "expiresAt", n(now.plus(IDEMPOTENCY_WINDOW).getEpochSecond()));

        Put flagPut = current.isPresent()
                ? Put.builder().tableName(props.tableName()).item(toItem(flag))
                        .conditionExpression("version = :expected")
                        .expressionAttributeValues(Map.of(":expected", n(current.get().version())))
                        .build()
                : Put.builder().tableName(props.tableName()).item(toItem(flag))
                        .conditionExpression("attribute_not_exists(pk)")
                        .build();

        try {
            dynamo.transactWriteItems(TransactWriteItemsRequest.builder()
                    .transactItems(
                            TransactWriteItem.builder().put(Put.builder()
                                    .tableName(props.tableName())
                                    .item(idemItem)
                                    .conditionExpression("attribute_not_exists(pk)")
                                    .build()).build(),
                            TransactWriteItem.builder().put(flagPut).build())
                    .build());
            return new WriteResult(flag, false);
        } catch (TransactionCanceledException e) {
            List<CancellationReason> reasons = e.cancellationReasons();
            if (failed(reasons, 0)) {
                return replay(key, idempotencyKey);
            }
            if (failed(reasons, 1)) {
                throw new ConcurrentWriteException(key);
            }
            throw e;
        }
    }

    private WriteResult replay(String key, String idempotencyKey) {
        Map<String, AttributeValue> idem = dynamo.getItem(GetItemRequest.builder()
                .tableName(props.tableName())
                .key(Map.of("pk", s(IDEM_PREFIX + idempotencyKey)))
                .consistentRead(true)
                .build()).item();
        if (idem != null && !key.equals(idem.get("flagKey").s())) {
            throw new IdempotencyKeyReuseException(idempotencyKey);
        }
        Flag flag = find(key, true).orElseThrow(() -> new ConcurrentWriteException(key));
        return new WriteResult(flag, true);
    }

    private static boolean failed(List<CancellationReason> reasons, int index) {
        return reasons != null && reasons.size() > index
                && "ConditionalCheckFailed".equals(reasons.get(index).code());
    }

    private static Map<String, AttributeValue> toItem(Flag flag) {
        Map<String, AttributeValue> item = new HashMap<>();
        item.put("pk", s(FLAG_PREFIX + flag.key()));
        item.put("flagKey", s(flag.key()));
        item.put("enabled", AttributeValue.fromBool(flag.enabled()));
        item.put("rolloutPercent", n(flag.rolloutPercent()));
        item.put("version", n(flag.version()));
        item.put("updatedAt", s(flag.updatedAt().toString()));
        item.put("updatedRegion", s(flag.updatedRegion()));
        if (!flag.allowList().isEmpty()) { // DynamoDB rejects empty sets
            item.put("allowList", AttributeValue.fromSs(List.copyOf(flag.allowList())));
        }
        return item;
    }

    private static Flag toFlag(Map<String, AttributeValue> item) {
        AttributeValue allow = item.get("allowList");
        return new Flag(
                item.get("flagKey").s(),
                item.get("enabled").bool(),
                Integer.parseInt(item.get("rolloutPercent").n()),
                allow == null ? Set.of() : Set.copyOf(allow.ss()),
                Long.parseLong(item.get("version").n()),
                Instant.parse(item.get("updatedAt").s()),
                item.get("updatedRegion").s());
    }

    private static AttributeValue s(String value) {
        return AttributeValue.fromS(value);
    }

    private static AttributeValue n(long value) {
        return AttributeValue.fromN(Long.toString(value));
    }

    /** @param replayed true when this idempotency key was already applied and nothing changed */
    public record WriteResult(Flag flag, boolean replayed) {
    }

    public static class ConcurrentWriteException extends RuntimeException {
        public ConcurrentWriteException(String key) {
            super("Flag '" + key + "' was changed by another write; retry with a new Idempotency-Key");
        }
    }

    public static class IdempotencyKeyReuseException extends RuntimeException {
        public IdempotencyKeyReuseException(String idempotencyKey) {
            super("Idempotency-Key '" + idempotencyKey + "' was already used for a different flag");
        }
    }
}
