CREATE TABLE courses (
    code varchar(30) PRIMARY KEY,
    title text NOT NULL,
    tuition bigint NOT NULL CHECK (tuition > 0),
    active boolean NOT NULL DEFAULT true
);
INSERT INTO courses (code, title, tuition) VALUES ('JAVA-SOA', 'Phát triển ứng dụng hướng dịch vụ', 1500000);
