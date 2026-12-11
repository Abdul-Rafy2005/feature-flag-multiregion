package dev.featureflags;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.properties.ConfigurationPropertiesScan;

@SpringBootApplication
@ConfigurationPropertiesScan
public class FlagServiceApplication {

    public static void main(String[] args) {
        SpringApplication.run(FlagServiceApplication.class, args);
    }
}
