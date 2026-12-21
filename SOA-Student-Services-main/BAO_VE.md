# Nhóm 09 · Quản lý hồ sơ và đăng ký học

[Trước Eureka](docs/architecture/architecture-before.png) · [Sau Eureka](docs/architecture/architecture-after.png) · [Luồng khám phá dịch vụ](docs/service-registry/discovery-flow.png)

[Bảng minh chứng ngoại tuyến](MINH_CHUNG.html) có ô tìm kiếm theo mã ca, mã lỗi và API. Chọn một dòng để xem phản hồi thực tế. Dữ liệu trên trang này là kết quả đã lưu của các lượt thử.

Chạy hai lệnh đầu trong [README](README.md). Ghi lại tiền tố BD do prepare-demo.ps1 in ra. Mỗi lượt tạo bốn lớp mới để có thể diễn tập nhiều lần, kể cả khi đã hủy đăng ký trước đó. Mở [giao diện](http://127.0.0.1:3000) và dùng các nút đăng nhập nhanh.

## Kịch bản 8 phút

| Phút | Thao tác | Điều cần chứng minh |
|---|---|---|
| 0–1 | admin01 → Tổng quan → Kiểm tra cân bằng tải. Mở Eureka. | 8 tên dịch vụ, 9 instance. Document tìm Profile theo tên và đếm phản hồi từng bản sao. |
| 1–2 | Hồ sơ → chọn 2 dòng, sang trang sau, tìm SV001. Mở Swagger từ Tổng quan. | Phân trang, sắp xếp và lọc trên máy chủ. Profile quản lý dữ liệu gốc. |
| 2–3 | Xác thực & Bảo mật → xem chính mình, xem chéo, thiếu token, STAFF thử duyệt. | Mỗi nút chọn phiên thử. Giải thích 200, 403 và 401. |
| 3–4 | staff01 → Tài liệu minh chứng → SV001, loại giấy tờ và một PDF mẫu. Bật mô phỏng rollback rồi nộp, sau đó tắt cờ và nộp lại. | Lần đầu trả 500, danh sách không có bản ghi mới. Lần sau Document xác minh qua Profile rồi lưu. |
| 4–5 | student01 → Đăng ký học. Chọn các lớp cùng tiền tố BD có đuôi ADV, DECLINE rồi OK. | Thiếu môn tiên quyết bị từ chối. Payment từ chối dẫn đến PAYMENT_FAILED. Lớp OK có một chỗ. Khi thành công, đọc UUID và correlation ID. |
| 5–7 | Dừng Payment, đăng ký RECOVER, bật lại Payment và chờ UP. Nhấn Thanh toán lại. | HTTP 202 là chờ đối soát. Cùng UUID chuyển sang ENROLLED khi có biên nhận đúng mã và số tiền. |
| 7–8 | admin01 → Nhật ký Audit. Đối chiếu ENROLLMENT_COMPLETED với log rồi mở Grafana. | Outbox và RabbitMQ tách việc ghi danh khỏi thời điểm xử lý thông báo. |

Chỉ thực hiện bước dừng Payment trên cụm demo. Chạy từng dòng vào đúng thời điểm.

~~~powershell
docker compose -p th9-10-proof stop payment-service
# Đăng ký RECOVER trên trình duyệt trước khi thực hiện dòng tiếp theo
docker compose -p th9-10-proof start payment-service
docker compose -p th9-10-proof ps payment-service
~~~

Nếu còn trạng thái chờ, kiểm tra [Eureka](http://127.0.0.1:8761) và thử lại sau khi danh sách instance cập nhật. Sau ba lỗi kỹ thuật liên tiếp, circuit breaker mở 10 giây. Thay mã bên dưới bằng correlation ID trên giao diện.

~~~powershell
docker compose -p th9-10-proof logs --no-color api-gateway enrollment-service profile-service profile-service-2 class-service course-service payment-service audit-notification-service | Select-String -SimpleMatch "DAN_CORRELATION_ID_VAO_DAY"
~~~

[Prometheus](http://127.0.0.1:9090/targets) hiển thị bốn đích thu thập. [Grafana](http://127.0.0.1:3001) dùng tài khoản admin và GRAFANA_ADMIN_PASSWORD trong .env cục bộ. Đăng nhập trước khi chia sẻ màn hình.

## Đối chiếu đề thực hành

| Bài | Chức năng và minh chứng |
|---|---|
| TH1 | Hồ sơ có GET, POST, PUT, PATCH, DELETE, tìm kiếm và thống kê. [Kiểm thử](integration/defense-results.txt) |
| TH2 | Spring Boot quản lý giao dịch, kiểm tra đầu vào bằng Java và JPA. Node.js/Express tiêu thụ sự kiện RabbitMQ và cung cấp API Audit. Hai nền tảng trao đổi JSON và triển khai độc lập. [Kiến trúc](docs/architecture/microservices-design.md) |
| TH3 | [Swagger Profile](http://127.0.0.1:8081/swagger-ui/index.html), [Swagger Document](http://127.0.0.1:8082/swagger-ui/index.html), [OpenAPI đào tạo](frontend/openapi/training.json), [Postman](integration/postman/defense.postman_collection.json). |
| TH4 | [Sở hữu dữ liệu, JPA, transaction và sơ đồ](data-and-service-design.md). Truy vấn danh sách sau rollback để chứng minh dữ liệu. |
| TH5 | [Ma trận quyền](security-design/role-permission-matrix.md) và [kết quả](security-design/test-results.md). Kiểm tra cả vai trò và chủ tài nguyên. |
| TH6 | [Hợp đồng](integration/api-contract.md), [sơ đồ](integration/sequence-diagram/integration-flow.png), [kiểm thử tích hợp](integration/test-results.md). |
| TH7 | [Danh mục](docs/service-registry/service-list.md), [20 lượt cân bằng tải](tests/service-discovery/load-balancing-results.md), [mất một và cả hai instance](tests/service-discovery/failure-tests.md). |
| TH8 | [Triển khai](docs/deployment/deployment-design.md), [hồi quy và phục hồi dữ liệu](docs/test/test-results/20261220-012537/results.json). |
| TH9–TH10 | [22 ca đăng ký](docs/test/training-execution.md), [chính sách giao tiếp](docs/operation/th9-th10-communication.md), [kịch bản chạy](docs/test/th9-th10.md). |

## Câu hỏi phản biện

**Tại sao hai bản sao Profile cùng dùng một database?** Cả hai triển khai cùng một dịch vụ và chịu trách nhiệm về cùng tập hồ sơ. Document và Enrollment truy vấn qua API và giữ dữ liệu nghiệp vụ trong database riêng.

**Hai sinh viên tranh ghế cuối thì sao?** Class khóa dòng lớp trong giao dịch trước khi kiểm tra số chỗ. DATA01 cho một phản hồi 200 và một 409. UUID cố định theo sinh viên và lớp giúp nhận biết yêu cầu lặp.

**Vì sao timeout khác từ chối thanh toán?** Khi mất kết nối, Payment có thể đã thu tiền. Enrollment giữ PENDING_PAYMENT và dùng lại UUID để đối soát. Khi nhận từ chối, PAYMENT_FAILED cho phép hủy để trả ghế. Học phí được mô phỏng, hủy giữ biên nhận cũ và không tự hoàn tiền.

**Nếu dịch vụ ngắt giữa hai bước?** Transaction chỉ bao phủ từng database. Chỗ đã giữ trước khi Enrollment lưu được có thể cần gửi lại cùng yêu cầu. Outbox bảo vệ sự kiện hoàn thành đăng ký. Nhật ký Profile và Document phụ thuộc kết nối broker, chưa có outbox riêng.

**Vì sao liveness còn UP khi DB dừng?** Tiến trình vẫn hoạt động nhưng readiness trả 503. MON02 kiểm tra bản ghi sau khi DB phục hồi.
