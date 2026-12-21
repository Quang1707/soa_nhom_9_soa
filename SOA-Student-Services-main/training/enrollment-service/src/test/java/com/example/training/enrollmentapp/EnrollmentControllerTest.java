package com.example.training.enrollmentapp;

import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.SignatureAlgorithm;
import io.jsonwebtoken.security.Keys;
import java.nio.charset.StandardCharsets;
import java.util.Date;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

class EnrollmentControllerTest {
    private static final String SECRET = "fixture-only-fixture-only-fixture-only";
    private static final UUID ID = UUID.fromString("aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa");
    private EnrollmentService service;
    private MockMvc mvc;

    @BeforeEach
    void setUp() {
        service = mock(EnrollmentService.class);
        mvc = MockMvcBuilders.standaloneSetup(new EnrollmentController(service, SECRET, "test")).build();
    }

    @Test
    void successfulEnrollmentReturnsOk() throws Exception {
        when(service.enroll("SV001", "JAVA-SOA", "SOA-01")).thenReturn(
                new EnrollmentService.Enrollment(ID, "SV001", "JAVA-SOA", "SOA-01", 1500000, "ENROLLED"));
        mvc.perform(post("/api/v1/enrollments").header("Authorization", jwt())
                        .contentType(MediaType.APPLICATION_JSON).content(body("SV001")))
                .andExpect(status().isOk()).andExpect(jsonPath("$.id").value(ID.toString()))
                .andExpect(jsonPath("$.status").value("ENROLLED"));
    }

    @Test
    void pendingEnrollmentReturnsAccepted() throws Exception {
        when(service.enroll("SV001", "JAVA-SOA", "SOA-01")).thenReturn(
                new EnrollmentService.Enrollment(ID, "SV001", "JAVA-SOA", "SOA-01", 1500000, "PENDING_PAYMENT"));
        mvc.perform(post("/api/v1/enrollments").header("Authorization", jwt())
                        .contentType(MediaType.APPLICATION_JSON).content(body("SV001")))
                .andExpect(status().isAccepted()).andExpect(jsonPath("$.status").value("PENDING_PAYMENT"));
    }

    @Test
    void anonymousRequestIsRejectedBeforeServiceAccess() throws Exception {
        mvc.perform(post("/api/v1/enrollments").contentType(MediaType.APPLICATION_JSON).content(body("SV001")))
                .andExpect(status().isUnauthorized());
        verifyNoInteractions(service);
    }

    @Test
    void studentCannotEnrollAnotherStudent() throws Exception {
        mvc.perform(post("/api/v1/enrollments").header("Authorization", jwt())
                        .contentType(MediaType.APPLICATION_JSON).content(body("SV002")))
                .andExpect(status().isForbidden());
        verifyNoInteractions(service);
    }

    @Test
    void invalidIdentifierDoesNotReachService() throws Exception {
        mvc.perform(post("/api/v1/enrollments").header("Authorization", jwt())
                        .contentType(MediaType.APPLICATION_JSON).content(body("SV 001")))
                .andExpect(status().isBadRequest());
        verifyNoInteractions(service);
    }

    private String jwt() {
        return "Bearer " + Jwts.builder().setIssuer("test").setSubject("student01")
                .setExpiration(new Date(System.currentTimeMillis() + 60000))
                .claim("role", "STUDENT").claim("studentId", "SV001")
                .signWith(Keys.hmacShaKeyFor(SECRET.getBytes(StandardCharsets.UTF_8)), SignatureAlgorithm.HS256)
                .compact();
    }

    private String body(String student) {
        return """
                {"studentId":"%s","courseCode":"JAVA-SOA","classCode":"SOA-01"}
                """.formatted(student);
    }
}
