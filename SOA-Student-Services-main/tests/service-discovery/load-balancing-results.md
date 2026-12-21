# Phân phối yêu cầu giữa hai bản sao Profile

Document gọi GET /api/v1/instance-info bằng tên profile-service qua Spring Cloud LoadBalancer. Hai container lắng nghe cổng 8081 nội bộ, ánh xạ ra máy chủ tại 8081 và 8084. Phân biệt bản sao bằng instanceId.

| Instance | Số phản hồi | Tỷ lệ |
|---|---:|---:|
| profile-service-1:8081 | 10 | 50% |
| profile-service-2:8081 | 10 | 50% |

[CSV 20 lượt liên tiếp](results/load-balancing-20261220-010331.csv) · [Sự cố và phục hồi](failure-tests.md)

Chọn admin01 → Tổng quan → Kiểm tra cân bằng tải hoặc chạy pwsh -File scripts/test-service-discovery.ps1 tại thư mục dự án. Tiêu chí đạt là cả hai instance trả lời. Tỷ lệ phụ thuộc thời điểm và lưu lượng đồng thời.
