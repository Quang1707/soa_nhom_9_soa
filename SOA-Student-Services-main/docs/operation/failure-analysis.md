# Phân tích sự cố TH8

| Dấu hiệu | Nguyên nhân và cách xác minh | Xử lý |
|---|---|---|
| Container Docker hoạt động nhưng dịch vụ đào tạo vắng khỏi Eureka | Log báo `No instances available for discovery-server`. Bean HTTP cân bằng tải đã được dùng cho chính yêu cầu bootstrap registry. | Dùng RestClient trực tiếp cho Eureka qua DNS Compose, và builder có `@LoadBalanced` riêng cho Provider. Đối chiếu dashboard sau build. |
| Audit hiển thị UP trên Eureka nhưng Gateway không định tuyến được | Payload đăng ký Node.js thiếu `vipAddress`. Gateway tìm instance theo Service ID và VIP, nên đăng ký UP vẫn chưa đủ. | Bổ sung VIP viết thường giống route Gateway. Kiểm tra đăng nhập ADMIN và `GET /api/v1/audits` qua Gateway. |
| Lần khởi động Audit có cảnh báo từ chối kết nối RabbitMQ | Healthcheck ping RabbitMQ có thể báo kết quả trước khi cổng AMQP sẵn sàng nhận kết nối. | Kiểm tra kết nối cổng trong healthcheck. Tiến trình Audit có cơ chế kết nối lại khi broker gián đoạn. |
| Dừng Profile, Course hoặc Class làm yêu cầu đăng ký mới trả 503 | Enrollment cần xác minh từng điều kiện trước khi ghi đăng ký. Khi dừng Profile cần dừng cả hai instance. | Xem mã `PROFILE_UNAVAILABLE`, `COURSE_UNAVAILABLE` hoặc `CLASS_UNAVAILABLE` và log `provider=...`. Khởi động lại Provider rồi đối chiếu số ghế và bản ghi trước khi gửi lại. |
| Payment ngừng nhưng người dùng thấy đã giữ chỗ | Enrollment đã lưu `PENDING_PAYMENT`. Bản ghi payment chỉ xuất hiện khi Payment xử lý được yêu cầu. | Khởi động Payment, chờ UP, gửi lại API thanh toán theo ID. Payment dùng khóa chính enrollment ID để tránh ghi thêm giao dịch. |
| Audit bị dừng trong khi đã ghi danh | RabbitMQ giữ sự kiện cho Audit. ID sự kiện bằng ID ghi danh nên Audit xử lý bản trùng an toàn. | Khởi động Audit và kiểm tra sự kiện cùng ID. Nếu broker gián đoạn, Enrollment giữ sự kiện trong outbox và phát lại khi broker phục hồi. |
| PostgreSQL không healthy sau thay đổi mật khẩu | Entrypoint chỉ chạy script khởi tạo khi volume trắng. Giá trị `.env` mới có thể khác mật khẩu đang lưu. | Kiểm tra log và đối chiếu cấu hình ban đầu. Dùng đúng mật khẩu cho volume cũ hoặc thực hiện thay mật khẩu bên trong DB trước khi cấu hình lại. |

Log mới ghi mã đăng ký, bước xử lý, Provider và loại lỗi. Khi gửi minh chứng, không đính kèm `.env`, JWT, nội dung hồ sơ hoặc file upload.


## Phục hồi từng Provider trước khi tạo sự cố tiếp theo

Trong lượt hồi quy 20261220-012156, ngay sau khi Profile báo UP, ca dừng Course lại nhận PROFILE_UNAVAILABLE. Registry và danh sách Provider trong Consumer cập nhật khác thời điểm. Đã tắt cache LoadBalancer bổ sung tại Enrollment và kiểm tra phục hồi qua chính Enrollment. Script dùng học viên hợp lệ, khóa hợp lệ và lớp chưa tạo. Phản hồi 404 CLASS_REJECTED xác nhận cả Profile, Course và Class đã được gọi tới, đồng thời chưa giữ chỗ. Chỉ sau đó mới bắt đầu tình huống tiếp theo.
