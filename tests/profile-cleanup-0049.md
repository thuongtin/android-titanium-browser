# Giới hạn của thử nghiệm dọn hồ sơ 0049

0049 chỉ chứa test C++ không có đích GN. Mã chạy trên Android vẫn là bản cũ.
Không dùng kết quả của mô hình để duyệt phát hành.

## Kiểm tra

Dùng g++ C++20 và [mã Chromium 159.0.8154.112](https://raw.githubusercontent.com/chromium/chromium/159.0.8154.112/chrome/browser/profiles/nuke_profile_directory_utils.cc)
chưa sửa. Runner kiểm tra SHA-256, trích đoạn khởi động của 0004 và dùng hàng
đợi cùng hệ thống tệp giả. Chạy từ thư mục gốc.

    python tests/profile-cleanup-0049.py PATH_TO_nuke_profile_directory_utils.cc --strict

Chế độ strict phải báo lỗi khi còn bất kỳ vi phạm nào. Bỏ --strict để đối
chiếu với năm lỗi đã biết của 0004. Việc chạy lại sau thay đổi mã Android
cần trích mã sau khi áp dụng đầy đủ các patch bằng cách thêm
`--browser-main PATH_TO_REPLAY/chrome/browser/chrome_browser_main.cc`.

Xóa cài đặt mô phỏng trong editor chỉ tác động đến khóa của hồ sơ đang mở.
Xóa cả hồ sơ còn phụ thuộc vào kết quả JNI. Khi JNI chấp nhận yêu cầu, Java
dọn khóa cài đặt trước khi có bằng chứng hoàn tất dọn đĩa. Nếu dọn đĩa lỗi,
không thể bảo đảm khôi phục khóa cùng thư mục còn sót lại. Không tự động
khôi phục hoặc xóa lại thư mục dựa trên tên.

## Điều kiện để nối mô hình vào Android

- Khi tạo, cấp ID duy nhất cho từng lần tạo và lưu bền vững trước khi công bố
  hồ sơ. Mô hình giả định bộ đếm không thể bị rollback. Bộ đếm tên thư mục
  hiện có không bảo đảm điều đó. Không suy ra ID cho mục cũ chỉ có tên.
- Sau xác nhận xóa, lưu yêu cầu theo ID. Chặn chuyển thư mục nếu còn hồ sơ
  đăng ký, đang nạp, giữ handle hoặc có tác vụ ghi. Hủy trước xác nhận không
  tạo yêu cầu. Phải kiểm soát cả việc tái sử dụng khi tạo hồ sơ.
- Chuyển riêng từng thư mục thuộc đúng ID vào vùng cách ly độc quyền. Xác
  thực chủ sở hữu, chuyển và ghi trạng thái phải được điều phối với mọi bên
  tạo hoặc mở đường dẫn đó. Không dùng thao tác kiểm tra rồi xóa theo tên.
  Cache dùng chung, liên kết, thiếu bằng chứng hoặc trạng thái không rõ đều
  phải giữ lại. Mô hình chỉ mô phỏng bước chuyển nguyên tử, chưa giải quyết
  sự cố giữa đổi tên trên đĩa và ghi Local State.
- Chỉ thử lại trong vùng cách ly theo ID. Sau restart, tiếp tục từ trạng thái
  đã lưu và chỉ bỏ đúng yêu cầu khi cả hồ sơ, cache và ảnh thu nhỏ đều có
  xác nhận thành công. Mất callback hoặc thiếu tệp không tự chứng minh thành
  công. Cần cơ chế phục hồi khi xóa xong nhưng chưa ghi xác nhận.

## Vì sao chưa bật

Trong Chromium 159, NukeProfileFromDiskImpl thử tối đa ba lần theo đường dẫn
và báo hoàn tất cả khi thất bại. MarkProfileDirectoryForDeletion lưu basename
và thêm đường dẫn vào danh sách dọn lúc tắt. Patch 0004 cũng gọi xóa trực
tiếp qua JNI và xóa toàn bộ danh sách chờ khi khởi động.
[CreateMultiProfileAsync](https://github.com/chromium/chromium/blob/159.0.8154.112/chrome/browser/profiles/profile_manager.cc#L1055-L1104)
có luồng dọn trước khi tạo. [GetUserCacheDirectory](https://github.com/chromium/chromium/blob/159.0.8154.112/chrome/common/chrome_paths_android.cc#L76-L90)
có thể trả về cache chung. Patch 0003 còn lên lịch xóa ảnh thu nhỏ độc lập
theo tên đã chuẩn hóa. Chỉ thay callback hoặc vòng lặp khởi động không đủ
để bảo đảm các luồng này cùng tôn trọng ID và quyền sở hữu.
