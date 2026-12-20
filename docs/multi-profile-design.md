2026-12-20 – Thiết kế Multi-Profile nâng cao cho Titanium Browser (Chromium 159.0.8154.112)

## 1. Bối cảnh & Mục tiêu

Bản thiết kế này xây dựng lại hoàn toàn (clean-room) tính năng **multi-profile** cho Titanium Browser dựa trên nhánh `main` đã đồng bộ `upstream/main` (`ccf28ab`, Chromium `159.0.8154.112`, Vanadium `159.0.8154.112.0`).

Mục tiêu cốt lõi:
- **1 APK build ngoài GitHub Actions** (`build-local.sh` / `common.sh`), tự áp `patches/*.patch` ngay sau bộ patch Vanadium.
- **Cô lập hoàn toàn giữa các profile**: tab, cookie, lịch sử duyệt web, cache, thumbnail, extension storage, và trạng thái multi-instance; **không phá dữ liệu profile mặc định (`Default`)**.
- **Chuyển nhanh ở góc trái footer (thanh dưới)** với mũi tên trước/sau (`‹` / `›`), avatar chip màu và tên profile đang dùng; **trực quan và dễ thao tác hơn bản tham khảo**.
- **Quản lý profile dễ tìm, đẹp và an toàn** qua 3 lối vào (footer, menu `⋮`, Settings), có xem trước trực tiếp (live preview) và chọn màu nhận diện (color chip).
- **Direct download / Redirect downloads không bao giờ làm mất file** khi chưa cấu hình app nhận hoặc khi intent mở app tải thất bại.

---

## 2. Khác biệt & Cải tiến so với bản tham khảo

| Hạng mục | Bản tham khảo (Devin) | Thiết kế nâng cấp mới (Clean-room) |
|---|---|---|
| **Nhận diện màu sắc per-profile** | Chip màu chữ cái tự động cố định | **Bảng 8 màu Material 3 chọn được** khi tạo và khi sửa profile, lưu bền vững qua `ProfileAttributesEntry::SetAvatarIconIndex()` (hỗ trợ tốt cả Light/Dark mode) |
| **Thanh dưới (Footer) góc trái** | `‹ [chip] Tên ›`, nhấn giữ xem tên đầy đủ | `‹ [●A Tên] ›` dạng **pill surface** nổi bật, mũi tên vector `44dp` dễ bấm, **vòng lặp quay lại đầu** khi >=2 profile, **nhấn giữ pill mở menu chuyển nhanh (quick-switch popup)** ngay tại footer; nhấn giữ mũi tên xem tên đầy đủ + chỉ số vị trí (`Work (2/3)`) |
| **Tạo / Đổi tên profile** | Dialog Material cơ bản chỉ có ô nhập tên | **Editor dialog dùng chung** (Tạo & Sửa) có **live preview pill** cập nhật tức thời theo tên + màu, chọn 8 chấm màu (swatch), validate real-time (khoá nút khi trống / trùng tên không phân biệt hoa thường / giới hạn 40 ký tự), tuỳ chọn **"Switch to this profile now"** (mặc định bật khi tạo) |
| **Bottom sheet quản lý** | Danh sách + nút tạo/đổi tên/xoá | Bottom sheet chuẩn Chromium (`BottomSheetContent`) có **header đếm số profile + nút `+ New profile` nổi bật**, badge trạng thái `Active` / `Default`, **trạng thái rỗng trực quan** khi mới chỉ có 1 profile mặc định, nút sửa (tên + màu) & nút xoá an toàn (ẩn/khoá với profile đang dùng và `Default`, hộp thoại xác nhận nêu rõ tên profile và dữ liệu sẽ xoá) |
| **3 lối vào đồng nhất** | Footer + `⋮` → Profiles + Settings → Profiles | Giữ đủ 3 lối vào, bổ sung **tóm tắt tên profile đang dùng** ngay ở dòng `Settings → Profiles` và icon + tên rút gọn trong menu `⋮` |
| **First-launch visibility** | Phải sửa riêng Toolbar hỏi thẳng native vì CachedFlag bị cache `false` | Bật mặc định đồng bộ cả C++ (`kAndroidMultiprofile`, `kAndroidMultiprofileStartupData`, `kAndroidBottomBar`) lẫn Java `CachedFlag` + fallback kiểm tra native khi đã sẵn sàng → thanh dưới & switcher hiện ngay lần mở đầu tiên sau cài |
| **Download Redirect an toàn** | Patch 0004 + build lại `titanium.crx` ký bằng key mới (làm đổi Extension ID) | **Patch 0004** kiểm tra `PackageManager.resolveActivity` & kết quả `startActivity` an toàn (chỉ cho bundled `kExternalPref` extension + explicit package, không tự vòng về browser) + **Extension patch sạch** (`extensions/patches/0001-download-redirect-safe-fallback.patch`) giữ nguyên `.gclient` mặc định để **không làm gãy Extension ID upstream**, kèm script đóng gói lại khi có `CRX_TEST_PEM` |

---

## 3. Thiết kế UX chi tiết

### 3.1. Thanh dưới (Footer) – Góc trái
```text
+-------------------------------------------------------------------+
| [ ‹ ] [ ●W  Work ] [ › ]   |   [Home]   [+]   [Tabs]   [ ⋮ ]     |
+-------------------------------------------------------------------+
  ^         ^          ^
  |         |          +-- Chuyển profile kế tiếp (wrap-around)
  |         +------------- Nhấn: mở Profile Manager Bottom Sheet
  |                        Nhấn giữ: mở Quick-Switch Popup tại chỗ
  +----------------------- Chuyển profile trước đó (wrap-around)
```
- **Chống cắt chữ & độ rộng linh hoạt**: Tên profile trong pill dùng `maxLines="1"`, `ellipsize="end"`, ưu tiên hiển thị chip tròn chữ cái đầu + tối đa ~96dp nhãn, co giãn tốt trên màn hình hẹp lẫn xoay ngang.
- **Trạng thái 1 profile**: Hai nút `‹` / `›` giảm độ đậm (`alpha = 0.38`) và disable chuyển vòng, nhưng nhấn vào pill vẫn mở thẳng Profile Manager Sheet để tạo profile đầu tiên.
- **Nhấn giữ (Long-press)**:
  - Nhấn giữ pill: bật `PopupMenu` / quick-switch list liệt kê toàn bộ profile (kèm dấu `✓` ở profile đang dùng) + mục `"Manage profiles…"` ở cuối.
  - Nhấn giữ `‹` hoặc `›`: hiện Toast ngắn ghi đầy đủ tên profile hiện tại và vị trí (ví dụ `Work (2/3)`).

### 3.2. Profile Manager Bottom Sheet (`BrowserProfileManagerSheet`)
- **Header**: Tiêu đề `Profiles`, phụ đề đếm số lượng (`1 profile`, `3 profiles`), nút `+ New` ở góc phải.
- **Danh sách profile**:
  - Mỗi thẻ hiển thị: Avatar tròn `36dp` mang màu đã chọn + chữ cái đầu in hoa, tên profile, nhãn trạng thái (`Active`, `Default`, `Active · Default`), biểu tượng đánh dấu active nếu đang dùng.
  - Nút hành động gọn gàng trên từng dòng: **Edit** (đổi tên + đổi màu) và **Delete** (chỉ hiện với profile không phải `Default` và không phải profile đang active).
  - Nhấn vào một profile khác → lưu trạng thái tab hiện tại, flush dữ liệu profile, cập nhật profile active và mở lại cửa sổ trên profile mới.
- **Trạng thái rỗng (chỉ có 1 profile mặc định)**: Hiển thị thẻ hướng dẫn ngắn gọn giải thích mỗi profile tách biệt tab, cookie và lịch sử, cùng nút nổi bật `Create profile`.

### 3.3. Hộp thoại Tạo / Sửa Profile (`browser_profile_editor_dialog.xml`)
- **Live preview**: Hiển thị pill `[●A Tên profile]` ở trên cùng, cập nhật ngay khi gõ hoặc chọn màu.
- **Ô nhập tên**: `TextInputLayout` Material Outlined, hỗ trợ `errorEnabled`, chặn lưu khi:
  - Chuỗi trống / toàn khoảng trắng.
  - Trùng tên với profile khác (so sánh sau khi `trim()`, không phân biệt hoa/thường).
  - Vượt quá 40 ký tự.
- **Chọn màu (8 swatches)**: Cobalt, Teal, Coral, Amber, Plum, Sage, Rose, Indigo — chạm chọn có vòng viền nổi bật + `contentDescription` cho TalkBack.
- **Tuỳ chọn chuyển ngay** (khi tạo mới): Checkbox `Switch to this profile now` (mặc định bật).

---

## 4. Kiến trúc kỹ thuật

### 4.1. Lưu trữ & Nhớ profile khi khởi động lại
- Bật đồng bộ 3 cờ Chromium 159:
  - `features::kAndroidMultiprofileStartupData` (`chrome/common/chrome_features.cc`) → `StartupData::GetProfilePath()` tự đọc `profiles::GetLastUsedProfileBaseName(local_state)` ngay khi cold start.
  - `chrome::android::kAndroidMultiprofile` & `chrome::android::kAndroidBottomBar` (`chrome/browser/flags/android/chrome_feature_list.cc`, `ChromeFeatureList.java`).
- **Pre-native mirror (`BrowserProfilePrefs`)**: Lưu `active_profile_dir` (`""` / `"Default"` cho mặc định, `"Profile N"` cho profile phụ) vào `SharedPreferences` (đăng ký chuẩn qua `ChromePreferenceKeys` / `AllPreferenceKeyRegistries`) để mọi lớp khởi chạy trước native đều biết đúng namespace.
- **Ánh xạ dữ liệu per-profile (bảo toàn 100% profile `Default`)**:
  - `TabStateDirectory`: `tabs/0` (Default) vs `tabs/profiles/<dir>/0` (Profile phụ).
  - `ThumbnailCache` (`tab_content_manager.cc` + `thumbnail_cache.cc`): `<cache>/` (Default) vs `<cache>/profiles/<dir>/` (Profile phụ).
  - `ActiveTabCache` & `TabCountTracker`: giữ nguyên `windowTag` cho Default; prefix `<dir>__<windowTag>` cho profile phụ.
  - `MultiInstancePersistentStore`: `multi_instance_data.pb` (Default) vs `multi_instance_data_<dir>.pb` (Profile phụ).

### 4.2. Cầu nối Native ↔ Java (`ProfileManager` & `ProfileManagerAndroid`)
Bổ sung các JNI method an toàn vào `ProfileManager.java` / `profile_manager_android.cc/.h`:
- `getBrowserProfiles()` → trả danh sách `BrowserProfileInfo` (`dirName`, `displayName`, `colorIndex`, `isDefault`, `isActive`).
- `createBrowserProfile(displayName, colorIndex, switchImmediately, callback)` → gọi `ProfileManager::CreateMultiProfileAsync()`, lưu tên + `avatar_icon_index`, tùy chọn chuyển ngay.
- `switchToBrowserProfile(dirName, callback)` → nạp profile (nếu chưa load), gọi `SetProfileAsLastUsed()` + `local_state->CommitPendingWrite()`, cập nhật `BrowserProfilePrefs`, trả kết quả về Java để `ChromeTabbedActivity` lưu tab & recreate mượt.
- `updateBrowserProfile(dirName, newDisplayName, newColorIndex)` → kiểm tra trùng tên phía native, cập nhật `ProfileAttributesEntry`.
- `deleteBrowserProfile(dirName)` → từ chối nếu là `Default` hoặc đang active; đánh dấu xoá qua `MarkProfileDirectoryForDeletion()`, gỡ khỏi `ProfileAttributesStorage`, xoá thư mục disk bằng `NukeProfileFromDisk()`, đồng thời dọn `TabStateDirectory` + thumbnail/cache tương ứng phía Java.
- `chrome_browser_main.cc`: Bật dọn thư mục profile đã đánh dấu xoá (`kProfilesDeleted`) trên Android sau crash giống desktop.

### 4.3. Phòng tránh crash đã biết
1. **GCM / FCM / Push (`IllegalStateException: Already instantiated`)**:
   - `GCMDriver.java` và `FcmDriverAndroid` là singleton toàn process Android.
   - `GCMProfileServiceFactory` và `FcmServiceFactory` chỉ gắn platform driver cho **profile đầu tiên khởi tạo push trong phiên chạy** (`GCMDriverAndroid::HasActiveInstance()` / profile sở hữu).
   - `GCMProfileService` & `PushMessagingServiceImpl` kiểm tra null-safe cho `GetGCMDriver()` để profile thứ 2 trở đi hoạt động bình thường không crash (hạn chế nền tảng: push nền chỉ chạy cho profile mở lúc khởi động app).
2. **Safe Browsing Telemetry (`Check failed: !telemetry_service_`)** – Patch `0002`:
   - Thay `std::unique_ptr<AndroidTelemetryService> telemetry_service_` trong `ServicesDelegateAndroid` bằng `base::flat_map<raw_ptr<Profile>, std::unique_ptr<AndroidTelemetryService>> telemetry_services_`.
   - `RemoveTelemetryService(profile)`, `OnProfileWillBeDestroyed(profile)`, và `ShutdownServices()` giải phóng đúng từng profile.
3. **Preference key registry crash khi mở app**:
   - Đăng ký `SharedPrefsUtils.REGISTRY` chính thức trong `AllPreferenceKeyRegistries.java`, bỏ ngoại lệ vòng tắt trong `StrictPreferenceKeyChecker.java`.

### 4.4. Download Redirect / Direct Download không mất file – Patch `0004` + Extension Patch
- **Phía Chromium (`patches/0004-Report-external-download-manager-launch-result-on-An.patch`)**:
  - Trong `TabsUpdateFunction::UpdateURL` (`tabs_api.cc`), khi một **bundled extension** (`mojom::ManifestLocation::kExternalPref`) điều hướng tab tới `intent:` URI trên Android, gọi `TabAndroid::LaunchExternalIntent(url)` → `TabImpl.launchExternalIntent(String url)`.
  - `TabImpl.launchExternalIntent` parse `Intent.URI_INTENT_SCHEME`, xác thực có `package` tường minh khác package trình duyệt hiện tại, gán `CATEGORY_BROWSABLE` + xoá `selector`/`component` tránh intent redirection, kiểm tra `PackageManager.resolveActivity(intent, 0) != null`, gọi `startActivity` trong `try/catch`. Nếu thất bại trả `false` → `chrome.tabs.update` reject Promise với lỗi rõ ràng.
- **Phía Titanium Extension (`extensions/patches/0001-download-redirect-safe-fallback.patch`)**:
  - `shouldRedirect()` kiểm tra `settings.packageName.trim()` trước khi huỷ download → không bao giờ gọi `cancelAndErase()` khi chưa cấu hình app nhận.
  - Trong chế độ `auto` (Direct download): nếu `chrome.tabs.update` báo lỗi (app chưa cài hoặc intent không mở được), tự động gọi lại `chrome.downloads.download({ url, filename })` (có gắn tập `fallbackUrls` tránh lặp vô hạn) và ghi log rõ nguyên nhân.
  - Trong `options.js`: khoá/cảnh báo khi người dùng cố bật `Redirect downloads` lúc ô `Android package ID` còn trống.
  - Trong `send.html` / `send.js` (Confirm mode): thêm nút **"Download in browser instead"** để luôn cứu được file nếu app ngoài không mở.

---

## 5. Cấu trúc Patch & Quy trình Build cục bộ (ngoài GitHub Actions)

### Danh sách patch Chromium (áp sau Vanadium trong `common.sh`, mỗi file < 700 dòng)
1. `patches/0001-Enable-Android-multiprofile-and-bottom-bar-flags-by-.patch` — Bật mặc định đồng bộ `kAndroidMultiprofile`, `kAndroidMultiprofileStartupData`, `kAndroidBottomBar` cả C++ và Java `CachedFlag` + kiểm tra native trong `BottomBarConfigUtils`.
2. `patches/0002-Isolate-Android-tab-state-thumbnails-and-multi-insta.patch` — Cô lập `TabStateDirectory`, `ActiveTabCache`, `TabCountTracker`, `MultiInstancePersistentStore`, `TabContentManager`, `ThumbnailCache` theo profile (giữ nguyên đường dẫn legacy của `Default`).
3. `patches/0003-Guard-Android-GCM-FCM-singletons-and-register-Titani.patch` — Chống crash `IllegalStateException` trên `GCMDriverAndroid` / `FcmServiceFactory` cho profile phụ; đăng ký `SharedPrefsUtils.REGISTRY` vào `AllPreferenceKeyRegistries` và bỏ ngoại lệ tạm trong `StrictPreferenceKeyChecker`.
4. `patches/0004-Add-Android-browser-profile-list-create-switch-updat.patch` — `BrowserProfileInfo` (8 màu Material 3 + chữ cái đầu), JNI `ProfileManager` / `ProfileManagerAndroid` (list, create, switch, update, safe delete), bảo vệ `SetProfileAsLastUsed`, và dọn `kProfilesDeleted` sau crash trong `chrome_browser_main.cc`.
5. `patches/0005-Add-Android-bottom-bar-left-corner-profile-switcher-.patch` — Cụm góc trái thanh dưới `‹ [●A Tên] ›`, `BottomBarProfileController` (vòng lặp, nhấn mở sheet, nhấn giữ mở Quick-Switch Popup, nhấn giữ mũi tên xem tên đầy đủ + vị trí), vẽ tint đồng bộ theo theme trong `BottomBarView`/`BottomBarCoordinator`/`BottomBarContainerCoordinator`/`ToolbarManager`.
6. `patches/0006-Track-Android-Safe-Browsing-telemetry-per-profile.patch` — `ServicesDelegateAndroid` quản lý `AndroidTelemetryService` theo map từng `Profile*`.
7. `patches/0007-Add-Android-browser-profile-manager-XML-layouts-and-.patch` — Bộ layout Material 3 (`browser_profile_manager_sheet.xml`, `browser_profile_list_item.xml`, `browser_profile_editor_dialog.xml`) và icon vector.
8. `patches/0008-Add-Android-browser-profile-manager-sheet-and-editor.patch` — `BrowserProfileManagerSheet` (bottom sheet + empty state + xác nhận xoá an toàn) và `BrowserProfileEditorDialog` (live preview pill + chọn 8 màu + validate real-time).
9. `patches/0009-Wire-Android-browser-profile-manager-entry-points-an.patch` — Nối đủ 3 lối vào (footer, menu `⋮` → Profiles, Settings → Profiles có tóm tắt profile active), logic lưu tab + flush + recreate mượt trên `ChromeTabbedActivity`, và toàn bộ chuỗi UI trong `android_chrome_strings.grd`.
10. `patches/0010-Report-external-download-manager-launch-result-on-An.patch` — Báo kết quả mở app tải ngoài cho `chrome.tabs.update` của bundled extension (`TabImpl.java`, `tab_android.cc/.h`, `tabs_api.cc`).

### Patch Extension (giữ nguyên Extension ID upstream)
- `extensions/patches/0001-Prevent-download-loss-when-external-manager-is-uncon.patch` — Chặn huỷ download khi chưa cấu hình package, khoá toggle trên `options.js`, tự fallback về `chrome.downloads.download` khi Direct launch lỗi, và thêm nút **"Download in browser instead"** trên `send.html`.
- **Blocker đã ghi nhận**: Không có private signing key upstream (`CRX_TEST_PEM`) của `jqssun/android-titanium-extension`, nên repo **không** tự sinh key mới để ghi đè `extensions/dist/titanium.crx` (tránh làm đổi Extension ID và mất cài đặt người dùng). Khi build cục bộ có `CRX_TEST_PEM`, `build-local.sh` sẽ tự áp patch và đóng gói lại `titanium.crx`.

### Build cục bộ (Linux x86-64, >100 GB trống, không dùng GitHub Actions)
Repo cung cấp script `build-local.sh` hỗ trợ build trực tiếp `chrome_public_apk` cho `arm64` (mặc định) hoặc `x64` (emulator) trên máy Linux x86-64 bằng keystore cục bộ hoặc test keystore sinh tự động trong `keys/` (gitignored), không phụ thuộc GitHub Actions.
