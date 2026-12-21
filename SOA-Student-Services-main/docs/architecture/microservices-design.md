# Thiết kế Microservices – Student Profile System (Nhóm 9)

[Trước Eureka](architecture-before.png) · [Sau Eureka](architecture-after.png)

## Từ địa chỉ cố định tới Eureka

Ban đầu Document cần biết URL và cổng Profile. Khi chạy nhiều bản sao, Consumer truy vấn tên logic profile-service và bộ cân bằng tải chọn một instance từ danh sách Eureka. Hai bản sao phục vụ chung dữ liệu hồ sơ. Client đi qua Gateway, các API nội bộ yêu cầu khóa dịch vụ.

## Ranh giới dịch vụ và quyền sở hữu dữ liệu

| Service ID | Trách nhiệm | API chính | Dữ liệu sở hữu | Consumer / Provider |
|---|---|---|---|---|
| `PROFILE-SERVICE` | Đăng nhập, JWT, quản lý hồ sơ sinh viên | `/api/v1/auth/**`, `/api/v1/profiles/**`, `/api/v1/instance-info` | `profile_db` | Consumer: API Gateway, Document Service. Provider: Profile API |
| `DOCUMENT-SERVICE` | Quản lý metadata và file tài liệu sinh viên; xác minh chủ hồ sơ trước khi lưu | `/api/v1/documents/**`, `/api/v1/documents/discovery/profile-instance-info` | `document_db`, thư mục `uploads/` | Consumer: API Gateway; Provider: Profile Service qua Eureka |
| `AUDIT-NOTIFICATION-SERVICE` | Nhận sự kiện RabbitMQ và cung cấp nhật ký kiểm toán | `/api/v1/audits/**`, `/health` | `audit_db` | Consumer: RabbitMQ; Provider: API Gateway qua Eureka |
| `API-GATEWAY` | Cổng truy cập HTTP, định tuyến theo Service ID | Cùng các route `/api/v1/**` được khai báo | Không có DB nghiệp vụ | Consumer: Frontend; Provider: Profile, Document, Audit |
| COURSE-SERVICE | Khóa học, học phí, môn tiên quyết | /api/v1/courses | course_db | Enrollment đọc khóa học |
| CLASS-SERVICE | Sĩ số, đặt và trả chỗ | /api/v1/classes | class_db | Enrollment yêu cầu giữ hoặc trả chỗ |
| ENROLLMENT-SERVICE | Đăng ký và đối soát | /api/v1/enrollments | enrollment_db | Gọi bốn Provider, phát sự kiện qua outbox |
| PAYMENT-SERVICE | Thanh toán mô phỏng | /internal/payments/{id} | payment_db | Enrollment kiểm tra biên nhận |
| `DISCOVERY-SERVER` | Đăng ký, lưu lease và cung cấp danh sách instance Eureka | Dashboard `:8761`, REST `/eureka/**` | Registry metadata, không phải DB nghiệp vụ | Được các service đăng ký và consumer truy vấn |

`PROFILE-SERVICE` và `DOCUMENT-SERVICE` là các tiến trình Spring Boot. `AUDIT-NOTIFICATION-SERVICE` là Node.js/Express, cũng đăng ký Eureka qua REST API. Mỗi service chỉ truy cập database do chính nó sở hữu; Document Service không truy vấn trực tiếp `profile_db`.

## Kiến trúc trước khi áp dụng Discovery

```mermaid
flowchart LR
    UI[Frontend] --> GW[API Gateway :8080]
    GW -->|URL/cổng cấu hình| P[Profile Service :8081]
    GW -->|URL/cổng cấu hình| D[Document Service :8082]
    GW -->|URL/cổng cấu hình| A[Audit Service :8083]
    D -->|URL cố định localhost:8081| P
    P --> PDB[(profile_db)]
    D --> DDB[(document_db)]
    A --> ADB[(audit_db)]
```

## Kiến trúc sau khi áp dụng TH7

```mermaid
flowchart TB
    UI[Frontend] --> GW[API Gateway :8080]
    E[Eureka Discovery Server :8761]
    P1[Profile instance :8081]
    P2[Profile instance :8084]
    D[Document Service :8082]
    A[Audit Notification Service :8083]
    GW -->|lb://profile-service| P1
    GW -->|lb://profile-service| P2
    GW -->|lb://document-service| D
    GW -->|lb://audit-notification-service| A
    D -->|Service ID profile-service + LoadBalancer| P1
    D -->|Service ID profile-service + LoadBalancer| P2
    P1 --> PDB[(profile_db - dùng chung)]
    P2 --> PDB
    D --> DDB[(document_db)]
    A --> ADB[(audit_db)]
    P1 -. đăng ký/heartbeat .-> E
    P2 -. đăng ký/heartbeat .-> E
    D -. đăng ký/heartbeat .-> E
    A -. đăng ký/heartbeat .-> E
    GW -. đăng ký/khám phá .-> E
    GW --> EN[Enrollment]
    EN --> P1
    EN --> P2
    EN --> CO[Course]
    EN --> CL[Class]
    EN --> PA[Payment]
    EN --> ED[(enrollment_db)]
    CO --> CD[(course_db)]
    CL --> LD[(class_db)]
    PA --> PD[(payment_db)]
    EN --> MQ[RabbitMQ]
    MQ --> A
```

Hai Profile instance cùng Service ID, cùng API contract và cùng PostgreSQL database. Instance thứ hai không tạo database độc lập, tránh hai bộ hồ sơ lệch dữ liệu.
