# Hướng dẫn vận hành TH8

Khởi tạo `.env` và build theo [README](../../README.md). Các ví dụ dưới đây chạy tại thư mục gốc của project. Nếu stack dùng `-p <tên>`, thêm cùng tham số sau `docker compose` trong mọi lệnh.

## Theo dõi và phục hồi

```powershell
docker compose ps -a
docker compose images
curl.exe -fsS http://127.0.0.1:8087/actuator/health
curl.exe -H "Accept: application/json" http://127.0.0.1:8761/eureka/apps
docker compose logs --tail 80 enrollment-service payment-service
docker compose logs -f enrollment-service
docker compose stop payment-service
docker compose start payment-service
docker compose restart enrollment-db payment-db
docker compose down
docker compose up -d --wait
```

Đọc `docker compose ps` để kiểm tra container. Sau đó kiểm tra Actuator và Eureka. Gọi API qua Gateway để xác nhận luồng đăng ký thực sự hoạt động. `docker compose down` giữ volume, còn tuỳ chọn `-v` xóa volume cùng dữ liệu.

## API dùng khi demo

Dùng PowerShell 7. Tài khoản ví dụ chỉ dùng cho demo cục bộ.

```powershell
$base = 'http://127.0.0.1:8080/api/v1'
$login = Invoke-RestMethod "$base/auth/login" -Method Post -ContentType application/json -Body (
    @{username='student01'; password='DemoPassword123!'} | ConvertTo-Json
)
$headers = @{Authorization = "Bearer $($login.accessToken)"}
Invoke-RestMethod "$base/courses"
Invoke-RestMethod "$base/classes"
$request = @{studentId='SV001'; courseCode='JAVA-SOA'; classCode='SOA-01'} | ConvertTo-Json
$item = Invoke-RestMethod "$base/enrollments" -Method Post -Headers $headers -ContentType application/json -Body $request
Invoke-RestMethod "$base/enrollments" -Headers $headers
Invoke-RestMethod "$base/enrollments/$($item.id)" -Headers $headers
# Nếu trạng thái đang là PENDING_PAYMENT, thử lại sau khi Payment lên UP.
Invoke-RestMethod "$base/enrollments/$($item.id)/payment" -Method Post -Headers $headers
```

| Phản hồi | Diễn giải |
|---|---|
| 200 `ENROLLED` | Đã xác nhận học phí mô phỏng. Gửi lại cùng học viên và lớp trả cùng mã đăng ký. |
| 202 `PENDING_PAYMENT` | Đã giữ chỗ và lưu đăng ký. Có thể thử lại thanh toán trên đăng ký này. |
| 401 / 403 | Cần JWT còn hạn, đúng quyền. Sinh viên thao tác trên mã sinh viên của mình. |
| 404 | Không tìm thấy hồ sơ, khóa học, lớp hoặc đăng ký tương ứng. |
| 409 | Lớp hết chỗ hoặc khóa học và lớp không phù hợp. |
| 503 | Provider chưa sẵn sàng hoặc lỗi kết nối dữ liệu. Đọc mã lỗi và đối chiếu log. |

## Sao lưu và phục hồi thử nghiệm

`./scripts/test-th8.ps1` chạy `pg_dump -Fc`, phục hồi bằng `pg_restore` vào một DB tạm riêng, rồi đối chiếu trạng thái bản ghi. Để lưu bản sao dùng lâu hơn, chép tệp dump ra ngoài container bằng `docker compose cp enrollment-db:/tmp/enrollment.dump ./enrollment.dump` sau khi tạo. Lưu bản sao ở vị trí có quyền truy cập phù hợp.

## Giám sát với Prometheus và Grafana

```powershell
./scripts/configure-local-secrets.ps1
docker compose -f docker-compose.yml -f compose.monitoring.yml up --build -d --wait
```

Prometheus tại <http://127.0.0.1:9090/targets> scrape Actuator của Course, Class, Enrollment và Payment. Grafana tại <http://127.0.0.1:3001> dùng user `admin` và `GRAFANA_ADMIN_PASSWORD` trong `.env`. Dashboard **SOA · Giám sát và giao tiếp dịch vụ** hiển thị tình trạng scrape, lưu lượng HTTP, heap JVM, độ trễ, lỗi Provider và trạng thái circuit breaker. Dùng cả hai tệp Compose khi dừng stack có monitoring. [Prometheus releases](https://github.com/prometheus/prometheus/releases/tag/v3.5.5) · [Grafana Docker image](https://hub.docker.com/r/grafana/grafana/tags)
