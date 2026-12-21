package com.example.training.courseapp;

import java.util.List;
import java.util.Map;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
class CourseController {
    private final JdbcClient db;

    CourseController(JdbcClient db) {
        this.db = db;
    }

    @GetMapping("/api/v1/courses")
    List<Map<String, Object>> courses() {
        return db.sql("SELECT code, title, tuition FROM courses WHERE active ORDER BY code").query().listOfRows();
    }

    @GetMapping("/internal/courses/{code}")
    Map<String, Object> course(@PathVariable String code) {
        var rows = db.sql("SELECT code, tuition, prerequisite_code AS \"prerequisiteCode\" FROM courses WHERE code = :code AND active")
                .param("code", code).query().listOfRows();
        if (rows.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "COURSE_NOT_FOUND");
        }
        return rows.get(0);
    }
}
