package com.example.training.enrollmentapp;

import com.example.training.enrollmentapp.ProviderPolicy.Provider;
import io.micrometer.core.instrument.simple.SimpleMeterRegistry;
import java.net.SocketTimeoutException;
import java.time.Duration;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.web.client.HttpClientErrorException;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.server.ResponseStatusException;

import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertThrows;

class ProviderPolicyTest {
    private final SimpleMeterRegistry metrics = new SimpleMeterRegistry();
    private final ProviderPolicy policy = new ProviderPolicy(metrics, Duration.ZERO, Duration.ofSeconds(1));

    @Test
    void readRecoversAfterOneTimeout() {
        AtomicInteger attempts = new AtomicInteger();
        String result = policy.read(Provider.PROFILE, () -> {
            if (attempts.incrementAndGet() == 1) {
                throw timeout();
            }
            return "valid";
        });
        assertThat(result).isEqualTo("valid");
        assertThat(attempts.get()).isEqualTo(2);
        assertThat(metrics.get("training.provider.calls").tags("provider", "PROFILE", "outcome", "TIMEOUT")
                .counter().count()).isEqualTo(1);
    }

    @Test
    void readExhaustsRetryBudget() {
        AtomicInteger attempts = new AtomicInteger();
        var failure = assertThrows(ResponseStatusException.class, () -> policy.read(Provider.COURSE, () -> {
            attempts.incrementAndGet();
            throw timeout();
        }));
        assertThat(failure.getReason()).isEqualTo("COURSE_UNAVAILABLE");
        assertThat(attempts.get()).isEqualTo(2);
    }

    @Test
    void businessRejectionDoesNotRetry() {
        AtomicInteger attempts = new AtomicInteger();
        var failure = assertThrows(ResponseStatusException.class, () -> policy.read(Provider.PROFILE, () -> {
            attempts.incrementAndGet();
            throw new HttpClientErrorException(HttpStatus.NOT_FOUND);
        }));
        assertThat(failure.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(attempts.get()).isEqualTo(1);
    }

    @Test
    void failedSeatWriteIsNeverAutomaticallyRepeated() {
        AtomicInteger attempts = new AtomicInteger();
        var failure = assertThrows(ResponseStatusException.class, () -> policy.write(Provider.CLASS, () -> {
            attempts.incrementAndGet();
            throw timeout();
        }));
        assertThat(failure.getReason()).isEqualTo("CLASS_UNAVAILABLE");
        assertThat(attempts.get()).isEqualTo(1);
    }

    @Test
    void paymentOpensSkipsAndClosesAfterRecovery() throws InterruptedException {
        AtomicInteger calls = new AtomicInteger();
        for (int index = 0; index < 3; index++) {
            assertThrows(ResponseStatusException.class, () -> policy.write(Provider.PAYMENT, () -> {
                calls.incrementAndGet();
                throw timeout();
            }));
        }
        assertThat(metrics.get("training.payment.circuit.state").gauge().value()).isEqualTo(2);
        var blocked = assertThrows(ResponseStatusException.class,
                () -> policy.write(Provider.PAYMENT, calls::incrementAndGet));
        assertThat(blocked.getReason()).isEqualTo("PAYMENT_CIRCUIT_OPEN");
        assertThat(calls.get()).isEqualTo(3);
        Thread.sleep(1100);
        assertThat(policy.write(Provider.PAYMENT, calls::incrementAndGet)).isEqualTo(4);
        assertThat(metrics.get("training.payment.circuit.state").gauge().value()).isZero();
    }

    private ResourceAccessException timeout() {
        return new ResourceAccessException("Read timed out", new SocketTimeoutException());
    }
}
