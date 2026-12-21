package com.example.training.enrollmentapp;

import com.example.training.common.CorrelationFilter;
import com.example.training.enrollmentapp.ProviderPolicy.Provider;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.cloud.client.loadbalancer.LoadBalanced;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;
import org.springframework.web.server.ResponseStatusException;

@Service
class EnrollmentService {
    private static final Logger log = LoggerFactory.getLogger(EnrollmentService.class);
    private final JdbcClient db;
    private final RestClient providers;
    private final ProviderPolicy policy;

    EnrollmentService(JdbcClient db, @LoadBalanced RestClient.Builder builder, ProviderPolicy policy) {
        this.db = db;
        this.providers = builder.build();
        this.policy = policy;
    }

    Enrollment enroll(String student, String course, String classroom) {
        UUID id = UUID.nameUUIDFromBytes((student + ":" + classroom).getBytes(StandardCharsets.UTF_8));
        Optional<Enrollment> existing = find(id);
        if (existing.isPresent()) {
            if (!existing.get().courseCode().equals(course)) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "ENROLLMENT_COURSE_MISMATCH");
            }
            return pay(existing.get());
        }

        policy.read(Provider.PROFILE, () -> {
            var profile = providers.get().uri("http://profile-service/api/v1/profiles/{student}", student)
                    .retrieve().body(Student.class);
            if (profile == null || !student.equals(profile.studentId())) {
                throw new RestClientException("Invalid student response");
            }
            return profile;
        });
        var offering = policy.read(Provider.COURSE, () -> {
            var result = providers.get().uri("http://course-service/internal/courses/{course}", course)
                    .retrieve().body(Course.class);
            if (result == null || result.tuition() <= 0) {
                throw new RestClientException("Invalid course response");
            }
            return result;
        });
        if (offering.prerequisiteCode() != null && !db.sql("""
                SELECT EXISTS(SELECT 1 FROM course_completions WHERE student_id=:student AND course_code=:course)
                """).param("student", student).param("course", offering.prerequisiteCode()).query(Boolean.class).single()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "PREREQUISITE_REQUIRED");
        }
        policy.write(Provider.CLASS, () -> {
            var receipt = providers.put().uri("http://class-service/internal/classes/{classroom}/reservations/{id}", classroom, id)
                    .body(Map.of("courseCode", course)).retrieve().body(Reservation.class);
            if (receipt == null || !"RESERVED".equals(receipt.status())) {
                throw new RestClientException("Invalid reservation response");
            }
            return receipt;
        });

        db.sql("""
                INSERT INTO enrollments (id, student_id, course_code, class_code, tuition)
                VALUES (:id, :student, :course, :classroom, :tuition) ON CONFLICT (id) DO NOTHING
                """).param("id", id).param("student", student).param("course", course)
                .param("classroom", classroom).param("tuition", offering.tuition()).update();
        log.info("enrollment={} stage=seat_reserved", id);
        return pay(require(id));
    }

    Enrollment pay(Enrollment enrollment) {
        if (enrollment.status().equals("CANCELLED")) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "ENROLLMENT_CANCELLED");
        }
        if (enrollment.status().equals("PAYMENT_FAILED") || enrollment.status().equals("ENROLLED")) {
            return enrollment;
        }
        UUID id = enrollment.id();
        try {
            policy.write(Provider.PAYMENT, () -> {
                var receipt = providers.put().uri("http://payment-service/internal/payments/{id}", id)
                        .body(Map.of("amount", enrollment.tuition())).retrieve().body(Receipt.class);
                if (receipt == null || !id.equals(receipt.enrollmentId()) || receipt.amount() != enrollment.tuition()
                        || !"PAID".equals(receipt.status())) {
                    throw new RestClientException("Invalid payment receipt");
                }
                return receipt;
            });
        } catch (ResponseStatusException ex) {
            if (ex.getStatusCode() == HttpStatus.CONFLICT) {
                db.sql("UPDATE enrollments SET status='PAYMENT_FAILED' WHERE id=:id AND status='PENDING_PAYMENT'")
                        .param("id", id).update();
            }
            log.warn("enrollment={} stage=payment_unconfirmed reason={}", id, ex.getReason());
            return require(id);
        }

        int completed = db.sql("""
                WITH completed AS (
                    UPDATE enrollments SET status = 'ENROLLED'
                    WHERE id = :id AND status = 'PENDING_PAYMENT' RETURNING id
                )
                INSERT INTO enrollment_outbox (id, correlation_id) SELECT id, :correlationId FROM completed
                """).param("id", id).param("correlationId", CorrelationFilter.currentId(), java.sql.Types.VARCHAR)
                .update();
        if (completed > 0) {
            log.info("enrollment={} stage=payment_confirmed", id);
        }
        return require(id);
    }

    @org.springframework.transaction.annotation.Transactional
    Enrollment cancel(UUID id) {
        Enrollment enrollment = db.sql("SELECT * FROM enrollments WHERE id=:id FOR UPDATE")
                .param("id", id).query(Enrollment.class).single();
        if ("CANCELLED".equals(enrollment.status())) {
            return enrollment;
        }
        if ("PENDING_PAYMENT".equals(enrollment.status())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "RECONCILE_PAYMENT_FIRST");
        }
        policy.write(Provider.CLASS, () -> {
            providers.delete().uri("http://class-service/internal/classes/{code}/reservations/{id}",
                    enrollment.classCode(), id).retrieve().toBodilessEntity();
            return true;
        });
        db.sql("UPDATE enrollments SET status='CANCELLED' WHERE id=:id").param("id", id).update();
        return require(id);
    }

    Enrollment require(UUID id) {
        return find(id).orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "ENROLLMENT_NOT_FOUND"));
    }

    List<Enrollment> forStudent(String student) {
        return db.sql("SELECT * FROM enrollments WHERE student_id = :student ORDER BY class_code")
                .param("student", student).query(Enrollment.class).list();
    }

    private Optional<Enrollment> find(UUID id) {
        return db.sql("SELECT * FROM enrollments WHERE id = :id").param("id", id)
                .query(Enrollment.class).optional();
    }

    record Student(String studentId) {}
    record Course(long tuition, String prerequisiteCode) {}
    record Reservation(String status) {}
    record Receipt(UUID enrollmentId, long amount, String status) {}
    record Enrollment(UUID id, String studentId, String courseCode, String classCode, long tuition, String status) {}
}
