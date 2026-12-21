package com.example.training.enrollmentapp;

import io.jsonwebtoken.Claims;
import io.jsonwebtoken.JwtException;
import io.jsonwebtoken.JwtParser;
import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.security.Keys;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/enrollments")
class EnrollmentController {
    private final EnrollmentService service;
    private final JwtParser tokens;

    EnrollmentController(EnrollmentService service, @Value("${JWT_SECRET}") String secret,
            @Value("${JWT_ISSUER:student-profile-auth-service}") String issuer) {
        this.service = service;
        this.tokens = Jwts.parserBuilder().requireIssuer(issuer)
                .setSigningKey(Keys.hmacShaKeyFor(secret.getBytes(StandardCharsets.UTF_8))).build();
    }

    @PostMapping
    ResponseEntity<EnrollmentService.Enrollment> enroll(
            @RequestHeader(value = HttpHeaders.AUTHORIZATION, required = false) String auth,
            @RequestBody Request request) {
        String student = id(request.studentId(), 20);
        authorize(claims(auth), student);
        var result = service.enroll(student, id(request.courseCode(), 30), id(request.classCode(), 30));
        HttpStatus status = "PENDING_PAYMENT".equals(result.status()) ? HttpStatus.ACCEPTED : HttpStatus.OK;
        return ResponseEntity.status(status).body(result);
    }

    @GetMapping
    List<EnrollmentService.Enrollment> list(
            @RequestHeader(value = HttpHeaders.AUTHORIZATION, required = false) String auth,
            @RequestParam(required = false) String studentId) {
        Claims claims = claims(auth);
        String student = id(studentId == null ? claims.get("studentId", String.class) : studentId, 20);
        authorize(claims, student);
        return service.forStudent(student);
    }

    @GetMapping("/{id}")
    EnrollmentService.Enrollment get(
            @RequestHeader(value = HttpHeaders.AUTHORIZATION, required = false) String auth,
            @PathVariable UUID id) {
        Claims claims = claims(auth);
        var enrollment = service.require(id);
        authorize(claims, enrollment.studentId());
        return enrollment;
    }

    @PostMapping("/{id}/cancel")
    EnrollmentService.Enrollment cancel(@RequestHeader(value = HttpHeaders.AUTHORIZATION, required = false) String auth,
            @PathVariable UUID id) {
        get(auth, id);
        return service.cancel(id);
    }

    @PostMapping("/{id}/payment")
    ResponseEntity<EnrollmentService.Enrollment> retryPayment(
            @RequestHeader(value = HttpHeaders.AUTHORIZATION, required = false) String auth,
            @PathVariable UUID id) {
        var enrollment = get(auth, id);
        var result = service.pay(enrollment);
        HttpStatus status = "PENDING_PAYMENT".equals(result.status()) ? HttpStatus.ACCEPTED : HttpStatus.OK;
        return ResponseEntity.status(status).body(result);
    }

    private Claims claims(String authorization) {
        try {
            if (authorization != null && authorization.startsWith("Bearer ")) {
                var token = tokens.parseClaimsJws(authorization.substring(7));
                if ("HS256".equals(token.getHeader().getAlgorithm()) && token.getBody().getExpiration() != null) {
                    return token.getBody();
                }
            }
        } catch (JwtException | IllegalArgumentException ex) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "INVALID_TOKEN");
        }
        throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "TOKEN_REQUIRED");
    }

    private void authorize(Claims claims, String studentId) {
        String role = claims.get("role", String.class);
        if ("ADMIN".equals(role) || "STAFF".equals(role)
                || ("STUDENT".equals(role) && studentId.equals(claims.get("studentId", String.class)))) {
            return;
        }
        throw new ResponseStatusException(HttpStatus.FORBIDDEN, "ENROLLMENT_FORBIDDEN");
    }

    private String id(String value, int maxLength) {
        if (value == null || value.length() > maxLength || !value.matches("[A-Za-z0-9_-]+")) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "INVALID_IDENTIFIER");
        }
        return value;
    }

    record Request(String studentId, String courseCode, String classCode) {}
}
