# Giả lập thiết bị: trường nào áp dụng, thế nào là trùng, giới hạn

## Trước patch 0056

Cấu hình chỉ có ba giá trị: `enabled`, `presetId` (một trong sáu mẫu khóa
cứng trong `BrowserProfileFingerprintConfig`) và `seedHex` (256 bit từ
`SecureRandom`). Người dùng không sửa được gì ngoài chọn mẫu và đổi seed,
nên từ hồ sơ thứ bảy trở đi chắc chắn có hai hồ sơ cho web thấy cùng
thiết bị.

Seed chỉ tạo nhiễu cho canvas 2D, đọc điểm ảnh WebGL và âm thanh ngoại
tuyến, tính riêng theo hồ sơ và trang web. Seed không đổi User-Agent, màn
hình, GPU, ngôn ngữ hay múi giờ, nên hai seed khác nhau **không** làm hai
hồ sơ khác nhau ở các giá trị đó.

## Trường native áp dụng

| Trường | Web đọc qua | Sửa được |
| --- | --- | --- |
| Mã máy, phiên bản Android | User-Agent, `navigator.userAgentData`, `Sec-CH-UA-*` | có, UA và Client Hints tự sinh |
| Ngôn ngữ | `Accept-Language`, `navigator.languages`, `Intl` | có |
| Múi giờ | `Intl`, `Date` | có |
| Màn hình CSS | `screen.*`; media query `device-width`, `device-height` (mới) | có, theo máy |
| Tỷ lệ điểm ảnh (mới) | `devicePixelRatio`, media query `resolution`, `Sec-CH-DPR` | có, đi cùng màn hình |
| Số nhân | `navigator.hardwareConcurrency` | có |
| RAM | `navigator.deviceMemory`; `Sec-CH-Device-Memory` (mới) | có |
| GPU | `UNMASKED_VENDOR_WEBGL`, `UNMASKED_RENDERER_WEBGL` | có |
| Seed | nhiễu canvas 2D, WebGL, âm thanh ngoại tuyến | đổi ngẫu nhiên |

Các dòng ghi "mới" chỉ áp dụng cho cấu hình tạo từ patch 0056. Cấu hình
cũ giữ nguyên dữ liệu đã lưu và cho web đúng các giá trị như trước.

Màn hình và tỷ lệ điểm ảnh đi thành cặp vì Android tính cái này từ cái
kia. Mỗi máy chỉ có các cặp ứng với những mức "Kích thước hiển thị" của
nó. Giá trị không thuộc máy đã chọn bị báo ngay dưới trường và không lưu
được. Nguồn số liệu từng máy nằm ở `device-catalog-sources.md`.

## Khóa trùng

Hai hồ sơ **đang bật** giả lập bị coi là trùng khi giống nhau ở tất cả:
User-Agent, phiên bản nền tảng, mã máy, số nhân, RAM, chiều rộng và chiều
cao màn hình, nhà cung cấp và tên GPU WebGL, danh sách ngôn ngữ, múi giờ,
tỷ lệ điểm ảnh. Tên, màu và seed không nằm trong khóa. Seed được kiểm
riêng: hai hồ sơ đang bật cũng không được chung seed.

- Cấu hình cũ báo tỷ lệ điểm ảnh thật của máy, nên được coi là có thể
  trùng với mọi tỷ lệ khi các giá trị khác giống nhau.
- Phép kiểm chạy trong cùng khóa đồng bộ với lệnh ghi, cả khi tạo, sửa
  và bật lại. Trùng thì không ghi.
- Không đọc được cấu hình của một hồ sơ đang có thì không kết luận là
  không trùng, và không cho lưu cấu hình bật mới. Bản ghi hỏng còn sót
  của hồ sơ đã xoá được bỏ qua vì không còn hồ sơ nào dùng nó.
- Hồ sơ đã trùng từ trước chỉ được cảnh báo, không tự đổi.
- Với một ngôn ngữ và một múi giờ cố định có 4.312 cấu hình khác nhau.
  Dùng hết thì ứng dụng báo và dừng.

`tests/device/ProfileUniquenessTest.java` tạo 100 và 1.000 hồ sơ với nhiều
hạt giống ngẫu nhiên và đọc lại từ dữ liệu đã lưu. Bộ test cũng chạy bản
đã bỏ phép kiểm và yêu cầu bản đó phải trượt.

## Những gì 100 hồ sơ vẫn giống nhau

"Không trùng với hồ sơ khác trong Titanium" chỉ nói về khóa ở trên. Nó
không phải ẩn danh. Các tín hiệu sau đến từ máy thật hoặc từ bản dựng và
giống nhau ở mọi hồ sơ:

- địa chỉ IP, trừ khi mỗi hồ sơ dùng một proxy riêng;
- dấu vết TLS và HTTP/2;
- phông chữ đã cài và cách vẽ chữ;
- giới hạn, phần mở rộng và độ chính xác của WebGL; thông tin WebGPU;
- `maxTouchPoints`, cảm biến, danh sách codec, giọng đọc;
- kích thước cửa sổ thật (`innerWidth`, `innerHeight`). Trên máy tính bảng
  cửa sổ có thể lớn hơn màn hình điện thoại được giả lập, và trang web
  thấy được mâu thuẫn này;
- ảnh `srcset` vẫn được chọn theo tỷ lệ điểm ảnh thật;
- phiên bản Chromium; mọi hồ sơ là điện thoại Android chạy cùng bản;
- tốc độ thật của CPU và GPU.

Đăng nhập cùng tài khoản, số điện thoại hoặc cách thanh toán cũng liên
kết các hồ sơ, dù cấu hình khác nhau thế nào.

Danh sách này rút ra từ mã nguồn, chưa phải kết quả đo trên Pad.
