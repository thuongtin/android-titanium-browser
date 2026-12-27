# Patch 0051 và quyền riêng tư

**Cần Ethan duyệt trước khi merge.** Khi bật mô phỏng, trang web có thể đọc
kết quả dựng hình và xử lý âm thanh gốc của Chromium. Khác biệt do GPU,
trình điều khiển, phông chữ và xử lý tín hiệu có thể giúp trang nhận diện
thiết bị hoặc liên kết hoạt động giữa các hồ sơ. Các đường đọc này mất lớp
biến đổi riêng theo hồ sơ và nguồn trang. Patch không thêm biện pháp thay thế.

0051 bỏ bước sửa pixel và mẫu âm thanh trong Blink, kể cả bản sao bitmap để
xuất ảnh và lượt đọc rồi ghi lại vùng đệm WebGL2. Chromium vẫn thực hiện
kiểm tra quyền đọc, chuyển đổi màu, làm tròn alpha và mã hóa theo định dạng.
So sánh PNG sau giải mã vì byte của tệp nén có thể khác nhau. Patch giữ nguyên
UI, tùy chọn, dữ liệu hồ sơ và thông tin nhà cung cấp WebGL. Tệp đã xuất
trước đây không được sửa lại.

## Tích hợp và kiểm tra

Áp dụng theo thứ tự số sau 0050. Nếu patch trước đó đã sửa cùng mã trong
0020 hoặc 0022, kiểm tra lại ngữ cảnh trước khi áp dụng. Mở
`tests/content-integrity.html` trong bản tích hợp với mô phỏng bật và tắt.
Mỗi lần cần đủ 5 dòng PASS. WebGL không khả dụng là thiếu điều kiện kiểm thử.
Trang chỉ dùng dữ liệu tổng hợp tại chỗ. Kiểm tra float16 chạy khi API hỗ trợ.

Trong `tests/run-proxy-tests.sh` tại e92531d, các dòng 131, 133–139, 154,
156–158 và 163–166 kiểm tra trực tiếp patch lịch sử. Chúng vẫn có thể đạt dù
mã sau tích hợp đã thay đổi. Thay các điều kiện đó bằng kiểm tra nguồn sau
khi áp dụng cả chuỗi và chạy trang trên. Thay phần mô phỏng biến đổi ở mục
2c (ca 1–7), giữ ca 8 về preloading và các kiểm tra ngoài phạm vi. Khi chuyển
gate, giữ độ phủ định dạng float, half-float, vùng con và tọa độ âm của WebGL
trên các bản hỗ trợ. Trang hiện kiểm tra WebGL RGBA8 trực tiếp và qua PBO.
