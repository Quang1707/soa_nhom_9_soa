# Danh mục dịch vụ trên Eureka

| Service ID | Cổng trên máy | Trách nhiệm |
|---|---|---|
| API-GATEWAY | 8080 | Định tuyến, correlation ID |
| PROFILE-SERVICE | 8081, 8084 | Hồ sơ, tài khoản, JWT. Hai bản sao cùng nghe cổng 8081 trong mạng Docker |
| DOCUMENT-SERVICE | 8082 | Minh chứng, xác minh chủ hồ sơ qua Profile |
| AUDIT-NOTIFICATION-SERVICE | 8083 | Tiêu thụ sự kiện RabbitMQ, cung cấp nhật ký |
| COURSE-SERVICE | 8085 | Môn tiên quyết và học phí |
| CLASS-SERVICE | 8086 | Lớp, giới hạn sĩ số và giữ chỗ |
| ENROLLMENT-SERVICE | 8087 | Điều phối đăng ký, hủy và đối soát |
| PAYMENT-SERVICE | 8088 | Biên nhận học phí mô phỏng |

Eureka tại cổng 8761 quản lý 8 tên dịch vụ và 9 instance. Frontend Nginx, PostgreSQL, RabbitMQ, Prometheus và Grafana chạy trong Compose. [Instance và trạng thái thực tế](../test/test-results/20261220-012537/eureka.json).
