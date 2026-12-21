package com.example.training.paymentapp;

import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
class PaymentController {
    private final JdbcClient db;

    PaymentController(JdbcClient db) {
        this.db = db;
    }

    @PutMapping("/internal/payments/{id}")
    Receipt pay(@PathVariable UUID id, @RequestBody Charge charge) {
        if (charge.amount() <= 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "INVALID_AMOUNT");
        }
        if (db.sql("SELECT EXISTS(SELECT 1 FROM declined_charges WHERE enrollment_id = :id)")
                .param("id", id).query(Boolean.class).single()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "CHARGE_DECLINED");
        }
        db.sql("INSERT INTO payments VALUES (:id, :amount) ON CONFLICT (enrollment_id) DO NOTHING")
                .param("id", id).param("amount", charge.amount()).update();
        Receipt receipt = read(id);
        if (receipt.amount() != charge.amount()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "PAYMENT_AMOUNT_MISMATCH");
        }
        return receipt;
    }

    @GetMapping("/internal/payments/{id}")
    Receipt read(@PathVariable UUID id) {
        return db.sql("SELECT enrollment_id, amount, 'PAID' AS status FROM payments WHERE enrollment_id = :id")
                .param("id", id).query(Receipt.class).optional()
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "PAYMENT_NOT_FOUND"));
    }

    record Charge(long amount) {}
    record Receipt(UUID enrollmentId, long amount, String status) {}
}
