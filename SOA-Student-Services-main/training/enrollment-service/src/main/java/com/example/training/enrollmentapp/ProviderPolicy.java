package com.example.training.enrollmentapp;

import io.github.resilience4j.circuitbreaker.CallNotPermittedException;
import io.github.resilience4j.circuitbreaker.CircuitBreaker;
import io.github.resilience4j.circuitbreaker.CircuitBreakerConfig;
import io.micrometer.core.instrument.Gauge;
import io.micrometer.core.instrument.MeterRegistry;
import java.net.SocketTimeoutException;
import java.net.http.HttpTimeoutException;
import java.time.Duration;
import java.util.concurrent.TimeUnit;
import java.util.function.Supplier;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestClientResponseException;
import org.springframework.web.server.ResponseStatusException;

@Component
class ProviderPolicy {
    enum Provider { PROFILE, COURSE, CLASS, PAYMENT }
    enum Outcome { SUCCESS, REJECTED, TIMEOUT, CONNECTION, UPSTREAM, INVALID_RESPONSE, CIRCUIT_OPEN }
    private static final Logger log = LoggerFactory.getLogger(ProviderPolicy.class);
    private final MeterRegistry metrics;
    private final CircuitBreaker payment;
    private final Duration retryDelay;

    ProviderPolicy(MeterRegistry metrics, @Value("${provider.read-retry-delay:80ms}") Duration retryDelay,
            @Value("${provider.payment-open-duration:10s}") Duration openDuration) {
        this.metrics = metrics;
        this.retryDelay = retryDelay;
        this.payment = CircuitBreaker.of("payment", CircuitBreakerConfig.custom()
                .slidingWindowSize(3)
                .minimumNumberOfCalls(3)
                .failureRateThreshold(100)
                .waitDurationInOpenState(openDuration)
                .permittedNumberOfCallsInHalfOpenState(1)
                .ignoreException(error -> error instanceof ProviderFailure failure && failure.outcome == Outcome.REJECTED)
                .build());
        payment.getEventPublisher().onStateTransition(event ->
                log.info("provider=PAYMENT circuit={}", event.getStateTransition()));
        Gauge.builder("training.payment.circuit.state", payment, circuit -> switch (circuit.getState()) {
            case OPEN, FORCED_OPEN -> 2;
            case HALF_OPEN -> 1;
            default -> 0;
        }).register(metrics);
    }

    <T> T read(Provider provider, Supplier<T> request) {
        try {
            return attempt(provider, 1, request);
        } catch (ProviderFailure failure) {
            if (!failure.retryable) {
                throw failure.asHttp(provider);
            }
            try {
                TimeUnit.NANOSECONDS.sleep(retryDelay.toNanos());
                return attempt(provider, 2, request);
            } catch (InterruptedException interrupted) {
                Thread.currentThread().interrupt();
                throw failure.asHttp(provider);
            } catch (ProviderFailure last) {
                throw last.asHttp(provider);
            }
        }
    }

    <T> T write(Provider provider, Supplier<T> request) {
        try {
            return provider == Provider.PAYMENT
                    ? payment.executeSupplier(() -> attempt(provider, 1, request))
                    : attempt(provider, 1, request);
        } catch (CallNotPermittedException ex) {
            record(provider, Outcome.CIRCUIT_OPEN, 1, 0);
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "PAYMENT_CIRCUIT_OPEN");
        } catch (ProviderFailure failure) {
            throw failure.asHttp(provider);
        }
    }

    private <T> T attempt(Provider provider, int number, Supplier<T> request) {
        long started = System.nanoTime();
        Outcome outcome = Outcome.SUCCESS;
        try {
            T result = request.get();
            if (result == null) {
                throw new RestClientException("Missing provider response");
            }
            return result;
        } catch (RestClientResponseException ex) {
            int status = ex.getStatusCode().value();
            if (status == 404 || status == 409) {
                outcome = Outcome.REJECTED;
                throw new ProviderFailure(outcome, false, HttpStatus.valueOf(status));
            }
            outcome = Outcome.UPSTREAM;
            throw new ProviderFailure(outcome, status == 502 || status == 503 || status == 504);
        } catch (ResourceAccessException ex) {
            outcome = isTimeout(ex) ? Outcome.TIMEOUT : Outcome.CONNECTION;
            throw new ProviderFailure(outcome, true);
        } catch (IllegalStateException ex) {
            // Spring Cloud LoadBalancer uses IllegalStateException for a missing instance.
            outcome = Outcome.CONNECTION;
            throw new ProviderFailure(outcome, true);
        } catch (RestClientException ex) {
            outcome = Outcome.INVALID_RESPONSE;
            throw new ProviderFailure(outcome, false);
        } finally {
            record(provider, outcome, number, System.nanoTime() - started);
        }
    }

    private void record(Provider provider, Outcome outcome, int attempt, long nanos) {
        String[] tags = {"provider", provider.name(), "outcome", outcome.name()};
        metrics.counter("training.provider.calls", tags).increment();
        metrics.timer("training.provider.duration", tags).record(nanos, TimeUnit.NANOSECONDS);
        if (outcome != Outcome.SUCCESS) {
            log.warn("provider={} outcome={} attempt={} durationMs={}", provider, outcome, attempt,
                    TimeUnit.NANOSECONDS.toMillis(nanos));
        }
    }

    private boolean isTimeout(Throwable error) {
        for (Throwable cause = error; cause != null; cause = cause.getCause()) {
            if (cause instanceof SocketTimeoutException || cause instanceof HttpTimeoutException) {
                return true;
            }
        }
        return false;
    }

    private static final class ProviderFailure extends RuntimeException {
        private final Outcome outcome;
        private final boolean retryable;
        private final HttpStatus status;

        private ProviderFailure(Outcome outcome, boolean retryable) {
            this(outcome, retryable, HttpStatus.SERVICE_UNAVAILABLE);
        }

        private ProviderFailure(Outcome outcome, boolean retryable, HttpStatus status) {
            this.outcome = outcome;
            this.retryable = retryable;
            this.status = status;
        }

        private ResponseStatusException asHttp(Provider provider) {
            String suffix = outcome == Outcome.REJECTED ? "_REJECTED" : "_UNAVAILABLE";
            return new ResponseStatusException(status, provider + suffix);
        }
    }
}
