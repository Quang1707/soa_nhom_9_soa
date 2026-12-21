# Tích hợp Document → Profile và Enrollment → Provider

[Kết quả thử tải tệp, phân quyền, đối chiếu nội dung và xóa](file-results.json). Chạy lại bằng `pwsh -File scripts/test-document-file.ps1`.

[Collection TH1–TH6](postman/defense.postman_collection.json) dùng lớp dữ liệu thử riêng theo thời gian. Chạy từ thư mục dự án khi start-defense báo READY.

~~~powershell
npx --yes newman@6.2.1 run integration/postman/defense.postman_collection.json
~~~

| Ca | Người gọi và điều kiện | Kết quả quan sát |
|---|---|---|
| Tài liệu hợp lệ | student01 gửi URL HTTPS cho SV001 | 201, có họ tên do Profile cung cấp |
| Tài liệu sai chủ | student01 gửi cho SV002 | 403 |
| Thiếu hồ sơ | staff01 tra mã chưa tồn tại | 404 |
| URL sai | staff01 dùng HTTP | 400 |
| Rollback | staff01 đặt simulateRollback=true | 500, GET kế tiếp không có docType của lượt thử |
| Duyệt tài liệu | staff01 duyệt, student01 thử xóa tài liệu đã duyệt | 200 VERIFIED rồi 400 |
| Nhật ký | student01 và admin01 tra cứu | 403 rồi 200, tìm thấy PROFILE_CREATED |
| Mất Profile | JWT cấp trước khi dừng hai instance, Document tìm Provider | 503 cả ba lần |
| Khôi phục | Khởi động hai bản sao và lấy lại metadata | HTTP 200, quan sát cả hai instance |

[Log từng request và assertion](defense-results.txt) · [Kết quả dừng dịch vụ](../tests/service-discovery/results/recovery.json) · [Luồng đăng ký qua bốn Provider](../docs/test/training-execution.md).

Đối với tài liệu, script dùng mã tài liệu do API vừa cấp và xóa bản ghi thử sau khi kiểm tra. Trạng thái HTTP 500 trong bước rollback là lỗi có chủ đích. Phép kiểm tra kế tiếp chứng minh dữ liệu không bị ghi dở.

## Cải tiến thời gian chờ

Provider mô phỏng chậm 5 giây. [Lần chạy ban đầu](timeout-before.txt) ghi HTTP 503 sau khoảng 11 giây. Khi giảm hạn đọc của Document xuống 2 giây, một số POST đi qua Gateway vẫn mất khoảng 5 giây. Đo trực tiếp cùng thao tác ở Document cho kết quả gần 2 giây. Bản cuối dùng HTTP client JDK tại Gateway, tắt thử lại tự động ở Document và bỏ cache LoadBalancer trùng với cache của Eureka. [Lần chạy qua Gateway](defense-results.txt) trả 503 sau khoảng 2 giây. Collection kiểm tra cả thời gian phản hồi và truy vấn dữ liệu sau sự cố. 44 yêu cầu, 62 phép kiểm tra đạt.

## Kiểm tra tệp và giao diện

Trình duyệt Chrome trên máy demo đã nộp tệp PNG qua Nginx và Gateway, nhận HTTP 201, tải lại đúng từng byte rồi xóa tệp thử với HTTP 204. Thư mục volume cũ từng thuộc root khiến nộp tệp lỗi 503. Dockerfile chuẩn bị thư mục cho người dùng app và start-defense.ps1 kiểm tra khả năng ghi của volume hiện hữu.

[Ảnh cân bằng tải](../docs/test/defense-dashboard.png) · [Ảnh xác nhận đăng ký và mã truy vết](../docs/test/defense-enrollment.png)
