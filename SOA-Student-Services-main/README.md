# Hệ thống quản lý học viên · TH1–TH10

## Bảo vệ bài tập lớn · Nhóm 09

Mở [bảng minh chứng ngoại tuyến](MINH_CHUNG.html) bằng Chrome hoặc Edge sau khi giải nén. Tìm TR20 và TR22 để theo dõi cùng giao dịch trong lúc lỗi và sau khi phục hồi.

Mở [kịch bản trình bày và minh chứng TH1–TH10](BAO_VE.md). Chạy trong PowerShell 7 tại thư mục chứa docker-compose.yml khi Docker Desktop ở chế độ Linux containers.

~~~powershell
pwsh -File scripts/start-defense.ps1 -Build
pwsh -File scripts/prepare-demo.ps1
~~~

Khi hiện READY, mở [ứng dụng](http://127.0.0.1:3000). Script đầu chạy cả Prometheus và Grafana, kiểm tra đăng nhập, danh mục, Eureka và cuộc gọi Document → Profile. Lần sau có thể bỏ -Build nếu dùng cùng bản mã nguồn. Script thứ hai tạo bốn lớp mới cùng tiền tố cho mỗi buổi diễn tập. Chạy bộ kiểm thử sự cố riêng sau khi kết thúc demo trực tiếp.

Project SOA triển khai hồ sơ học viên, khóa học, lớp, đăng ký, học phí mô phỏng, tài liệu và thông báo. API Gateway định tuyến qua Eureka. Docker Compose quản lý vòng đời dịch vụ và dữ liệu.

Kiểm tra riêng luồng tải tệp bằng `pwsh -File scripts/test-document-file.ps1` sau khi hệ thống báo READY. Xem [kết quả kiểm thử tích hợp](integration/test-results.md).

## Khởi động

Cần Docker Desktop ở chế độ Linux containers hoặc Docker Engine có Compose v2. Dành khoảng 6 GB RAM cho Docker khi build và chạy cả hệ thống.

```powershell
# Chạy ở thư mục chứa docker-compose.yml
$env:COMPOSE_PROJECT_NAME = "th9-10-proof"
./scripts/configure-local-secrets.ps1
docker compose config --quiet
docker compose up --build -d --wait --wait-timeout 240
docker compose ps
```

Trên Linux/macOS, có thể chạy script bằng `pwsh`. Với Bash và OpenSSL, dùng lệnh sau trên bản giải nén mới để tạo `.env`.

```bash
export COMPOSE_PROJECT_NAME=th9-10-proof
if [ ! -e .env ]; then
  while IFS= read -r line; do
    case "$line" in
      *=CHANGE_ME_*) printf '%s=%s\n' "${line%%=*}" "$(openssl rand -hex 32)" ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < .env.example > .env
fi
docker compose up --build -d --wait --wait-timeout 240
```

| Điểm truy cập | Địa chỉ |
|---|---|
| Giao diện | <http://127.0.0.1:3000> |
| API Gateway | <http://127.0.0.1:8080> |
| Eureka Dashboard | <http://127.0.0.1:8761> |
| RabbitMQ Management | <http://127.0.0.1:15672> |

Cấu hình `.env` được giữ trên máy. Nếu dùng volume từ lần chạy trước, giữ các mật khẩu đã dùng để khởi tạo volume. Sau khi thay đổi mã nguồn chạy lại `docker compose up --build -d --wait`.

## Demo đăng ký và phục hồi

1. Đăng nhập bằng tài khoản mẫu `student01` với mật khẩu mẫu `DemoPassword123!`, chọn **Đăng ký học**, chọn lớp SOA-01 rồi bấm **Đăng ký và thanh toán mô phỏng**. Giao diện hiển thị **Đã ghi danh**.
2. Chạy `docker compose stop payment-service`. Đăng ký lớp SOA-02. Giao diện hiển thị **Chờ thanh toán** và giữ chỗ.
3. Chạy `docker compose start payment-service`. Chờ Payment Service đăng ký UP trong Eureka. Bấm **Thanh toán lại** trên dòng SOA-02, rồi tra cứu trạng thái.
4. Chạy `docker compose restart enrollment-db payment-db`, đợi các DB healthy và tra cứu lại. Sau đó chạy `docker compose down` để dừng và giữ dữ liệu.

Đăng nhập `admin01` với cùng mật khẩu mẫu để xem sự kiện `ENROLLMENT_COMPLETED` trong Nhật ký Audit. Các tài khoản mẫu phục vụ môi trường thực hành trên máy cục bộ.

## Kiểm thử và hồ sơ chấm

[Báo cáo thực nghiệm TR01–TR22](docs/test/training-execution.md) tổng hợp kết quả HTTP, SQL trước/sau và phục hồi Provider. TH9–TH10 bổ sung kiểm thử JUnit, MockMvc, Postman và sự cố trên Compose. Sử dụng [ma trận kiểm thử TH9–TH10](docs/test/th9-th10.md), [chính sách giao tiếp và giám sát](docs/operation/th9-th10-communication.md) và [OpenAPI](frontend/openapi/training.json) để trình diễn các ca timeout, retry và phục hồi Payment.

Chạy tại thư mục gốc bằng PowerShell 7. Bộ TR dùng Python 3 và Node.js để điều khiển Newman. Các lệnh bên dưới chạy lần lượt trên cùng stack cục bộ; bộ hồi quy cuối cùng dựng lại container và giữ named volume.

```powershell
npx --yes newman@6.2.1 run integration/postman/defense.postman_collection.json
py -3 scripts/test-training-rubric.py --project th9-10-proof
./scripts/test-th9-th10.ps1 -Project th9-10-proof -SkipStartup
./scripts/test-th8.ps1 -Project th9-10-proof
```

- [Sơ đồ và thiết kế triển khai](docs/deployment/deployment-design.md).
- [Hướng dẫn vận hành và demo API](docs/operation/operation-guide.md).
- [Phân tích sự cố](docs/operation/failure-analysis.md).
- [Ma trận kiểm thử và minh chứng](docs/test/deployment-test-cases.md).
- [Tài liệu TH7 và kiểm thử Service Discovery kế thừa](TH7_UPDATE_NOTES.md).
