package dev.featureflags.flag;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.util.Set;

/** Admin write body. The whole flag is replaced; there are no partial updates. */
public record FlagUpdate(
        @NotNull Boolean enabled,
        @Min(0) @Max(100) int rolloutPercent,
        @Size(max = 1000) Set<String> allowList) {
}
