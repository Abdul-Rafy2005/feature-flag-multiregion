package dev.featureflags.web;

import dev.featureflags.config.FlagProperties;
import dev.featureflags.flag.Evaluation;
import dev.featureflags.flag.Flag;
import dev.featureflags.flag.FlagRepository.WriteResult;
import dev.featureflags.flag.FlagService;
import dev.featureflags.flag.FlagUpdate;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.util.Map;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class FlagController {

    private static final String KEY_PATTERN = "[a-zA-Z0-9._-]{1,64}";

    private final FlagService service;
    private final FlagProperties props;

    public FlagController(FlagService service, FlagProperties props) {
        this.service = service;
        this.props = props;
    }

    /** Hot path. Served by every region. */
    @GetMapping("/flags/{key}/evaluate")
    public Evaluation evaluate(
            @PathVariable @Pattern(regexp = KEY_PATTERN) String key,
            @RequestParam(required = false) @Size(max = 256) String user) {
        return service.evaluate(key, user);
    }

    @GetMapping("/flags/{key}")
    public ResponseEntity<Flag> get(@PathVariable @Pattern(regexp = KEY_PATTERN) String key) {
        return ResponseEntity.of(service.get(key));
    }

    /**
     * Create or replace a flag. Writer region only. Retrying with the same Idempotency-Key
     * returns the stored result instead of writing again.
     */
    @PostMapping("/flags/{key}")
    public ResponseEntity<Flag> save(
            @PathVariable @Pattern(regexp = KEY_PATTERN) String key,
            @RequestHeader("Idempotency-Key") @Size(min = 8, max = 128) String idempotencyKey,
            @Valid @RequestBody FlagUpdate update) {
        WriteResult result = service.save(key, update, idempotencyKey);
        return ResponseEntity
                .status(result.replayed() ? HttpStatus.OK
                        : result.flag().version() == 1 ? HttpStatus.CREATED : HttpStatus.OK)
                .header("Idempotent-Replayed", Boolean.toString(result.replayed()))
                .body(result.flag());
    }

    @GetMapping("/region")
    public Map<String, Object> region() {
        return Map.of(
                "region", props.region(),
                "writerRegion", props.writerRegion(),
                "acceptsWrites", props.isWriter());
    }
}
