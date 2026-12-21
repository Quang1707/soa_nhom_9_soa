CREATE TABLE enrollments (
    id uuid PRIMARY KEY,
    student_id varchar(20) NOT NULL,
    course_code varchar(30) NOT NULL,
    class_code varchar(30) NOT NULL,
    tuition bigint NOT NULL CHECK (tuition > 0),
    status varchar(20) NOT NULL DEFAULT 'PENDING_PAYMENT' CHECK (status IN ('PENDING_PAYMENT', 'ENROLLED')),
    UNIQUE (student_id, class_code)
);
CREATE TABLE enrollment_outbox (
    id uuid PRIMARY KEY REFERENCES enrollments(id),
    created_at timestamptz NOT NULL DEFAULT now()
);
