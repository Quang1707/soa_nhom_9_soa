# Chính sách giao tiếp và quan sát

Enrollment tìm Provider qua Eureka và gọi bằng Service ID. Gateway gắn `X-Correlation-Id`, lọc định dạng, rồi chuyển tiếp qua HTTP. Enrollment ghi ID vào outbox trong giao dịch xác nhận học phí. Audit đọc cùng ID từ header sự kiện RabbitMQ để theo dõi phần bất đồng bộ.

```mermaid
sequenceDiagram
    participant G as Gateway
    participant E as Enrollment
    participant P as Profile/Course
    participant C as Class
    participant Pay as Payment
    participant A as RabbitMQ/Audit
    G->>E: JWT và correlation ID
    E->>P: GET xác minh, tối đa 2 lần khi lỗi tạm thời
    E->>C: PUT giữ chỗ với ID đăng ký cố định
    E->>E: Ghi PENDING_PAYMENT
    E->>Pay: PUT học phí nếu breaker cho phép
    alt Có biên nhận hợp lệ
        E->>E: Ghi ENROLLED và outbox
        E-->>G: HTTP 200 ENROLLED
        E-->>A: Sự kiện bền vững và correlation ID
    else Payment từ chối giao dịch
        E-->>G: HTTP 200 PAYMENT_FAILED
    else Timeout, lỗi upstream hoặc breaker mở
        E-->>G: HTTP 202 PENDING_PAYMENT
    end
```

| Giao tiếp | Ngân sách mặc định | Hành vi khi lỗi |
|---|---|---|
| Gateway → API | Connect 2 giây, read 13 giây | Trả 503 nếu upstream chưa khả dụng hoặc 504 khi không đọc được phản hồi trong hạn. |
| Enrollment → Profile/Course | Connect 700 ms, read 1.500 ms mỗi lần, nghỉ 80 ms | Thử lại GET tối đa một lần nếu lỗi kết nối, timeout hoặc nhận 502/503/504. Từ chối nghiệp vụ 404/409 giữ nguyên mã trạng thái và kết thúc. |
| Enrollment → Class | Cùng timeout, một lần gọi trên mỗi yêu cầu | Giữ chỗ theo ID cố định. Gửi lại đăng ký dùng cùng ID nếu lần trước trả lỗi chưa xác định. |
| Enrollment → Payment | Cùng timeout, một lần gọi, một Circuit Breaker riêng | Sau 3 lần lỗi kỹ thuật gần nhất (100%), mở 10 giây. Cho một request kiểm tra khi HALF_OPEN. Giữ `PENDING_PAYMENT` cho đến khi kiểm tra được biên nhận đúng ID và số tiền. |
| Enrollment → RabbitMQ/Audit | Outbox thử lại theo nhịp 5 giây, chờ publisher confirm tối đa 2 giây | Chỉ xóa hàng outbox khi broker xác nhận và không trả lại bản tin. Audit bỏ qua sự kiện trùng theo ID. |

Class dùng khóa theo dòng và ràng buộc reservation ID để giữ đúng số chỗ. Payment có khóa chính theo enrollment ID và kiểm tra số tiền khi nhận lại yêu cầu. Nếu tiến trình dừng giữa lúc Class đã giữ chỗ và Enrollment chưa commit, gửi lại cùng học viên và lớp tiếp tục bằng ID đó. Hủy một đăng ký ENROLLED hoặc PAYMENT_FAILED sẽ trả chỗ và giữ nguyên biên nhận học phí đã thu. Đăng ký đang chờ kết quả thanh toán cần được đối soát trước khi hủy. Một chỗ giữ dở do tiến trình ngắt trước khi tạo bản ghi cần gửi lại cùng yêu cầu để hoàn tất.

Các timeout điều chỉnh qua biến môi trường trong `.env.example`. Nếu tăng timeout Provider, kiểm tra lại tổng thời gian gọi và ngân sách đọc ở Gateway.

## Chẩn đoán nhanh

- `/actuator/health/liveness` kiểm tra vòng đời ứng dụng. `/actuator/health/readiness` của các service có DB kiểm tra thêm kết nối datasource. Response chỉ hiện trạng thái.
- `/actuator/info` trả thông tin ứng dụng. `/actuator/metrics` của các dịch vụ đào tạo yêu cầu khóa vận hành riêng `X-Ops-Metrics-Key`. Gateway không có route Actuator giữa các service. Các endpoint `env` và `configprops` không được expose.
- Tìm cùng correlation ID bằng `docker compose -p th9-10-proof logs api-gateway enrollment-service class-service payment-service audit-notification-service`. Log gồm route pattern, mã HTTP, thời gian, Provider, số lần thử và nguyên nhân phân loại.
- Prometheus thu `training_provider_calls_total`, histogram `training_provider_duration_seconds_bucket` và `training_payment_circuit_state`. Giá trị breaker 0 là CLOSED, 1 là HALF_OPEN, 2 là OPEN. Dashboard Grafana có độ trễ p95, lỗi theo Provider, trạng thái breaker và số liệu hạ tầng.
- Prometheus có rule quan sát Provider không scrape được và Payment breaker đang OPEN. Xem tại <http://127.0.0.1:9090/alerts>. [Tài liệu Resilience4j CircuitBreaker](https://resilience4j.readme.io/docs/circuitbreaker).
