package dev.featureflags.web;

import dev.featureflags.flag.FlagRepository.ConcurrentWriteException;
import dev.featureflags.flag.FlagRepository.IdempotencyKeyReuseException;
import dev.featureflags.flag.FlagService.NotWriterRegionException;
import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;

@RestControllerAdvice
public class ApiExceptionHandler {

    /** 409 rather than 5xx: the client did nothing wrong, it reached a read-only region. */
    @ExceptionHandler(NotWriterRegionException.class)
    ProblemDetail notWriter(NotWriterRegionException e) {
        return ProblemDetail.forStatusAndDetail(HttpStatus.CONFLICT, e.getMessage());
    }

    @ExceptionHandler(ConcurrentWriteException.class)
    ProblemDetail concurrent(ConcurrentWriteException e) {
        return ProblemDetail.forStatusAndDetail(HttpStatus.CONFLICT, e.getMessage());
    }

    @ExceptionHandler(IdempotencyKeyReuseException.class)
    ProblemDetail reuse(IdempotencyKeyReuseException e) {
        return ProblemDetail.forStatusAndDetail(HttpStatus.UNPROCESSABLE_CONTENT, e.getMessage());
    }
}
