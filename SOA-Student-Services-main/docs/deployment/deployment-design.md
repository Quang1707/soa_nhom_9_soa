# Thiết kế triển khai TH8

![Sơ đồ triển khai trên Docker Compose](deployment-architecture.png)

## Dịch vụ và dữ liệu

| Thành phần | Cổng host | Trách nhiệm | Dữ liệu sở hữu |
|---|---:|---|---|
| Frontend Nginx | 3000 | Giao diện và reverse proxy cùng origin | Tệp giao diện trong image |
| Gateway | 8080 | Định tuyến API bằng `lb://<service-id>` | — |
| Eureka | 8761 | Đăng ký và khám phá instance | Registry trong bộ nhớ |
| Profile (Student), hai instance | 8081, 8084 | Hồ sơ, xác thực JWT và phân quyền | `profile_db`, volume `postgres_data` |
| Document | 8082 | Nghiệp vụ tài liệu hiện có | `document_db`, `postgres_data` và `document_uploads` |
| Audit & Notification | 8083 | Nhận sự kiện và lưu nhật ký thông báo mô phỏng | `audit_db`, `postgres_data` |
| Course | 8085 | Danh mục và học phí khóa học | `course_db`, volume `course_data` |
| Class | 8086 | Sĩ số và quyền giữ chỗ | `class_db`, volume `class_data` |
| Enrollment | 8087 | Điều phối, ghi danh và gửi sự kiện đã xác nhận | `enrollment_db`, volume `enrollment_data` |
| Payment | 8088 | Xác nhận học phí mô phỏng theo mã ghi danh | `payment_db`, volume `payment_data` |
| RabbitMQ | 5672, 15672 | Vận chuyển sự kiện bất đồng bộ | `rabbitmq_data` |

Profile, Document và Audit kế thừa ba database và ba role riêng trong cùng PostgreSQL. Bốn dịch vụ đào tạo mới chạy với bốn PostgreSQL độc lập, mỗi DB có tài khoản ứng dụng và volume riêng. Enrollment chỉ kết nối DB của mình. API liên dịch vụ dùng khóa nội bộ truyền qua header và gọi theo Service ID. Gateway chỉ định tuyến các tài nguyên công khai.

## Mạng, ảnh và khởi động

- Mạng bridge `student-network` cung cấp DNS Compose. Container lấy địa chỉ Eureka tại `discovery-server:8761`, JDBC qua tên DB của dịch vụ và RabbitMQ qua `rabbitmq:5672`. Các cổng xuất ra host được bind loopback cho demo.
- Maven tạo Spring Boot executable JAR. Docker multi-stage dùng JDK 17 để build, JRE 17 để chạy với tài khoản không đặc quyền. Các dịch vụ đào tạo dùng Maven reactor và thư viện chung cho HTTP nội bộ. Audit chạy Node.js với lockfile, frontend chạy Nginx.
- Compose chờ PostgreSQL và Eureka healthy trước khi khởi động ứng dụng tương ứng. Profile, Document và Audit cũng chờ RabbitMQ. Enrollment chỉ chờ hạ tầng để có thể đọc trạng thái cũ khi provider nghiệp vụ gián đoạn.
- Spring Actuator chỉ công bố health và info, ẩn chi tiết. Node cung cấp `/health`. Docker xoay vòng log, giới hạn bộ nhớ và áp dụng `restart: unless-stopped`. Trạng thái ứng dụng, danh sách instance Eureka và kết quả nghiệp vụ cần được đối chiếu độc lập.

## Phụ thuộc trong luồng ghi danh

| Bước | Đích | Điều kiện ghi dữ liệu hoặc xử lý sự cố |
|---|---|---|
| Xác minh học viên | `profile-service` | Lỗi xác minh trả 404 hoặc 503. Dừng luồng trước khi giữ chỗ. |
| Tra cứu khóa và học phí | `course-service` | Lỗi tra cứu trả 404 hoặc 503. Dừng luồng trước khi giữ chỗ. |
| Giữ chỗ | `class-service` | Kiểm tra lớp thuộc khóa, khóa dòng lớp khi đếm chỗ và ghi giữ chỗ. Lớp đầy trả 409. |
| Ghi nhận đăng ký | Enrollment DB | Một ID xác định theo học viên và lớp, có ràng buộc duy nhất. Ghi `PENDING_PAYMENT` sau khi Class xác nhận. |
| Ghi nhận học phí | `payment-service` | Kiểm tra biên nhận theo ID và số tiền. Nếu timeout hoặc mất kết nối, trả 202 và giữ `PENDING_PAYMENT`. |
| Xác nhận đăng ký | Enrollment DB | Cập nhật `ENROLLED` và thêm hàng vào outbox trong cùng câu lệnh SQL. |
| Phát thông báo | RabbitMQ → Audit | Outbox gửi sự kiện bền vững. Audit bỏ qua sự kiện trùng ID. Dừng Audit làm chậm thông báo và vẫn đọc được đăng ký đã ghi. |

Enrollment dùng timeout kết nối 700 ms và đọc 1.500 ms cho các HTTP Provider. Việc thử lại thanh toán do người dùng khởi tạo. Nếu Enrollment dừng giữa bước giữ chỗ và ghi đăng ký, gửi lại cùng mã học viên và lớp sẽ dùng lại ID và chỗ đã giữ. Hủy đăng ký đã ghi danh hoặc bị từ chối học phí sẽ trả chỗ. Khi giao dịch đang chờ, cần đối soát trước khi hủy. Thanh toán là mô phỏng, số tiền là số nguyên VND.
