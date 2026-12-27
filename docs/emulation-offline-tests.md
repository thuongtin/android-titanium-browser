# Kiểm thử ngoại tuyến chế độ mô phỏng thiết bị

Từ thư mục gốc, chạy riêng bằng Node.js 20 trở lên có ICU và Git.

```sh
node --test tests/run-emulation-tests.cjs
```

Mã thoát khác 0 báo lỗi kiểm thử hoặc lỗi dựng mã từ patch. Lệnh chỉ dùng
dữ liệu giả trong bộ nhớ và thư mục tạm. Không cần mạng, Android SDK hay
cây nguồn Chromium. Chạy lại sau khi ghép các patch mới vào nhánh tích hợp.

| Phạm vi | Kỳ vọng và đối chứng |
| --- | --- |
| Mô hình biểu mẫu | Từ 390 × 844 sang 844 × 390 khi bàn phím mở, phóng 2 lần, đóng bàn phím rồi xoay lại. Ô cao 44 px phải nằm trọn trong vùng nhìn thấy, giữ văn bản, tiêu điểm và vùng chọn. Đối chứng cố tình bỏ cuộn, mất vùng chọn hoặc dùng sai chiều cao. |
| Lịch hẹn cố định theo UTC | Cùng một thời điểm hiện 09:30 ngày 1/7/2025 tại Việt Nam và 22:30 ngày 30/6 tại New York. Khi tắt, mô hình dùng lại múi giờ gốc giả định của thiết bị là Việt Nam, kể cả khi lựa chọn đã lưu không hợp lệ. |
| DST qua Intl của Node | Ngày 9/3/2025 tại New York, 01:59 chuyển sang 03:00. Ngày 2/11, hai lần 01:30 cách nhau một giờ có độ lệch UTC khác nhau. Cùng các mốc UTC đó tại Việt Nam giữ độ lệch +07:00. |
| Mã UI từ patch | Git áp dụng theo thứ tự các patch liên quan đến BrowserProfileUi, BrowserProfileManagerSheet và BrowserProfileFingerprintDialog. Kiểm tra nhánh tắt trả về nhãn trước khi đọc mẫu, nơi gọi hàm tóm tắt và tài nguyên xác nhận tạo lại seed. |
| Quyền riêng tư | Quét một số lời gọi hiển thị, mô tả trợ năng và ghi log có tham chiếu trực tiếp tới biến nhạy cảm. Chuỗi trợ giúp tĩnh được phép. Các lời gọi giả có seed hoặc mật khẩu phải bị phát hiện, kể cả khi xuống dòng. |

## Giới hạn bằng chứng

Mô hình giả định trang cuộn được và IME thu hẹp vùng nhìn trước khi tính zoom.
Không có DOM, sự kiện Android hay thao tác nhập thật. Lịch dùng thời điểm UTC
đã biết và dữ liệu múi giờ của máy chạy Node. Ca này không quyết định cách
xử lý giờ địa phương mơ hồ do người dùng nhập hoặc lịch lặp.

Kiểm tra mã nguồn dựa trên tên và cấu trúc Java, có thể cần cập nhật khi đổi
tên. Nó không theo dõi bí danh, không thực thi hộp thoại và không kiểm tra
log thực tế. Khi rà soát lỗi, xem thay đổi trong patch trước khi sửa kỳ vọng.

**Chưa kiểm chứng APK.** Cần bằng chứng riêng trên bản dựng để kết luận về
cuộn và tiêu điểm thật, chuyển múi giờ trong trang đang mở, khôi phục mặc
định khi tắt, và nội dung UI, trợ năng hoặc log khi chạy.
