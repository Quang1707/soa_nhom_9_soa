ALTER TABLE courses ADD COLUMN prerequisite_code varchar(30) REFERENCES courses(code);
INSERT INTO courses(code,title,tuition,prerequisite_code) VALUES ('SOA-ADV','SOA nâng cao',1800000,'JAVA-SOA');
