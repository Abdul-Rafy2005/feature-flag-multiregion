package dev.featureflags.config;

import java.time.Duration;
import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * @param region         region this instance runs in
 * @param writerRegion   the only region allowed to accept admin writes
 * @param tableName      DynamoDB table (same name in every region of the global table)
 * @param dynamodbEndpoint endpoint override for DynamoDB Local; blank in AWS
 * @param createTable    create the table on startup (local development only)
 * @param cacheTtl       how long a flag stays in Redis; bounds the cross-region stale-read window
 * @param missingTtl     how long a "flag does not exist" answer is cached
 */
@ConfigurationProperties(prefix = "flags")
public record FlagProperties(
        String region,
        String writerRegion,
        String tableName,
        String dynamodbEndpoint,
        boolean createTable,
        Duration cacheTtl,
        Duration missingTtl) {

    public boolean isWriter() {
        return region.equals(writerRegion);
    }
}
