# TÀI LIỆU THIẾT KẾ DỮ LIỆU VÀ KẾT NỐI DỊCH VỤ
**Đề tài:** Hệ thống Quản lý Hồ sơ Sinh viên – Nhóm 9

## 1. Danh sách service

1. **Profile & Auth Service** (`profile-service`, cổng 8081): quản lý tài khoản, xác thực JWT/BCrypt và hồ sơ sinh viên.
2. **Document Service** (`document-service`, cổng 8082): quản lý tài liệu minh chứng, quyền sở hữu và trạng thái nghiệp vụ.
3. **Audit & Notification Service** (`audit-notification-service`, cổng 8083): nhận sự kiện từ RabbitMQ, ghi nhật ký kiểm toán bền vững vào PostgreSQL và cung cấp API tra cứu cho ADMIN.

4. Course, Class, Enrollment và Payment phụ trách đào tạo, trao đổi HTTP thông qua Service ID. Enrollment dùng cùng lúc Profile, Course và Class để xác minh đầu vào trước khi yêu cầu thanh toán.

## 2. Database-per-Service (tên database triển khai thực tế)

| Service sở hữu | Database | Role DB riêng | Bảng chính |
|---|---|---|---|
| Profile Service | `profile_db` | `profile_app` | `users`, `student_profiles` |
| Document Service | `document_db` | `document_app` | `student_documents` |
| Audit Service | `audit_db` | `audit_app` | `audit_logs` |
| Course | course_db | training_app | courses |
| Class | class_db | training_app | classes, reservations |
| Enrollment | enrollment_db | training_app | enrollments, course_completions, enrollment_outbox |
| Payment | payment_db | training_app | payments, declined_charges |

Mỗi dịch vụ đào tạo có một PostgreSQL riêng và mật khẩu riêng. Tên role giống nhau thuộc các máy chủ độc lập.

Mỗi service chỉ dùng tài khoản database tương ứng, không dùng tài khoản quản trị PostgreSQL. Ba database hồ sơ, tài liệu và nhật ký cùng nằm trên một PostgreSQL instance trong môi trường học tập, nhưng tách biệt về database và quyền sở hữu. Triển khai production có thể tách thành các PostgreSQL instance độc lập mà không thay đổi quyền sở hữu dữ liệu logic.

## 3. Entity / bảng

### 3.1. `users` – Profile Service

- `id` BIGINT, khóa chính tự tăng.
- `username` VARCHAR(50), duy nhất, bắt buộc.
- `password_hash` VARCHAR(255), BCrypt hash.
- `role` VARCHAR(20): `STUDENT`, `STAFF`, `ADMIN`.
- `student_id` VARCHAR(20), nullable, ánh xạ logic tới hồ sơ sinh viên.
- `active` BOOLEAN, trạng thái tài khoản.

### 3.2. `student_profiles` – Profile Service

- `student_id` VARCHAR(20), khóa chính.
- `full_name` VARCHAR(100), `date_of_birth` DATE.
- `gender` VARCHAR(10): `MALE`, `FEMALE`, `OTHER`.
- `email` VARCHAR(100), `phone` VARCHAR(15), `major` VARCHAR(100), `address` VARCHAR(255).
- `status` VARCHAR(20): `PENDING`, `ACTIVE`, `COMPLETED`.
- `created_at`, `updated_at` TIMESTAMP.

### 3.3. `student_documents` – Document Service

- `id` BIGINT, khóa chính tự tăng.
- `student_id` VARCHAR(20), mã sinh viên chủ sở hữu (tham chiếu logic).
- `student_name` VARCHAR(100), `doc_type` VARCHAR(100), `doc_url` VARCHAR(255).
- `doc_status` VARCHAR(20): `PENDING`, `VERIFIED`.
- `created_at` TIMESTAMP.

### 3.4. `audit_logs` – Audit Service

- `id` BIGINT, khóa chính tự tăng.
- `event_id` UUID, duy nhất để chống ghi trùng khi RabbitMQ phát lại message; payload cũ chưa có ID được tạo ID xác định từ nội dung sự kiện.
- `action` VARCHAR(100), `student_id` VARCHAR(20).
- `full_name` VARCHAR(100), `email` VARCHAR(255), `description` TEXT.
- `event_timestamp` TIMESTAMPTZ – thời điểm phát sinh sự kiện theo UTC.
- `received_at` TIMESTAMPTZ – thời điểm Audit Service nhận và lưu sự kiện.

Không ghi mật khẩu, JWT hoặc secret vào audit log. API xem log yêu cầu JWT hợp lệ và role ADMIN; kết quả có phân trang giới hạn.

## 4. Migration và tính toàn vẹn

- Profile và Document dùng Flyway (`V1__...sql`) để quản lý schema theo phiên bản. Hibernate đặt `ddl-auto=validate`, chỉ xác nhận entity khớp schema, không tự sửa bảng.
- Audit Service chạy migration SQL idempotent khi khởi động.
- PostgreSQL init script tạo database và role riêng cho từng service. Script này chỉ chạy tự động khi Docker volume PostgreSQL được tạo mới; volume đã tồn tại cần chạy script provision nâng cấp riêng.
- Chỉ tạo khóa ngoại bên trong database thuộc cùng service. Không tạo FK vật lý giữa `student_documents.student_id` và `student_profiles.student_id` vì hai bảng thuộc hai database/service khác nhau.

## 5. Quyền sở hữu và giao tiếp

| Dữ liệu | Service sở hữu | Cách truy cập |
|---|---|---|
| Tài khoản và hồ sơ | Profile | API Profile bảo vệ JWT/RBAC/ownership |
| Tài liệu | Document | API Document bảo vệ JWT, ownership và trạng thái |
| Nhật ký kiểm toán | Audit | Sự kiện RabbitMQ; API truy vấn chỉ ADMIN |

Document Service xác minh sinh viên bằng REST gọi Profile Service qua Eureka/LoadBalancer, gửi `X-Internal-Service-Key`. Không truy cập trực tiếp database của Profile Service.


## 6. Sơ đồ dữ liệu và khóa liên kết

Các đường chấm biểu thị tham chiếu logic qua API hoặc sự kiện. Khóa ngoại vật lý chỉ xuất hiện trong phạm vi cùng một database.

~~~mermaid
erDiagram
    STUDENT_PROFILES |o..o{ USERS : student_id
    STUDENT_PROFILES ||..o{ STUDENT_DOCUMENTS : student_id
    STUDENT_PROFILES ||..o{ ENROLLMENTS : student_id
    STUDENT_PROFILES ||..o{ COURSE_COMPLETIONS : student_id
    COURSES ||..o{ COURSE_COMPLETIONS : course_code
    COURSES ||..o{ CLASSES : course_code
    CLASSES ||--o{ RESERVATIONS : class_code
    ENROLLMENTS ||..o| RESERVATIONS : reservation_id
    ENROLLMENTS ||..o| PAYMENTS : enrollment_id
    ENROLLMENTS ||--o| ENROLLMENT_OUTBOX : id
    ENROLLMENTS ||..o| AUDIT_LOGS : event_id
    COURSES {
        varchar code PK
        bigint tuition
        varchar prerequisite_code FK
        boolean active
    }
    CLASSES {
        varchar code PK
        varchar course_code
        int capacity
    }
    RESERVATIONS {
        uuid id PK
        varchar class_code FK
    }
    ENROLLMENTS {
        uuid id PK
        varchar student_id
        varchar course_code
        varchar class_code
        bigint tuition
        varchar status
    }
    PAYMENTS {
        uuid enrollment_id PK
        bigint amount
    }
    ENROLLMENT_OUTBOX {
        uuid id PK,FK
        varchar correlation_id
        timestamp created_at
    }
~~~

Cặp student_id và class_code là duy nhất trong enrollments. Học phí được chụp lại lúc đăng ký để đối soát ngay cả khi biểu phí đổi. Course_completions ghi nhận các môn đã hoàn thành theo học viên. Declined_charges là dữ liệu mô phỏng từ chối cho một enrollment_id cụ thể.

## 7. Nghiệp vụ nộp tài liệu từ đầu đến cuối

~~~mermaid
sequenceDiagram
    actor SV as Sinh viên
    participant G as Gateway
    participant D as Document
    participant P as Profile
    participant DB as document_db
    participant Q as RabbitMQ
    participant A as Audit
    SV->>G: POST /api/v1/documents/{studentId}/upload + JWT
    G->>D: Chuyển tiếp multipart
    D->>D: Kiểm tra vai trò, chủ hồ sơ và định dạng
    D->>P: GET /api/v1/profiles/{id} + khóa dịch vụ
    alt Không tìm thấy hoặc quá hạn
        D-->>G: 404 hoặc 503
        G-->>SV: Từ chối, chưa ghi metadata
    else Hồ sơ hợp lệ
        P-->>D: studentId và fullName
        D->>DB: Lưu metadata trong transaction
        alt Cờ mô phỏng rollback của cán bộ
            D->>DB: Rollback và dọn tệp đã ghi
            D-->>G: 500
        else Thành công
            D->>Q: Gửi sự kiện tài liệu
            Q-->>A: Lưu nhật ký theo eventId
            D-->>G: 201 Created
        end
        G-->>SV: Kết quả xử lý
    end
~~~

[Các API và mã lỗi tích hợp](integration/api-contract.md) · [API đào tạo](frontend/openapi/training.json) · [Sơ đồ đăng ký và thanh toán](docs/operation/th9-th10-communication.md) · [Các dịch vụ và API công khai](docs/architecture/microservices-design.md).
