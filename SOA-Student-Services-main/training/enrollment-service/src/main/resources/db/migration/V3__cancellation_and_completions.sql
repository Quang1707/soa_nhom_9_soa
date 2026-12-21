ALTER TABLE enrollments DROP CONSTRAINT enrollments_status_check;
ALTER TABLE enrollments ADD CHECK (status IN ('PENDING_PAYMENT','ENROLLED','CANCELLED','PAYMENT_FAILED'));
CREATE TABLE course_completions (
 student_id varchar(20) NOT NULL, course_code varchar(30) NOT NULL,
 PRIMARY KEY(student_id,course_code)
);
