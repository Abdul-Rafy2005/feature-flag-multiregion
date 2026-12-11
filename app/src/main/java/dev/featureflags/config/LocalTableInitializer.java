package dev.featureflags.config;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.stereotype.Component;
import software.amazon.awssdk.services.dynamodb.DynamoDbClient;
import software.amazon.awssdk.services.dynamodb.model.AttributeDefinition;
import software.amazon.awssdk.services.dynamodb.model.BillingMode;
import software.amazon.awssdk.services.dynamodb.model.KeySchemaElement;
import software.amazon.awssdk.services.dynamodb.model.KeyType;
import software.amazon.awssdk.services.dynamodb.model.ResourceInUseException;
import software.amazon.awssdk.services.dynamodb.model.ScalarAttributeType;

/** Local development only: create the table in DynamoDB Local. In AWS, Terraform owns it. */
@Component
@ConditionalOnProperty(name = "flags.create-table", havingValue = "true")
public class LocalTableInitializer implements ApplicationRunner {

    private static final Logger log = LoggerFactory.getLogger(LocalTableInitializer.class);

    private final DynamoDbClient dynamo;
    private final FlagProperties props;

    public LocalTableInitializer(DynamoDbClient dynamo, FlagProperties props) {
        this.dynamo = dynamo;
        this.props = props;
    }

    @Override
    public void run(ApplicationArguments args) {
        try {
            dynamo.createTable(b -> b
                    .tableName(props.tableName())
                    .billingMode(BillingMode.PAY_PER_REQUEST)
                    .attributeDefinitions(AttributeDefinition.builder()
                            .attributeName("pk").attributeType(ScalarAttributeType.S).build())
                    .keySchema(KeySchemaElement.builder()
                            .attributeName("pk").keyType(KeyType.HASH).build()));
            log.info("Created local table {}", props.tableName());
        } catch (ResourceInUseException e) {
            log.info("Local table {} already exists", props.tableName());
        }
    }
}
