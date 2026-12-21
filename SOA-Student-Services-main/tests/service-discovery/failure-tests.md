# Kiểm thử Eureka và phục hồi Profile

| Ca | Điều kiện | Quan sát qua Gateway → Document → Profile | Minh chứng |
|---|---|---|---|
| TC01 | Các ứng dụng khởi động | 8 tên dịch vụ, 9 instance UP | [Eureka](../../docs/test/test-results/20261220-012537/eureka.json) |
| TC02–03 | Hai bản sao hoạt động | Mỗi bản sao nhận 10 trong 20 lượt | [CSV](results/load-balancing-20261220-010331.csv) |
| TC04 | Dừng profile-service-2, đợi registry cập nhật | 10/10 HTTP 200 từ profile-service-1 | [one-live](results/recovery.json) |
| TC05 | Dừng cả hai, dùng JWT đã cấp | 3/3 HTTP 503 | [all-down](results/recovery.json) |
| TC06 | Khởi động lại cả hai | 52 lần HTTP 200 trong khi chờ danh sách ổn định. Bốn phản hồi cuối phân đều 2–2 | [recovered](results/recovery.json) |

Các mẫu phục hồi gồm nhiều đợt 4 request. Bản sao thứ nhất nhận yêu cầu trước khi bản thứ hai xuất hiện lại trong danh sách của Consumer. Kết quả này được ghi trước khi bỏ lớp cache bổ sung của LoadBalancer tại Document. Eureka vẫn có chu kỳ cập nhật riêng.

Để diễn tập, đăng nhập admin01 trước khi dừng dịch vụ. Trên Tổng quan, chạy cân bằng tải, sau đó dừng lần lượt profile-service-2 và profile-service bằng docker compose -p th9-10-proof stop kèm tên dịch vụ. Giữ phiên hiện tại vì Profile cấp JWT. Khởi động lại bằng docker compose -p th9-10-proof start profile-service profile-service-2. Chờ cả hai UP và kiểm tra lại. [Phục hồi nghiệp vụ đăng ký](../../docs/test/th9-th10-results/tr-e3a0dd01/student-recovery.json).
