# Kiểm thử triển khai và đối chiếu barem TH8

[Lượt kiểm thử trước khi bảo vệ, đạt 12/12](test-results/20261220-012537/results.json), bao gồm dựng lại cụm và phục hồi bản sao lưu sang cơ sở dữ liệu riêng.

Chạy trên Windows, Docker Desktop Linux containers và Docker Compose. Dữ liệu kiểm thử dùng tài khoản và lớp mẫu. Script cần PowerShell 7 và một project Compose dành cho kiểm thử. Mỗi lần chạy sinh mã lớp riêng.

```powershell
./scripts/configure-local-secrets.ps1
./scripts/test-th8.ps1 -Project th9-10-proof
```

## Tình huống 8.3

| Mã | Thao tác | Điều kiện đạt |
|---|---|---|
| TC01 / DEP01 | Build rồi khởi động stack mới | Thành phần hoạt động. Eureka thấy 8 Service ID và 9 instance, gồm hai Profile. |
| DEP02 | Gọi health của 10 service và frontend | Trả trạng thái UP, proxy frontend đọc được danh mục. Actuator ẩn chỉ số chi tiết của health. |
| TC02 | Ghi danh qua Gateway, gửi lại cùng yêu cầu | HTTP 200 `ENROLLED`. Cùng ID và đúng một ghế, một giao dịch, một sự kiện. Lịch sử hiển thị bản ghi. |
| AUTH01 | Gửi đăng ký thiếu JWT, sai chủ hồ sơ hoặc lớp đầy | HTTP 401, 403 hoặc 409 tương ứng. API nội bộ cũng yêu cầu khóa. |
| TC03 | Dừng cả hai Profile instance rồi khởi động lại | HTTP 503 `PROFILE_UNAVAILABLE`. Số ghế không đổi và không có đăng ký mới. |
| TC03b | Dừng Course rồi khởi động lại | HTTP 503 `COURSE_UNAVAILABLE`. Số ghế và dữ liệu giữ nguyên. |
| TC04 / DEP03 | Dừng Class rồi khởi động lại | HTTP 503 `CLASS_UNAVAILABLE`. Không có giữ chỗ hoặc đăng ký mới. |
| TC05 / TC07 / DEP04 | Dừng Payment, đăng ký, khởi động lại và thử thanh toán | HTTP 202 `PENDING_PAYMENT` trong lúc dừng, đúng một payment khi chuyển `ENROLLED`. |
| TC06 | Dừng Audit rồi đăng ký và khởi động lại Audit | Giữ trạng thái `ENROLLED`. Sự kiện chuyển đến Audit sau phục hồi. |
| TC08 / DEP05 | Restart Enrollment, Enrollment DB, Payment DB và PostgreSQL | Đọc lại đăng ký, học viên và giao dịch cũ. |
| DEP06 | `down` rồi `up` giữ volume | Eureka hoạt động trở lại, hồ sơ, học phí, ghi danh và giữ chỗ vẫn còn. |
| BONUS01 | Dump và phục hồi Enrollment DB vào một DB độc lập | Bản phục hồi chứa đúng bản ghi `ENROLLED` cần đối chiếu. |

## Minh chứng

Đợt nghiệm thu ngày 06/12/2026 sử dụng project Compose `th8-finale`.
Kết quả đạt 12/12 ca nghiệp vụ và vận hành. Prometheus và Grafana được kiểm tra riêng.

- [Kết quả thực tế từng ca](test-results/20261206-012218/results.json).
- [Danh sách container](test-results/20261206-012218/compose-ps.txt), [image](test-results/20261206-012218/images.txt) và [registry Eureka](test-results/20261206-012218/eureka.json).
- [Ảnh kết xuất từ kết quả Compose](test-results/20261206-012218/compose-ps.png) và [trang Eureka đã lưu](test-results/20261206-012218/eureka-dashboard.html).
- [Kết quả health](test-results/20261206-012218/health.txt), [log sự cố và phục hồi](test-results/20261206-012218/failure-and-recovery-log.txt) và [nhật ký tạo lại stack](test-results/20261206-012218/recreate.txt).
- [Kết quả Monitoring](test-results/20261206-012218/monitoring.json) xác nhận 4 target UP và dashboard Grafana có 3 biểu đồ.

## Đối chiếu §9 của TH8

| Tiêu chí | Điểm tối đa | Vị trí minh chứng |
|---|---:|---|
| Kiến trúc | 1,0 | [Sơ đồ và thiết kế](../deployment/deployment-design.md) |
| Dockerfile và đóng gói | 1,5 | Dockerfile theo dịch vụ, Maven JAR và `images.txt` |
| Compose, mạng và triển khai | 2,0 | `docker-compose.yml`, TC01, DEP06 |
| Môi trường, DB và volume | 1,0 | `.env.example`, các migration, TC08, DEP06 |
| Eureka và Service Discovery | 1,0 | `eureka.json`, TC02, TC03, TC04, TC05 |
| Health và log | 1,0 | DEP02, log sự cố và phục hồi |
| Sự cố, phục hồi, bảo toàn dữ liệu | 1,5 | TC03–TC08, DEP03–DEP06 |
| Tài liệu, báo cáo, demo | 1,0 | [README](../../README.md), [vận hành](../operation/operation-guide.md) và [phân tích lỗi](../operation/failure-analysis.md) |

Phần mở rộng gồm Docker multi-stage, healthcheck kèm restart policy, backup và restore, giới hạn timeout, cùng cấu hình Prometheus/Grafana.
