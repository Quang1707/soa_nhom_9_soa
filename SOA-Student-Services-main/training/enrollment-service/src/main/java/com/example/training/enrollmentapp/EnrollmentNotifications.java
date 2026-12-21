package com.example.training.enrollmentapp;

import com.example.training.common.CorrelationFilter;
import java.nio.charset.StandardCharsets;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.slf4j.MDC;
import org.springframework.amqp.core.Message;
import org.springframework.amqp.core.MessageDeliveryMode;
import org.springframework.amqp.core.MessageProperties;
import org.springframework.amqp.core.Queue;
import org.springframework.amqp.rabbit.connection.CorrelationData;
import org.springframework.amqp.rabbit.core.RabbitTemplate;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.scheduling.annotation.Scheduled;

@Configuration
class EnrollmentNotifications {
    private static final Logger log = LoggerFactory.getLogger(EnrollmentNotifications.class);
    private static final String QUEUE = "profile_events_queue";
    private final JdbcClient db;
    private final RabbitTemplate rabbit;

    EnrollmentNotifications(JdbcClient db, RabbitTemplate rabbit) {
        this.db = db;
        this.rabbit = rabbit;
    }

    @Bean
    Queue enrollmentEventQueue() {
        return new Queue(QUEUE, true);
    }

    @Scheduled(fixedDelay = 5000)
    void publishPending() {
        try {
            var events = db.sql("SELECT id, correlation_id FROM enrollment_outbox ORDER BY created_at LIMIT 20")
                    .query(OutboxEvent.class).list();
            for (OutboxEvent event : events) {
                UUID id = event.id();
                var payload = """
                        {"eventId":"%s","action":"ENROLLMENT_COMPLETED","description":"Enrollment confirmed"}
                        """.formatted(id);
                var properties = new MessageProperties();
                properties.setContentType(MessageProperties.CONTENT_TYPE_JSON);
                properties.setDeliveryMode(MessageDeliveryMode.PERSISTENT);
                if (event.correlationId() != null) {
                    properties.setHeader(CorrelationFilter.HEADER, event.correlationId());
                }
                try (var context = MDC.putCloseable(CorrelationFilter.MDC_KEY, event.correlationId())) {
                    var delivery = new CorrelationData();
                    rabbit.send("", QUEUE, new Message(payload.getBytes(StandardCharsets.UTF_8), properties), delivery);
                    if (!delivery.getFuture().get(2, TimeUnit.SECONDS).ack() || delivery.getReturned() != null) {
                        throw new IllegalStateException("Notification was not routed");
                    }
                    db.sql("DELETE FROM enrollment_outbox WHERE id = :id").param("id", id).update();
                    log.info("enrollment={} stage=notification_published", id);
                }
            }
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
        } catch (Exception ex) {
            log.warn("stage=notification_pending failure={}", ex.getClass().getSimpleName());
        }
    }

    record OutboxEvent(UUID id, String correlationId) {}
}
