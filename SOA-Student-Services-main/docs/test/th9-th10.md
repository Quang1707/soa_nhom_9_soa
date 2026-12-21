# TH9–TH10 · Kiểm thử, giám sát và giao tiếp dịch vụ

Đối chiếu mục 5.2–5.4 và 8.1–8.3 trong TH9-10.pdf. [Báo cáo TR01–TR22](training-execution.md) ghi dữ liệu, bước chạy, kết quả và bằng chứng. Mỗi lượt chạy có lớp riêng để có thể kiểm thử lại mà không xóa dữ liệu cũ.


## Phạm vi kiểm thử

| Mục tiêu | Kịch bản và dữ liệu xác minh |
|---|---|
| MT1 · Kiểm thử API, logic và tích hợp | JUnit/MockMvc kiểm tra mã HTTP, xác thực, retry và circuit breaker. Collection Postman kiểm tra API qua Gateway. PowerShell chạy trên Compose với DB và RabbitMQ thật. |
| MT2 · Giám sát | MON01 kiểm tra cả probe liveness, readiness, info và giới hạn truy cập metrics. MON02 dừng Enrollment DB để chứng minh liveness và readiness phản ánh hai trạng thái khác nhau. |
| MT3 · Giao tiếp Consumer–Provider | COM01 ép Course timeout và theo dõi số lần thử. COM02 ép Payment timeout, quan sát circuit OPEN, bỏ qua request trong thời gian mở và xác nhận CLOSED sau khi phục hồi. |
| MT4 · Toàn vẹn nghiệp vụ | API01 kiểm tra gửi lại không nhân bản giao dịch. API02 kiểm tra dữ liệu sai không tạo ghế hoặc đăng ký. DATA01 cho hai yêu cầu cạnh tranh một ghế, kiểm tra trực tiếp hàng dữ liệu ở Class DB và Enrollment DB. |
| MT5 · Phân tích và cải thiện vận hành | PERF01 lấy 30 mẫu độ trễ HTTP cục bộ và kiểm tra bộ đếm timeout. Log của API01 theo dấu một request qua Gateway, Provider, Enrollment và Audit sau RabbitMQ. |
| Hồi quy TH8 | Chạy lại kịch bản TH8 trên stack mới, gồm dữ liệu tồn tại sau khi recreate và backup/restore. |

## Chạy kiểm thử

### JUnit và MockMvc

Cần Java 17 và Maven. Chạy từ thư mục gốc.

```powershell
mvn -f training/pom.xml test
```

Hoặc dùng Docker để chạy Maven.

```powershell
$training = (Resolve-Path training).Path
docker run --rm --mount "type=bind,source=$training,target=/workspace" -w /workspace maven:3.9.9-eclipse-temurin-17-alpine mvn -B -ntp test
```

### API Postman

Dùng Python 3, Node.js và Docker để chạy [collection](th9-th10.postman_collection.json) qua Newman. Script chuẩn bị dữ liệu, lần lượt dừng hoặc tạm dừng Provider theo từng thư mục Postman, khởi động lại và lưu ảnh chụp dữ liệu SQL trước/sau. Chạy sau khi stack đã sẵn sàng.

```powershell
py -3 scripts/test-training-rubric.py --project th9-10-proof
```

Tệp [hợp đồng OpenAPI](../../frontend/openapi/training.json) cũng được phục vụ tại <http://127.0.0.1:3000/openapi/training.json>.

### Compose và sự cố chủ động

Chạy với PowerShell 7 và các cổng cục bộ chưa bị project khác chiếm. Script dùng tài khoản demo, tạo các lớp thử nghiệm có mã mới cho mỗi lượt và tạm dừng container trên project được chỉ định. Script tự khôi phục container trong các ca chủ động gây lỗi.

```powershell
./scripts/configure-local-secrets.ps1
./scripts/test-th9-th10.ps1 -Project th9-10-proof
```

Nếu stack đã chạy và đúng tên project, thêm `-SkipStartup`. Kết quả từng ca ghi trong `docs/test/th9-th10-results/<ngày-giờ>/results.json`, kèm log theo correlation ID và bản đo p50/p95. Độ trễ là mẫu smoke test tuần tự qua loopback trên máy kiểm thử.

Hồi quy trên cùng project. Script tạo lớp riêng cho mỗi lượt, khởi động lại Provider và kiểm tra bản ghi sau khi tạo lại container.

```powershell
./scripts/test-th8.ps1 -Project th9-10-proof
```
