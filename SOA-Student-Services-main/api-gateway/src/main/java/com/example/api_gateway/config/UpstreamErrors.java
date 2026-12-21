package com.example.api_gateway.config;

import java.net.SocketTimeoutException;
import java.net.http.HttpTimeoutException;
import java.util.Map;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.client.HttpServerErrorException;
import org.springframework.web.client.ResourceAccessException;

@RestControllerAdvice
class UpstreamErrors {
    private static final Logger LOG = LoggerFactory.getLogger(UpstreamErrors.class);

    @ExceptionHandler(HttpServerErrorException.class)
    ResponseEntity<Map<String, String>> upstreamStatus(HttpServerErrorException error) {
        LOG.warn("upstreamStatus={}", error.getStatusCode().value());
        return ResponseEntity.status(error.getStatusCode()).body(Map.of("code", "GATEWAY_UPSTREAM_FAILURE"));
    }

    @ExceptionHandler(ResourceAccessException.class)
    ResponseEntity<Map<String, String>> upstreamConnection(ResourceAccessException error) {
        Throwable cause = error.getMostSpecificCause();
        boolean timeout = cause instanceof SocketTimeoutException || cause instanceof HttpTimeoutException;
        HttpStatus status = timeout ? HttpStatus.GATEWAY_TIMEOUT : HttpStatus.SERVICE_UNAVAILABLE;
        LOG.warn("upstreamFailure={} status={}", cause.getClass().getSimpleName(), status.value());
        return ResponseEntity.status(status).body(Map.of("code", timeout ? "GATEWAY_TIMEOUT" : "GATEWAY_UPSTREAM_FAILURE"));
    }
}
