2026-12-20 – Thiết kế Per-Profile Proxy (Pha 1) và Đề xuất Pha 2–3 cho Titanium Browser

## 1. Kết quả Spike mã nguồn Chromium 159.0.8154.112 (Android)

Kiểm chứng trực tiếp trên cây Chromium 159 tại WSL2 xác nhận **proxy trong Chromium Android đã được cô lập sẵn ở tầng từng `Profile`** (không bắt buộc per-process, không cần `VpnService`):

| Thành phần | File : dòng | Vai trò & kết luận |
|---|---|---|
| `ProfileNetworkContextService` | `chrome/browser/net/profile_network_context_service.cc:522, 1353, 1497` | Mỗi `Profile` sở hữu 1 `std::unique_ptr<ProxyConfigMonitor>(profile)` riêng và gắn vào `NetworkContextParams` của chính profile đó (`proxy_config_monitor_->AddToNetworkContextParams(...)`). |
| `ProxyConfigMonitor` | `chrome/browser/net/proxy_config_monitor.cc:38, 63-74, 98-120` | Khởi tạo `PrefProxyConfigTrackerOfProfile(profile->GetPrefs(), ...)` và đẩy `initial_proxy_config` + kênh Mojo `ProxyConfigClient` cho riêng `NetworkContext` của profile đó; mọi thay đổi pref đẩy live không cần restart app. |
| `ProxyServiceFactory` | `chrome/browser/net/proxy_service_factory.cc:25-66` | Trên Android (`!IS_CHROMEOS`), bọc `ProxyConfigService::CreateSystemProxyConfigService(...)` bằng `PrefProxyConfigTrackerImpl(profile_prefs, ...)`. |
| `PrefProxyConfigTrackerImpl` | `components/proxy_config/pref_proxy_config_tracker_impl.cc:433, 464-472, 649-670` | Lắng nghe `proxy_config::prefs::kProxy` (`"proxy"`). Khi user pref có giá trị (`HasUserSetting() == true`), `PrefPrecedes()` trả về `true` và **bỏ qua mọi broadcast thay đổi proxy hệ thống** từ `ProxyConfigServiceAndroid`. Khi `ClearPref(kProxy)`, profile tự rơi về hành vi hệ thống/Direct mặc định. |
| `ProxyConfigServiceAndroid` | `net/proxy_resolution/proxy_config_service.cc:131`, `net/proxy_resolution/proxy_config_service_android.cc:152, 334, 343, 525` | Đọc cấu hình proxy hệ thống từ `ProxyChangeListener` cho các profile không có pref override. |
| `ProxyChangeListener` | `net/android/java/src/org/chromium/net/ProxyChangeListener.java:167, 192, 270` | Nhận `Proxy.PROXY_CHANGE_ACTION` từ Android OS; chỉ ảnh hưởng profile Direct vì `PrefProxyConfigTrackerImpl` chặn ghi đè trên profile đã đặt `kProxy`. |
| `ProxyConfigDictionary` | `components/proxy_config/proxy_config_dictionary.h:48-54` | Hỗ trợ `CreateFixedServers(proxy_server, bypass_list)` (`socks5://host:port`, `http://host:port`) và `CreateDirect()`. |
| `SOCKS5ClientSocket` | `net/socket/socks5_client_socket.cc:254-348` | **Hai phát hiện then chốt:** (1) Luôn gửi `kEndPointDomain` (`0x03`, tên miền thô) → **DNS phân giải hoàn toàn từ xa qua SOCKS5**, không rò DNS cục bộ. (2) Chỉ gửi `kSOCKS5GreetWriteData{0x05, 0x01, 0x00}` → **Chromium native không hỗ trợ SOCKS5 RFC 1929 username/password (`0x02`)**. |
| `HttpStreamFactory::JobController` | `net/http/http_stream_factory_job_controller.cc:950, 972` | Kiểm tra `session_->IsQuicEnabled() && proxy_info_.is_direct()` → **tự động không dùng QUIC/HTTP3 UDP trực tiếp** khi profile đi qua proxy HTTP/SOCKS5. |
| `CreateLoginDelegate` | `chrome/browser/chrome_content_browser_client.cc:7568-7618` | Nhận `auth_info.is_proxy`, `browser_context` (`Profile*`), và `first_auth_attempt` — điểm móc chuẩn để tự động cung cấp `net::AuthCredentials` cho HTTP CONNECT proxy theo đúng từng `Profile`, tránh hiện popup và không lọt sang profile khác. |
| WebRTC & Preloading prefs | `chrome/common/pref_names.h:981`, `third_party/blink/common/peerconnection/webrtc_ip_handling_policy.cc:19`, `chrome/browser/preloading/preloading_prefs.h:20-26` | `prefs::kWebRTCIPHandlingPolicy = "disable_non_proxied_udp"` (theo dõi live qua `PrefWatcher` ở `pref_watcher.cc:146`) và `prefs::kNetworkPredictionOptions = 2 (kDisabled)` tắt prerender/preconnect/DNS prefetch cho profile có proxy. |

---

## 2. Kiến trúc Pha 1 — Per-Profile Proxy (không `VpnService`)

### 2.1. Lưu trữ & đồng bộ cấu hình
- **Java canonical store (`BrowserProfileProxyStore.java` + `BrowserProfileProxyConfig.java`):**
  - Lưu mỗi profile trong `SharedPreferences("titanium_browser_profiles")` theo key `profile_proxy_<dirName>` dưới dạng JSON gồm `type` (`DIRECT` | `SOCKS5` | `HTTP`), `host`, `port`, `username`, `password`.
  - Mật khẩu luôn che (`••••••`) trên UI, `toString()` và mọi log **tuyệt đối không in password**; xoá sạch key khi xoá profile.
  - Chuẩn hoá host/IPv6 (`[ipv6]:port`), kiểm tra cổng `1..65535`, chặn ký tự điều khiển/khoảng trắng để tránh injection vào chuỗi `ProxyRules`.
- **Áp vào Chromium theo từng `Profile`:**
  - Khi user lưu proxy trong UI (`ProfileManager.setBrowserProfileProxy`) **và** mỗi lần profile được nạp (`ProfileManagerAndroid::OnProfileAdded` gọi ngược `ProfileManager.syncProfileProxyForDirectory` trên UI thread):
    - **Direct:** dừng cầu SOCKS5 auth (nếu có), gọi JNI `applyBrowserProfileProxy(dirName, false, "", "", "")` → `ClearPref(kProxy)`, `ClearPref(kWebRTCIPHandlingPolicy)`, `ClearPref(kNetworkPredictionOptions)`, xoá credential trong `ProfileProxyAuthRegistry`.
    - **HTTP (có/không auth):** dừng cầu SOCKS5 auth, áp `CreateFixedServers("http://host:port", "")`, đặt WebRTC `disable_non_proxied_udp`, tắt `kNetworkPredictionOptions`, và đăng ký `(host, port, username, password)` vào `ProfileProxyAuthRegistry` theo `dirName`.
    - **SOCKS5 không auth:** áp trực tiếp `CreateFixedServers("socks5://host:port", "")` + WebRTC `disable_non_proxied_udp` + tắt preloading (cùng đường loopback `socks5://127.0.0.1:<port>` mà Pha 2 sing-box dùng).
    - **SOCKS5 có auth (`username`/`password`):** do Chromium `SOCKS5ClientSocket` chỉ hỗ trợ `0x00`, chạy cầu cục bộ siêu nhẹ thuần Java `LocalSocks5AuthBridge` trên `127.0.0.1:0` riêng cho `dirName`: nhận kết nối `0x00` từ Chromium, xác thực RFC 1929 (`0x02`) với upstream SOCKS5, chuyển tiếp nguyên vẹn gói `CONNECT` (`ATYP=0x03` giữ nguyên remote DNS). Khi cold-launch, pref cũ trỏ cổng chết (fail-closed, không lọt direct) cho đến khi `OnProfileAdded` khởi động cầu mới và cập nhật `kProxy` tức thì.

### 2.2. Xác thực HTTP Proxy không bật popup lặp
- `ProfileProxyAuthRegistry` (`chrome/browser/profiles/profile_proxy_auth_registry.{h,cc}`) lưu map `profile_dir -> {host, port, username, password}` trên UI thread.
- Trong `ChromeContentBrowserClient::CreateLoginDelegate`, nếu `auth_info.is_proxy && first_auth_attempt` và `Profile::FromBrowserContext(browser_context)->GetBaseName()` khớp bản ghi có `host:port` trùng `auth_info.challenger`, trả về `AutoProxyLoginDelegate` tự cấp `net::AuthCredentials` qua `PostTask` (chỉ thử lần đầu để tránh vòng lặp vô hạn nếu sai mật khẩu).

### 2.3. Chống rò rỉ (Leak Prevention)
- **DNS:** SOCKS5 dùng `ATYP=0x03` (remote DNS); HTTP CONNECT gửi tên miền qua lệnh `CONNECT host:port`; tắt `kNetworkPredictionOptions` ngăn DNS prefetch/preconnect cục bộ.
- **QUIC/HTTP3:** Chromium tự bỏ qua QUIC UDP trực tiếp khi `proxy_info_.is_direct() == false`.
- **WebRTC:** Buộc `prefs::kWebRTCIPHandlingPolicy = "disable_non_proxied_udp"` cho mọi profile bật proxy.
- **Hệ thống proxy override:** `PrefProxyConfigTrackerImpl` ưu tiên user pref `kProxy` hơn `ProxyConfigServiceAndroid`.

### 2.4. Thiết kế UI & Bản địa hoá (Anh / Việt)
- **Badge trên danh sách Profile Manager:** cạnh dòng phụ (`Active · Default` / `Tap to switch`) hiển thị rõ nhãn proxy (vd `SOCKS5 · 127.0.0.1:18081` hoặc `HTTP · host:port`), nút cấu hình Proxy riêng (`ic_profile_proxy_24dp`) trên từng hàng profile (kể cả Default và Active để chỉnh proxy trực tiếp mà không phải chuyển profile).
- **Badge trên Footer Pill (điện thoại):** hiển thị chỉ báo nhỏ/tên kèm ký hiệu proxy khi profile đang dùng có bật proxy.
- **Dialog cấu hình Proxy (`BrowserProfileProxyDialog.java`):**
  - Chọn chế độ: `Direct` / `SOCKS5` / `HTTP`.
  - Nhập `Host`, `Port`, `Username` (tuỳ chọn), `Password` (tuỳ chọn, `textPassword`, không log).
  - Nút **Test connection** thực hiện kiểm tra TCP + handshake SOCKS5 (kèm RFC 1929 nếu có auth) hoặc TCP tới HTTP proxy trên luồng nền, báo độ trễ (ms) hoặc lý do lỗi ngay trên dialog.
  - Chuỗi đầy đủ tiếng Anh (`android_chrome_strings.grd`) và tiếng Việt (`translations/android_chrome_strings_vi.xtb`).

### 2.5. Bộ patch Pha 1 (đánh số tiếp `0011..0013`)
1. **`patches/0011-Add-per-profile-proxy-config-store-SOCKS5-auth-bridg.patch`**: `BrowserProfileProxyConfig.java`, `BrowserProfileProxyStore.java`, `LocalSocks5AuthBridge.java`, `ProfileManager.java` hooks, `profile_proxy_auth_registry.{h,cc}`, `profile_manager_android.cc`, `chrome_content_browser_client.cc`, `BUILD.gn`. (Kèm bỏ truyền `colorIndex > 0` vào `CreateMultiProfileAsync` để dọn sạch 2 dòng log non-fatal `IsDefaultAvatarIconIndex` từ Round 3.)
2. **`patches/0012-Add-Android-per-profile-proxy-UI-badges-and-dialog.patch`**: layout `browser_profile_proxy_dialog.xml`, icon `ic_profile_proxy_24dp.xml`, `BrowserProfileProxyDialog.java`, cập nhật `BrowserProfileManagerSheet.java`, `browser_profile_item.xml`, `BottomBarProfileSwitcherCoordinator.java`, `chrome_java_sources.gni`, `chrome_java_resources.gni`.
3. **`patches/0013-Add-English-and-Vietnamese-strings-for-per-profile-p.patch`**: chuỗi EN (`android_chrome_strings.grd`) và VI (`android_chrome_strings_vi.xtb`).

### 2.6. Rủi ro & Kế hoạch kiểm thử Pha 1
- **Rủi ro chính:**
  - `adb reverse` / loopback: Chromium mặc định bỏ qua proxy cho đích `localhost`/`127.0.0.1`, nhưng **không** bỏ qua proxy đặt tại `127.0.0.1:<port>` khi đích là tên miền ngoài (`example.com`, `api.ipify.org`).
  - App bị OS thu hồi nền: cầu `LocalSocks5AuthBridge` chết cùng tiến trình app và được tự khởi tạo lại ngay trong `OnProfileAdded` lần mở kế tiếp (fail-closed vì cổng cũ không còn nghe).
- **Kiểm thử:**
  - Unit test JVM (`tests/proxy/`) cho `BrowserProfileProxyConfig` (parse/validate/IPv6/masking/redacted `toString`) và `LocalSocks5AuthBridge` (test sống qua mock SOCKS5 RFC 1929 upstream trên loopback JVM).
  - Test thực tế trên **Tab Mini** (`Android_CUBIT2FK.local:36875`): dựng 2 proxy Python cục bộ trên Mac (`18081` SOCKS5 không auth, `18082` HTTP CONNECT có auth `u2:p2`, reverse qua `adb reverse`), gán `Alpha -> SOCKS5 127.0.0.1:18081`, `Beta -> HTTP 127.0.0.1:18082 (u2/p2)`, `Default -> Direct`; mở `https://example.com` và kiểm tra log 2 proxy xác nhận tách luồng 100% + kiểm tra WebRTC/DNS/logcat 0 FATAL/ANR.

---

## 3. Đề xuất triển khai Pha 2 — Nhúng sing-box (`libbox`)

### 3.1. Kiến trúc lõi: 1 tiến trình `libbox` đa inbound loopback vs nhiều instance
- **Khuyến nghị mạnh: 1 instance `libbox` duy nhất với nhiều inbound loopback `127.0.0.1:<port>` (1 inbound + 1 outbound tag riêng cho mỗi profile).**
  - **Lý do:** Mỗi `box.Box` Go runtime giữ goroutine/DNS cache/router riêng; chạy N instance tiêu tốn N×RAM (~25–40 MB/instance) và dễ tranh port/file descriptor. Với 1 instance duy nhất dùng `route.rules: [{ "inbound": ["in-profile-1"], "outbound": "out-profile-1" }, ...]`, RAM chỉ tăng ~20–35 MB cố định bất kể số profile, reload mượt khi thêm/sửa profile, và tái dùng **nguyên vẹn** lớp per-profile proxy `socks5://127.0.0.1:<port>` của Pha 1!
- **Chiến lược gán cổng:** Gán dải cổng tĩnh cục bộ trong app (ví dụ `127.0.0.1:19100 + slot`) hoặc ép `127.0.0.1:0` rồi đồng bộ cổng thực tế vào `ProfileManager.setBrowserProfileProxy(dirName, SOCKS5, "127.0.0.1", port)` mỗi lần `libbox` khởi động.

### 3.2. Build `libbox.aar` (gomobile) trên WSL2 — Đã triển khai thực tế
- **Nguồn & phiên bản ghim:** `github.com/sagernet/sing-box v1.12.22` qua lớp vỏ tối giản không `VpnService` tại `singbox/libbox/libbox.go` (`Start`, `Stop`, `IsRunning`, `CheckConfig`, `Version`) và script tái tạo `scripts/build-libbox.sh`.
- **Build tags:** `-tags "with_quic,with_utls,with_clash_api"` (trong v1.12.22, Reality đã gộp vào `with_utls`; bỏ hoàn toàn `with_gvisor`, `with_lwip`, `with_tun`).
- **Tương thích Android 15–17 (16 KB page size):** biên dịch với `CGO_LDFLAGS="-Wl,-z,max-page-size=16384"`, `-trimpath`, `-ldflags="-s -w -buildid= -X github.com/sagernet/sing-box/constant.Version=1.12.22"`, strip bằng `llvm-strip`. Kiểm chứng `readelf -l -W`: cả 4 phân đoạn `LOAD` đều căn `0x4000`.
- **Artifacts arm64 tạo bởi `scripts/build-libbox.sh` (không commit file nhị phân nặng vào git; `build-local.sh` tự chạy nếu thiếu):**
  - `libbox.aar`: 6.9 MB (SHA-256 `8a60ba096fa3c3e9eebb60e1b81849913c1e86e7c34ddba9146f0d03b6e2b182`)
  - `libbox_classes.jar`: 9.8 KB (SHA-256 `f2adb951e69b950a13909ad733b04d15ff1b102d786622b600fe3ebae77b3257`)
  - `jni/arm64-v8a/libgojni.so`: **18.8 MB** (19.678.528 B, SHA-256 `204aa8d8713851b5386146f56e6e196a3c45a0de490dc10dd07bcbab5ce70b92`)
- **Tích hợp APK (`patches/0016..0019`):** `third_party/singbox/BUILD.gn` (`android_java_prebuilt("libbox_java")` + `copy("libgojni")`), `chrome_public_apk_tmpl.gni` (`loadable_modules += ["$root_out_dir/libgojni.so"]`), `proguard/main.flags` (`-keep class go.**` & `libbox.**`). Dung lượng APK tăng **+20 MB** (324 MB → 344 MB, nằm gọn trong mục tiêu 15–25 MB).
- **Lệnh build lại `libbox` trên WSL2:**
  ```bash
  LIBBOX_OUT_DIR="$PWD/chromium/src/third_party/singbox" ./scripts/build-libbox.sh
  ```

### 3.3. Config Import, Outbound per-profile, DNS & Kill Switch
- **Import URI/JSON theo profile:** Parser hỗ trợ link phổ biến (`vless://`, `vmess://`, `trojan://`, `ss://`, `hysteria2://`, `tuic://`, `socks://`, `http://`) + raw outbound JSON, sinh tự động outbound tag `out-<profileDir>` và rule route theo `inbound: ["in-<profileDir>"]`.
- **DNS cô lập:** Trong sing-box config, mỗi `inbound` SOCKS5 nhận domain từ Chromium (`ATYP=0x03`) và router DNS chọn DoH/UDP resolver đi qua **chính outbound của profile đó** (`detour: "out-<profileDir>"`), tránh hoàn toàn rò DNS qua ISP nội bộ.
- **Kill switch (fail-closed):**
  - Chromium của profile luôn trỏ `kProxy = socks5://127.0.0.1:<port>` (không có fallback `DIRECT`). Nếu `libbox` dừng hoặc outbound hỏng, Chromium trả lỗi `ERR_PROXY_CONNECTION_FAILED` thay vì lọt ra mạng thật.
  - Rule mặc định của `libbox` đặt `final: "block"` cho các inbound profile không có outbound hợp lệ.
- **Vòng đời:** Khởi động lazy chỉ khi có ít nhất 1 profile dùng chế độ `sing-box`; tắt sạch khi không còn profile nào dùng hoặc khi app đóng.

---

## 4. Đề xuất triển khai Pha 3 — Nhiễu Fingerprint tất định theo Profile

### 4.1. Nguyên tắc cốt lõi
- **Tất định (Deterministic) theo `profile_seed`:** Sinh 1 khóa ngẫu nhiên 256-bit (`profile_fp_seed`) cố định cho từng profile (lưu cùng profile prefs, reset được khi user bấm "Regenerate fingerprint"). Mọi hàm nhiễu đều băm `(profile_seed, domain/canvas_context)` → cùng 1 profile trên cùng 1 site cho fingerprint **nhất quán** giữa các phiên (không bị anti-bot gắn cờ "fingerprint thay đổi mỗi lần F5"), trong khi 2 profile khác nhau cho 2 fingerprint hoàn toàn tách biệt.
- **Nhất quán chéo bề mặt (Cross-surface consistency):** `User-Agent`, `Sec-CH-UA*`, `navigator.userAgentData`, `Accept-Language`, `navigator.languages`, `Intl.DateTimeFormat().resolvedOptions().timeZone` phải khớp cùng một hồ sơ (vd profile proxy US → TZ `America/New_York`, locale `en-US`).

### 4.2. Danh sách patch & Thứ tự ưu tiên

| Ưu tiên | Hạng mục | Điểm móc Chromium 159 | Rủi ro & lưu ý |
|---|---|---|---|
| **P0 (Đợt 1)** | **Timezone per-profile** | `blink::TimeZoneController` (`third_party/blink/renderer/core/timezone/timezone_controller.cc`) truyền override từ `Profile` prefs qua `RendererPreferences` | Rủi ro thấp; phải đồng bộ cả `Date`, `Intl`, và Worker threads. |
| **P0 (Đợt 1)** | **Language & Accept-Language** | `ProfileNetworkContextService` (`Accept-Language` header) + `RendererPreferences::accept_languages` (`navigator.language`/`languages`) | Rủi ro thấp; Chromium đã hỗ trợ per-profile `intl.accept_languages`. |
| **P0 (Đợt 1)** | **UA & Client Hints (`Sec-CH-UA*`)** | `ChromeContentBrowserClient::GetUserAgentMetadata` / `UserAgentOverride` theo `Profile` | Trung bình: phải đồng bộ cả HTTP header (`Sec-CH-UA-Model/Platform/Full-Version`) lẫn JS `navigator.userAgentData` để tránh mismatch. |
| **P1 (Đợt 2)** | **Hardware / Screen profile** | `NavigatorConcurrentHardware::hardwareConcurrency()`, `NavigatorDeviceMemory::deviceMemory()`, `Screen` (`width/height/avail*`) từ `RendererPreferences` | Trung bình: chọn giá trị phổ biến thực tế trên Android (vd 4/6/8 cores, 4/8 GB RAM); không fake quá lệch gây vỡ layout CSS. |
| **P1 (Đợt 2)** | **Canvas 2D readback noise** | `CanvasRenderingContext2D::getImageData`, `HTMLCanvasElement::toDataURL`/`toBlob` — cộng nhiễu ±1 LSB tất định theo `(seed, origin)` | Trung bình: chỉ áp khi đọc ra (`readback`), không làm bẩn hiển thị GPU; tránh nhiễu pixel hoàn toàn trong suốt (`alpha == 0`). |
| **P2 (Đợt 3)** | **WebGL metadata & readPixels** | `WebGLRenderingContextBase::getParameter` (`UNMASKED_VENDOR/RENDERER_WEBGL` theo preset GPU Android phổ biến như Adreno 740/Mali-G715) + nhiễu `readPixels` | Cao hơn: fake GPU sai đời dễ lộ qua WebGL extensions/limits; nên chỉ dùng bộ preset đồng bộ limits hoặc chỉ nhiễu nhẹ `readPixels`. |
| **P2 (Đợt 3)** | **AudioContext (`OfflineAudioContext`)** | `AudioBuffer::getChannelData` / `AnalyserNode` — thêm nhiễu float siêu nhỏ (`1e-7`) tất định theo `(seed, origin)` | Thấp–trung bình: không nghe thấy bằng tai, phá trùng khớp hash AudioContext giữa các profile. |

### 4.3. Gợi ý kiểm chứng Pha 3
- Đối chiếu 2 profile cạnh nhau trên `browserleaks.com` (IP/WebRTC/Canvas/WebGL/Audio/JS), `amiunique.org`, và `creepjs`: xác nhận cùng 1 profile cho hash ổn định qua reload/restart, còn 2 profile khác nhau có hash khác nhau và không phát sinh cờ "lies/tampering" do lệch UA vs Client Hints.
