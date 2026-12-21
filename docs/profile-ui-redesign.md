# Thiết kế lại UI/UX hồ sơ, proxy, sing-box và fingerprint (patch 0025-0035)

## 1. Mục tiêu

Làm lại toàn bộ giao diện của các tính năng multi-profile, proxy riêng từng hồ sơ, sing-box libbox và
fingerprint theo Material 3, chỉ dùng Views/XML/AppCompat/Material sẵn có trong Chromium (không thêm
dependency, không Compose). Hành vi và bảo mật giữ nguyên 100%: isolation, leak guard, fail-closed,
ABI guard, noise tất định và toàn bộ finding Codex đã sửa ở 0001-0024.

## 2. Danh sách patch

| Patch | Nội dung |
| --- | --- |
| 0025 | Chuỗi EN (grd) cho manager, editor, proxy, sing-box, fingerprint, bottom bar, menu |
| 0026 | Bản dịch VI (xtb) tương ứng |
| 0027 | Drawable, style Material 3 dùng chung, layout `fingerprint_option` và `fingerprint_preview_row` |
| 0028 | `BrowserProfileUi` (trạng thái, chip, dialog width) và `BrowserProfileUiFormat` (pure Java) |
| 0029 | Layout manager sheet và dòng hồ sơ |
| 0030 | Logic manager sheet: chip proxy/fingerprint, menu overflow, empty state, xác nhận xoá |
| 0031 | Editor: avatar xem trước, bộ đếm 40 ký tự, 8 màu có tên cho a11y |
| 0032 | Layout proxy: thẻ chế độ, hiện/ẩn mật khẩu, tab Link/JSON cho sing-box, thẻ trạng thái core |
| 0033 | Logic proxy: validation inline, kết quả Test dễ đọc, Save chỉ bật khi data layer chấp nhận |
| 0034 | Fingerprint: thẻ preset có mô tả, seed rút gọn, tạo seed mới có xác nhận, xem trước |
| 0035 | Pill bottom bar (phone) và mục menu "Profiles · tên hồ sơ" khi có nhiều hồ sơ |

## 3. Nguyên tắc UX

- **Manager sheet**: rộng tối đa 640dp, mỗi hồ sơ là một thẻ có avatar, trạng thái
  "Đang dùng · Mặc định", hai chip (proxy, fingerprint) chạm để sửa, nút overflow 48dp. Hồ sơ đang
  dùng hoặc mặc định không có mục Xoá. Hai chip nằm trong `ChipGroup` tự xuống dòng, mỗi chip
  `ellipsize="end"`: endpoint proxy dài trên màn hẹp không đẩy chip fingerprint ra ngoài.
- **Proxy**: lỗi hiện ngay dưới ô nhập (host, port 1-65535, link/JSON), Save và Test bị tắt khi
  cấu hình chưa hợp lệ. Kết quả Test được phân loại (từ chối kết nối, hết thời gian, DNS, xác thực,
  không tới được, core không có trên ABI, cấu hình sai, giao thức) kèm một dòng chi tiết đã bỏ IP LAN
  của máy và stack trace.
- **sing-box**: tách Link và Outbound JSON, hiển thị giao thức và endpoint đã nhận diện (không lộ
  UUID/mật khẩu), thẻ trạng thái core và ghi chú kill switch. Trên ABI không có core, lựa chọn
  sing-box bị ẩn và vô hiệu hoá.
- **Fingerprint**: 6 thẻ preset (thiết bị · Android, ngôn ngữ · múi giờ · màn hình), seed rút gọn,
  "Seed mới" cần xác nhận, bảng "Trang web sẽ thấy".
- Dialog không đóng khi chạm ra ngoài (`setCanceledOnTouchOutside(false)`) để không mất dữ liệu nhập.

## 4. Kiểm chứng tự động

`tests/run-ui-redesign-tests.sh` (được `tests/run-proxy-tests.sh` gọi ở bước 4):

1. Dựng lại các file UI do series tạo ra từ chính các patch, rồi kiểm các guard còn nguyên:
   `isCoreAvailable`, ẩn/disable radio sing-box, `validateSingleConfig`, `candidate.isValid()`,
   `isValidHost`, `parsePort`, tag `"TitaniumProxyTest"`, chặn xoá hồ sơ active/default, xác nhận
   seed mới, `password_toggle` + `textPassword`, không log secret, ImageButton >= 48dp. Mọi view
   chứa từ hai `Chip` trở lên phải là `ChipGroup` không `singleLine`, chip `wrap_content`,
   `ellipsize="end"`, `singleLine`, `ensureMinTouchTargetSize` và style Material 3.
2. Kiểm patch 0025+: header chuẩn series, không có U+2014, message grd mới không chứa `{`/`}`.
3. Chạy `BrowserProfileUiFormatTest` (phân loại lỗi, `shortDetail`, endpoint IPv6, tên giao thức,
   mô tả preset) kèm phép thử ngẫu nhiên có seed cố định.

## 5. Bài học khi làm

- **GRIT và ID trùng**: message có cùng text sinh ra cùng ID, nên file xtb không được có hai
  translation trùng ID (lỗi `assert (language, gender) not in self.clique`). Khi sinh xtb phải khử
  trùng theo ID.
- **Ngoặc nhọn trong message**: pseudolocale (en-XA, ar-XB) parse `{...}` như placeholder ICU và
  build hỏng. Không đặt JSON mẫu trong chuỗi giao diện.
- **MaterialSwitch kèm text**: Chrome đặt `materialSwitchStyle` có `scaleX/scaleY` nhỏ hơn 1, làm
  switch có text bị thu nhỏ và lệch lề. Đặt `android:scaleX="1"` và `android:scaleY="1"` trên switch.
- **Hàng chip ngang tràn trên phone**: `LinearLayout` ngang với nhiều chip `wrap_content` để chip
  đầu (proxy `host:port`) chiếm hết chiều rộng, chip sau bị cắt. Dùng `ChipGroup` có wrap
  (Codex PR #2 P2); test layout chặn tái phát.
- **Đổi locale riêng của app** bằng `cmd locale set-app-locales` làm hệ thống dừng app; đó không
  phải crash, chỉ cần mở lại.
- Bottom bar chỉ có trên phone (`BottomBarConfigUtils.isBottomBarEligible`); trên tablet điểm vào
  là app menu, nên mục menu hiển thị tên hồ sơ đang dùng khi có nhiều hồ sơ.
