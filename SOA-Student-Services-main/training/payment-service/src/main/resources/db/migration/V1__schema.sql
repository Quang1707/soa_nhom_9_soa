CREATE TABLE payments (
    enrollment_id uuid PRIMARY KEY,
    amount bigint NOT NULL CHECK (amount > 0)
);
