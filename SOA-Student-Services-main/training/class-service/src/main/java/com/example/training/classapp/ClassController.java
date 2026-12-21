package com.example.training.classapp;

import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
class ClassController {
    private final JdbcClient db;

    ClassController(JdbcClient db) {
        this.db = db;
    }

    @GetMapping("/api/v1/classes")
    List<Map<String, Object>> classes() {
        return db.sql("""
                SELECT c.code, c.course_code AS "courseCode", c.capacity,
                       c.capacity - (SELECT count(*) FROM reservations WHERE class_code = c.code) AS "availableSeats"
                FROM classes c ORDER BY c.code
                """).query().listOfRows();
    }

    @PutMapping("/internal/classes/{code}/reservations/{id}")
    @Transactional
    Map<String, String> reserve(@PathVariable String code, @PathVariable UUID id, @RequestBody SeatRequest request) {
        var classroom = db.sql("SELECT * FROM classes WHERE code = :code FOR UPDATE")
                .param("code", code).query(Classroom.class).optional()
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "CLASS_NOT_FOUND"));
        if (!classroom.courseCode().equals(request.courseCode())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "CLASS_COURSE_MISMATCH");
        }
        var existing = db.sql("SELECT class_code FROM reservations WHERE id = :id")
                .param("id", id).query(String.class).optional();
        if (existing.isPresent()) {
            if (!existing.get().equals(code)) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "RESERVATION_MISMATCH");
            }
        } else {
            long reserved = db.sql("SELECT count(*) FROM reservations WHERE class_code = :code")
                    .param("code", code).query(Long.class).single();
            if (reserved >= classroom.capacity()) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "CLASS_FULL");
            }
            db.sql("INSERT INTO reservations (id, class_code) VALUES (:id, :code)")
                    .param("id", id).param("code", code).update();
        }
        return Map.of("status", "RESERVED");
    }

    @DeleteMapping("/internal/classes/{code}/reservations/{id}")
    void release(@PathVariable String code, @PathVariable UUID id) {
        db.sql("DELETE FROM reservations WHERE id=:id AND class_code=:code")
                .param("id", id).param("code", code).update();
    }

    record Classroom(String code, String courseCode, int capacity) {}
    record SeatRequest(String courseCode) {}
}
