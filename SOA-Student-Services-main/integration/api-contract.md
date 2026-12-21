# HỢP ĐỒNG GIAO TIẾP API TÍCH HỢP (API CONTRACT – MỤC 2.2)

- **Gateway Base URL:** `http://localhost:8080`
- **Service-to-Service URL (Eureka):** `http://profile-service/api/v1/profiles`
- **Định dạng dữ liệu:** `application/json` (UTF-8)

## 1. API Đăng nhập cấp phát JWT (Auth Endpoint – Provider Service)
- **Endpoint:** `POST /api/v1/auth/login`
- **Xác thực:** Public (Không yêu cầu Token)
- **Request Body:**
  ```json
  { "username": "staff01", "password": "DemoPassword123!" }
  ```
- **Response `200 OK`:**
  ```json
  {
    "accessToken": "<JWT_HS256_TOKEN>",
    "tokenType": "Bearer",
    "expiresIn": 86400,
    "username": "staff01",
    "role": "STAFF",
    "studentId": null
  }
  ```

## 2. Provider API – Xác minh & Tra cứu Hồ sơ Sinh viên (`profile-service:8081`)
- **Endpoint:** `GET /api/v1/profiles/{id}?simulateDelay=false`
- **Xác thực:** `Authorization: Bearer <JWT>` (Client) HOẶC `X-Internal-Service-Key: <SECRET>` (Consumer `document-service`, được cấp quyền `ROLE_INTERNAL_SERVICE`)
- **Path / Query Params:**
  - `id` (String, bắt buộc): Mã sinh viên (VD: `SV001`)
  - `simulateDelay` (Boolean, mặc định `false`): Chỉ dành cho lời gọi nội bộ từ Document. Khi bật, Provider `Thread.sleep(5000)` để kiểm thử Timeout
- **Response `200 OK`:** Trả về JSON `StudentProfile` (`studentId`, `fullName`, `email`, `major`, `status`, ...)
- **Response `404 Not Found`:** Khi không tồn tại sinh viên trong `profile_db`

## 3. Consumer API – Thêm đường dẫn tài liệu tích hợp (`document-service:8082`)
- **Endpoint:** `POST /api/v1/documents/{studentId}`
- **Xác thực:** `Authorization: Bearer <JWT>` (`STAFF`/`ADMIN` thêm cho mọi SV; `STUDENT` chỉ thêm cho chính mình)
- **Path / Query Params:**
  - `studentId` (Path, bắt buộc): Mã sinh viên (`^[A-Za-z0-9_-]{1,20}$`)
  - `docType` (Query, bắt buộc): Loại tài liệu (2–100 ký tự, VD: `Bằng tốt nghiệp`)
  - `docUrl` (Query, bắt buộc): URL bắt buộc giao thức `https://` (tối đa 255 ký tự)
  - `simulateDelay` (Query, tùy chọn, chỉ STAFF/ADMIN): `true/false` (mô phỏng Timeout)
  - `simulateRollback` (Query, tùy chọn, chỉ STAFF/ADMIN): `true/false` (mô phỏng Rollback `@Transactional`)
- **Luồng tích hợp nội bộ:** Validate JWT/RBAC/HTTPS -> Gọi Provider `GET http://profile-service/api/v1/profiles/{studentId}` kèm `X-Internal-Service-Key` -> Lấy `fullName` -> Lưu `document_db` -> Bắn sự kiện `CREATE_DOCUMENT_URL` tới RabbitMQ (`audit_exchange`).
- **Response `201 Created`:**
  ```json
  {
    "id": 4,
    "studentId": "SV001",
    "studentName": "Nguyễn Văn A",
    "docType": "Bằng tốt nghiệp",
    "docUrl": "https://example.com/bang-tot-nghiep.pdf",
    "docStatus": "PENDING",
    "uploadedAt": "2026-11-28T15:30:00"
  }
  ```

## 4. Consumer API – Upload File tài liệu thật (`document-service:8082`)
- **Endpoint:** `POST /api/v1/documents/{studentId}/upload` (`multipart/form-data`, tối đa 10 MB)
- **Tham số:** `docType` (Query/Form), `file` (MultipartFile), `simulateDelay`, `simulateRollback`
- **Response `201 Created`:** Trả về metadata `StudentDocument` kèm `docUrl: "/api/v1/documents/{id}/file"`

## 5. Bảng chuẩn hóa mã lỗi HTTP (Error Contract)
| HTTP Status | Error | Nguyên nhân / Tình huống kích hoạt |
|---|---|---|
| `400 Bad Request` | Bad Request | `docUrl` dùng `http://`, thiếu tham số hoặc `docType`/`studentId` sai định dạng |
| `401 Unauthorized` | Unauthorized | Thiếu Bearer Token hoặc JWT hết hạn/không hợp lệ |
| `403 Forbidden` | Forbidden | `STUDENT` nộp tài liệu cho mã SV khác (vi phạm Ownership) hoặc dùng cờ `simulate*` |
| `404 Not Found` | Not Found | Provider không tìm thấy sinh viên (`STUDENT_NOT_FOUND`) |
| `500 Internal Server Error` | Internal Server Error | Lỗi hệ thống / `simulateRollback=true` (Transaction đã tự động rollback) |
| `503 Service Unavailable` | Service Unavailable | Provider ngừng hoạt động, mất kết nối Eureka hoặc quá hạn đọc 2 giây |
