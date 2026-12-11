package dev.featureflags.health;

import dev.featureflags.config.FlagProperties;
import java.time.Duration;
import java.time.Instant;
import java.util.Map;
import org.springframework.boot.health.contributor.Health;
import org.springframework.boot.health.contributor.HealthIndicator;
import org.springframework.stereotype.Component;
import software.amazon.awssdk.services.dynamodb.DynamoDbClient;
import software.amazon.awssdk.services.dynamodb.model.AttributeValue;
import software.amazon.awssdk.services.dynamodb.model.GetItemRequest;

/**
 * The region is healthy only if it can read its DynamoDB replica. This is what the ALB and
 * Route 53 health checks see. Route 53 alone probes from many locations every 10 s, so the
 * result is cached briefly to keep the probe cost flat.
 */
@Component("dynamodb")
public class DynamoDbHealthIndicator implements HealthIndicator {

    private static final Duration CACHE_FOR = Duration.ofSeconds(3);

    private final DynamoDbClient dynamo;
    private final FlagProperties props;
    private volatile Health last;
    private volatile Instant checkedAt = Instant.EPOCH;

    public DynamoDbHealthIndicator(DynamoDbClient dynamo, FlagProperties props) {
        this.dynamo = dynamo;
        this.props = props;
    }

    @Override
    public Health health() {
        if (last != null && Instant.now().isBefore(checkedAt.plus(CACHE_FOR))) {
            return last;
        }
        Health result;
        try {
            dynamo.getItem(GetItemRequest.builder()
                    .tableName(props.tableName())
                    .key(Map.of("pk", AttributeValue.fromS("HEALTH")))
                    .build());
            result = Health.up().withDetail("table", props.tableName())
                    .withDetail("region", props.region()).build();
        } catch (RuntimeException e) {
            result = Health.down(e).withDetail("region", props.region()).build();
        }
        last = result;
        checkedAt = Instant.now();
        return result;
    }
}
