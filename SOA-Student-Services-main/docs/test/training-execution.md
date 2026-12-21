# Báo cáo thực hành TH9–TH10 · Trung tâm đào tạo

## Kế hoạch và phạm vi

Luồng đánh giá bắt đầu ở API Gateway. Enrollment kiểm tra học viên tại Profile, lấy học phí và môn tiên quyết từ Course, giữ chỗ tại Class rồi gọi Payment. Sau khi xác nhận học phí, Enrollment ghi sự kiện vào outbox và Audit nhận qua RabbitMQ. Mỗi dịch vụ sở hữu dữ liệu nghiệp vụ riêng. Document quản lý tệp hồ sơ, Eureka đăng ký địa chỉ dịch vụ. [Sơ đồ tuần tự, danh mục giao tiếp và chính sách lỗi](../operation/th9-th10-communication.md).

Điều kiện chạy: stack Compose khỏe mạnh, tài khoản quản trị demo, học viên SV001/SV002, khóa JAVA-SOA. Trình chạy tạo lớp có tiền tố riêng, sức chứa một người. Dữ liệu học tập của SV001 chưa có môn tiên quyết cho SOA-ADV. Quyết định từ chối học phí trong TR18 chỉ áp dụng cho mã thanh toán thử nghiệm. [Script chuẩn bị dữ liệu và điều khiển sự cố](../../scripts/test-training-rubric.py).

Thứ tự: chạy nhóm normal trước, sau đó lần lượt dừng Course, dừng Class, tạm dừng Course, tạm dừng Payment, dừng Payment và chạy phục hồi. Mỗi nhóm chụp ba bảng dữ liệu trước/sau. Mỗi request kiểm tra mã HTTP, mã lỗi hoặc trạng thái và correlation ID. Với phản hồi thành công hoặc chờ xử lý, Newman đối chiếu thêm UUID đăng ký. [Collection](th9-th10.postman_collection.json).

## Kết quả theo mẫu test case

Bảng ghi đầu vào của lần chạy, thao tác, kết quả mong đợi và kết quả thực tế. Các tên lớp rút gọn dưới đây mang tiền tố tr-4e96b273- trừ NO-CLASS. API tạo đăng ký dùng POST /api/v1/enrollments. Hai thao tác hủy và thanh toán lại dùng POST /{id}/cancel và POST /{id}/payment trên cùng tài nguyên. [Response và mã HTTP của cả 22 ca](th9-th10-results/tr-4e96b273/execution.json).

| ID | Mục tiêu và loại test | Đầu vào / bước thực hiện | Mong đợi | Thực tế | SQL trước/sau |
|---|---|---|---|---|---|
| TR01 | Đăng ký hợp lệ (API, nghiệp vụ) | SV001 · JAVA-SOA · happy | 200 ENROLLED | 200 ENROLLED, 1193 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR02 | Học viên không tồn tại (API, âm) | ABSENT · JAVA-SOA · missingStudent | 404 PROFILE_REJECTED | 404 PROFILE_REJECTED, 115 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR03 | Khóa học không tồn tại (API, âm) | SV001 · NO-COURSE · missingCourse | 404 COURSE_REJECTED | 404 COURSE_REJECTED, 76 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR04 | Lớp không tồn tại (API, âm) | SV001 · JAVA-SOA · NO-CLASS | 404 CLASS_REJECTED | 404 CLASS_REJECTED, 71 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR05 | Thiếu môn tiên quyết (Nghiệp vụ, âm) | SV001 · SOA-ADV · advanced | 409 PREREQUISITE_REQUIRED | 409 PREREQUISITE_REQUIRED, 48 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR06 | Lớp hết chỗ (Nghiệp vụ, âm) | SV002 · JAVA-SOA · happy | 409 CLASS_REJECTED | 409 CLASS_REJECTED, 63 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR07 | Đăng ký lại cùng lớp (API, nghiệp vụ) | SV001 · JAVA-SOA · happy | 200 ENROLLED | 200 ENROLLED, 14 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR08 | Hủy đăng ký đã xác nhận (API, nghiệp vụ) | happy/cancel | 200 CANCELLED | 200 CANCELLED, 45 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR09 | Xác minh học viên và đăng ký (Tích hợp) | SV001 · JAVA-SOA · profile | 200 ENROLLED | 200 ENROLLED, 62 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR10 | Student Provider trả 404 (Tích hợp, âm) | ABSENT · JAVA-SOA · missingStudent | 404 PROFILE_REJECTED | 404 PROFILE_REJECTED, 24 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR11 | Course Provider trả học phí (Tích hợp) | SV001 · JAVA-SOA · course | 200 ENROLLED | 200 ENROLLED, 52 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR12 | Dừng Course Provider (Tích hợp, sự cố) | SV001 · JAVA-SOA · offCourse | 503 COURSE_UNAVAILABLE | 503 COURSE_UNAVAILABLE, 1548 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/course-down-database.json) |
| TR13 | Class Provider giữ chỗ (Tích hợp) | SV001 · JAVA-SOA · classOk | 200 ENROLLED | 200 ENROLLED, 70 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR14 | Class Provider từ chối khi hết chỗ (Tích hợp, âm) | SV002 · JAVA-SOA · classOk | 409 CLASS_REJECTED | 409 CLASS_REJECTED, 42 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR15 | Dừng Class Provider (Tích hợp, sự cố) | SV001 · JAVA-SOA · offClass | 503 CLASS_UNAVAILABLE | 503 CLASS_UNAVAILABLE, 832 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/class-down-database.json) |
| TR16 | Course Provider chậm (Tích hợp, sự cố) | SV001 · JAVA-SOA · slow | 503 COURSE_UNAVAILABLE | 503 COURSE_UNAVAILABLE, 3201 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/course-slow-database.json) |
| TR17 | Thanh toán học phí thành công (Tích hợp, nghiệp vụ) | SV001 · JAVA-SOA · paid | 200 ENROLLED | 200 ENROLLED, 62 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR18 | Payment từ chối giao dịch (Tích hợp, âm) | SV001 · JAVA-SOA · declined | 200 PAYMENT_FAILED | 200 PAYMENT_FAILED, 66 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR19 | Payment chậm (Tích hợp, sự cố) | SV001 · JAVA-SOA · delayedPay | 202 PENDING_PAYMENT | 202 PENDING_PAYMENT, 1687 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/payment-slow-database.json) |
| TR20 | Dừng Payment Provider (Tích hợp, sự cố) | SV001 · JAVA-SOA · offPay | 202 PENDING_PAYMENT | 202 PENDING_PAYMENT, 840 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/payment-down-database.json) |
| TR21 | Gửi lại yêu cầu thanh toán (Nghiệp vụ) | paid/payment | 200 ENROLLED | 200 ENROLLED, 11 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/normal-database.json) |
| TR22 | Thanh toán sau khi Payment phục hồi (Phục hồi, tích hợp) | offPay/payment | 200 ENROLLED | 200 ENROLLED, 220 ms · **PASS** | [SQL](th9-th10-results/tr-4e96b273/recovery-database.json) |

## Phân tích sự cố và cải tiến

- TR12/TR16: khi Course bị dừng hoặc phản hồi chậm, Enrollment kết thúc trước bước giữ chỗ. COM01 đo được hai lần GET hết hạn và HTTP 503 sau khoảng 3,11 giây. Hệ thống chỉ thử lại lệnh đọc một lần. [Log hai lần GET](th9-th10-results/20261220-012115/course-timeout-log.txt).
- TR18–TR22: Payment từ chối giao dịch dẫn đến PAYMENT_FAILED. Khi mất phản hồi, trạng thái là PENDING_PAYMENT vì giao dịch có thể đã được xử lý. TR22 dùng lại cùng khóa đăng ký để lấy biên nhận. COM02 xác nhận circuit mở sau ba lỗi và đóng lại sau khi đối soát. [Log Payment](th9-th10-results/20261220-012115/payment-breaker-log.txt).
- TR06/TR14 và DATA01: Class khóa dòng lớp khi đếm ghế và ghi reservation. Hai yêu cầu đồng thời tranh ghế cuối trả 200 và 409. TR08 trả ghế khi hủy, giữ lịch sử thu phí. Bài mô phỏng không xử lý hoàn tiền. [Kiểm tra đồng thời](th9-th10-results/20261220-012115/results.json).
- Profile chạy hai bản sao. Khi cả hai dừng, request nhận 503 và dữ liệu lớp thử chưa có enrollment. Sau khởi động lại, cùng yêu cầu trả 200 ENROLLED. [Bằng chứng phục hồi Student](th9-th10-results/tr-4e96b273/student-recovery.json).
- MON02 dừng cơ sở dữ liệu Enrollment. Liveness vẫn trả 200, readiness trả 503. Khi DB hoạt động lại, readiness trả 200 và bản ghi trước lỗi vẫn còn. [Kết quả probe](th9-th10-results/20261220-012115/results.json).
- Trước cải tiến, GET /actuator/metrics trả 200 dù thiếu khóa. MVC interceptor chỉ áp dụng cho handler ứng dụng. Đã chuyển kiểm tra khóa sang servlet filter theo đường dẫn metrics. MON01 chạy lại cho kết quả 401 khi thiếu khóa, 200 khi có khóa đúng và 404 khi truy cập env. Bộ thử cũng đã được sửa để đọc đúng nội dung JSON kiểu MIME Actuator. [Mã thay đổi](../../training/common/src/main/java/com/example/training/common/InternalApi.java) · [Kết quả sau sửa](th9-th10-results/20261220-012115/results.json).
- Theo dấu: tìm correlationId=tr-4e96b273-TR01 trong [log Provider](th9-th10-results/tr-4e96b273/provider-traces.txt). API01 ghi cùng ID qua Gateway, Enrollment, Profile, Course, Class, Payment và Audit. [Log xuyên dịch vụ](th9-th10-results/20261220-012115/happy-trace.txt).
- Hiệu năng: 30 lượt GET /api/v1/courses tuần tự qua Gateway trên máy cục bộ, p50 9 ms và p95 11,2 ms. Các số này mô tả lượt chạy có minh chứng. [Số đo](th9-th10-results/20261220-012115/performance.json).

## Tái hiện và kiểm tra bổ sung

Dùng hướng dẫn chạy trong [kế hoạch kiểm thử](th9-th10.md). Mỗi lần chạy sinh một thư mục bằng chứng mới. Nhật ký theo correlation ID và snapshot SQL dùng chung tiền tố lớp của lượt đó. Bộ kiểm thử Java kiểm tra riêng policy gọi Provider và hợp đồng Controller.

- Hồi quy TH8 trên bản TH9–TH10: 12/12 ca đạt, gồm mất kết nối, outbox khi Audit dừng, tạo lại toàn bộ container và phục hồi bản sao lưu sang DB riêng. [Kết quả hồi quy](test-results/20261220-012537/results.json).
- 10/10 bài JUnit/MockMvc đạt. [Controller](th9-th10-results/20261206-230008/com.example.training.enrollmentapp.EnrollmentControllerTest.txt) · [ProviderPolicy](th9-th10-results/20261206-230008/com.example.training.enrollmentapp.ProviderPolicyTest.txt).
- Bộ Smoke API bổ sung chạy 10 request và 17 assertion. [Kết quả Newman](th9-th10-results/20261206-230008/smoke-api.txt).
