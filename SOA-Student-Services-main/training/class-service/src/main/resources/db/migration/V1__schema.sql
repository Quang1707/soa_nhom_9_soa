CREATE TABLE classes (
    code varchar(30) PRIMARY KEY,
    course_code varchar(30) NOT NULL,
    capacity int NOT NULL CHECK (capacity > 0)
);
CREATE TABLE reservations (
    id uuid PRIMARY KEY,
    class_code varchar(30) NOT NULL REFERENCES classes(code)
);
CREATE INDEX reservations_class_idx ON reservations (class_code);
INSERT INTO classes VALUES ('SOA-01', 'JAVA-SOA', 200), ('SOA-02', 'JAVA-SOA', 200),
    ('SOA-03', 'JAVA-SOA', 200), ('SOA-DEMO-1', 'JAVA-SOA', 1);
