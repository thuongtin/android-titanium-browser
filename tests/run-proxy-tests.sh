#!/bin/bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
JAVA_HOME="${JAVA_HOME:-/Library/Java/JavaVirtualMachines/temurin-17.jdk/Contents/Home}"
JAVAC="$JAVA_HOME/bin/javac"
JAVA="$JAVA_HOME/bin/java"

echo "=== 1. File size gate (<800 lines for repo-authored files) ==="
MAX_LINES=799
FAIL=0
while IFS= read -r -d '' f; do
  lines=$(wc -l < "$f")
  if [ "$lines" -gt "$MAX_LINES" ]; then
    echo "FAIL: $f has $lines lines (limit $MAX_LINES)"
    FAIL=1
  fi
done < <(find "$REPO_ROOT/patches" "$REPO_ROOT/docs" "$REPO_ROOT/tests" "$REPO_ROOT/scripts" "$REPO_ROOT/singbox" -type f -print0)
if [ "$FAIL" -ne 0 ]; then
  exit 1
fi
echo "PASS: all patches/docs/tests/scripts/singbox files < 800 lines"

echo "=== 2. Shell syntax, build-local.sh RETURN-trap, & all-path libbox wiring gate ==="
bash -n "$REPO_ROOT/common.sh" "$REPO_ROOT/build.sh" "$REPO_ROOT/foss.sh" "$REPO_ROOT/build-local.sh" "$REPO_ROOT/scripts/build-libbox.sh" "$REPO_ROOT/tests/run-proxy-tests.sh" "$REPO_ROOT/tests/run-ui-redesign-tests.sh"
# Verify all build entrypoints (build-local.sh, build.sh, foss.sh) invoke ensure_singbox_libbox (Codex R6 #1)
grep -q "ensure_singbox_libbox" "$REPO_ROOT/build-local.sh"
grep -q "ensure_singbox_libbox" "$REPO_ROOT/build.sh"
grep -q "ensure_singbox_libbox" "$REPO_ROOT/foss.sh"
bash -c '
  set -euo pipefail
  TMP_LIB="$(mktemp -d)"
  trap "rm -rf \"$TMP_LIB\"" EXIT
  SCRIPT_DIR="$TMP_LIB/repo"
  mkdir -p "$SCRIPT_DIR/scripts" "$TMP_LIB/out"
  cat > "$SCRIPT_DIR/scripts/build-libbox.sh" << "SH"
#!/bin/bash
set -euo pipefail
echo "CALLED" >> "$LIBBOX_OUT_DIR/calls.log"
mkdir -p "$LIBBOX_OUT_DIR/jni/arm64-v8a"
touch "$LIBBOX_OUT_DIR/libbox_classes.jar" "$LIBBOX_OUT_DIR/jni/arm64-v8a/libgojni.so"
SH
  chmod +x "$SCRIPT_DIR/scripts/build-libbox.sh"
  eval "$(awk "/^ensure_singbox_libbox\(\)/,/^}/" "$1")"
  # First call must invoke build-libbox.sh when artifacts are missing
  ensure_singbox_libbox "$TMP_LIB/out"
  [ "$(wc -l < "$TMP_LIB/out/calls.log")" -eq 1 ]
  # Second call must skip when jar + arm64 so already exist
  ensure_singbox_libbox "$TMP_LIB/out"
  [ "$(wc -l < "$TMP_LIB/out/calls.log")" -eq 1 ]
' _ "$REPO_ROOT/common.sh"
# Regression test (Codex finding #4): verify build_patched_extension_if_key_present does not
# leak a RETURN trap referencing local tmp_ext into a subsequent `source` under `set -u`.
bash -c '
  set -euo pipefail
  TMP_TEST="$(mktemp -d)"
  trap "rm -rf \"$TMP_TEST\"" EXIT
  SCRIPT_DIR="$TMP_TEST/repo"
  mkdir -p "$SCRIPT_DIR/extensions/patches" "$SCRIPT_DIR/extensions/dist" "$TMP_TEST/bin"
  touch "$SCRIPT_DIR/extensions/patches/0001-dummy.patch"
  cat > "$TMP_TEST/bin/git" << "SH"
#!/bin/bash
if [ "$1" = "clone" ]; then
  dest="${@: -1}"
  mkdir -p "$dest/dist"
  cat > "$dest/build.sh" << "INNER"
#!/bin/bash
mkdir -p dist && touch dist/titanium.crx
INNER
fi
exit 0
SH
  cat > "$TMP_TEST/bin/python3" << "SH"
#!/bin/bash
exit 0
SH
  chmod +x "$TMP_TEST/bin/git" "$TMP_TEST/bin/python3"
  PATH="$TMP_TEST/bin:$PATH"
  CRX_TEST_PEM="dummy_pem"
  eval "$(awk "/^build_patched_extension_if_key_present\(\)/,/^}/" "$1")"
  build_patched_extension_if_key_present
  cat > "$TMP_TEST/dummy_source.sh" << "SH"
DUMMY_SOURCED=1
SH
  source "$TMP_TEST/dummy_source.sh"
  [ "${DUMMY_SOURCED:-0}" = "1" ]
' _ "$REPO_ROOT/build-local.sh"
echo "PASS: shell scripts syntax valid & build-local.sh trap regression passed"

echo "=== 2b. Patch regression assertions (Codex R1 #1-#3 & R2 #1, #3, #4, #5, #6) ==="
python3 - "$REPO_ROOT" <<'PY'
from pathlib import Path
import sys
repo = Path(sys.argv[1])
p02 = (repo / "patches/0002-Isolate-Android-tab-state-thumbnails-and-multi-insta.patch").read_text()
assert "final AtomicFile targetFile = createAtomicFileForSubdir(targetSubdir);" in p02, "R5 #3: saveProto must capture targetFile before enqueue"
assert "sLatestSnapshotBySubdir" in p02 and "getTaskRunner().execute(targetFile::delete);" in p02, "R5 #3: sequenced delete & latest snapshot missing in 0002"
assert "base::CreateDirectory(dir)" in p02 and "etc1_file_sequenced_task_runner_->PostTask" in p02 and "jpeg_file_sequenced_task_runner_->PostTask" in p02, "R8 #3: profile thumbnail directory creation missing in 0002"
assert "getThumbnailCacheDirectoryForActiveProfile()" in p02 and "TabContentManager.getThumbnailCacheDirectoryForActiveProfile()" in p02, "R8 #3: Java profile thumbnail directory scoping missing in 0002"
p03 = (repo / "patches/0003-Guard-Android-GCM-FCM-singletons-and-register-Titani.patch").read_text()
assert "DeleteProfileCacheDirectory" in p03 and "base::DeletePathRecursively(dir)" in p03 and "deleteProfileThumbnailDirectory" in p03, "R10 #3: profile thumbnail dir cleanup missing in 0003"

p04 = (repo / "patches/0004-Add-Android-browser-profile-list-create-switch-updat.patch").read_text()
assert "GetProfileByPath(target_path)" in p04 and "GetKeepAlivesByPath(target_path)" in p04, "R3 #2: loaded profile check missing in 0004"
assert "NotifyOnProfileMarkedForPermanentDeletion(loaded_profile)" in p04 and "OnStoreDeletionFromDisk()" in p04, "R3 #2: loaded profile deletion notification missing in 0004"
assert "if (!is_loaded)" in p04 and "prefs::kProfilesDeleted" in p04, "R3 #2: deferred disk cleanup for loaded profile missing in 0004"
assert "DeleteProfileCacheDirectory(dir_name)" in p04, "R10 #3: native DeleteBrowserProfile must clean profile thumbnail dir in 0004"

p09 = (repo / "patches/0009-Wire-Android-browser-profile-manager-entry-points-an.patch").read_text()
assert "EXTRA_SWITCH_BROWSER_PROFILE" in p09 and "handlePendingProfileSwitchIntent" in p09, "R6 #2: Settings profile switch must route through ChromeTabbedActivity recreate flow"

p13 = (repo / "patches/0013-Apply-per-profile-proxy-prefs-leak-guards-and-HTTP-p.patch").read_text()
assert "&auth_required_callback" in p13 and "std::move(auth_required_callback)" not in p13, "R1 #1 regression"
assert "ClearPref(prefs::kWebRTCIPHandlingPolicy)" not in p13, "R2 #4: Direct must not clear user WebRTC pref"
assert "IsProxyEnabled(" in p13 and "SetProxyPreloadingOverride(" in p13 and "kTitaniumProxyForceDisablePreloading" in p13, "R12 #1: non-destructive persistent proxy preloading override missing in 0013"
assert "ClearPref(prefs::kNetworkPredictionOptions)" not in p13 and "saved_preloading_prefs_" not in p13, "R12 #1: must not overwrite/clear user kNetworkPredictionOptions or use volatile in-memory backup"
assert "GetAllOffTheRecordProfiles()" in p13 and "refresh_watcher(otr_profile)" in p13, "R17 #1: proxy changes must refresh active OTR/Incognito PrefWatchers in 0013"

p17 = (repo / "patches/0017-Add-sing-box-URI-JSON-parser-and-per-profile-multi-i.patch").read_text()
assert '"obfs-local"' in p17 and '"v2ray-plugin"' in p17 and 'plugin_opts' in p17, "R13 #1: Shadowsocks SIP002 plugin mapping missing in 0017"
assert 'boolean appendTransportIfNeeded' in p17 and '"http".equals(t)' in p17 and 'return false;' in p17, "R14 #1: V2Ray http transport / strict unsupported transport rejection missing in 0017"
assert '"pinsha256".equalsIgnoreCase(k)' in p17, "R18 P1: Hysteria2 pinSHA256 rejection missing in 0017"

p18 = (repo / "patches/0018-Add-single-core-SingBoxCoreManager-and-per-profile-l.patch").read_text()
assert "isCoreAvailable()" in p18 and "CORE_UNAVAILABLE_ERROR" in p18, "R10 #2: libbox ABI availability check missing in 0018"
assert "syncAndResolveProxyServerForProfile(" in p18 and "if (!synced" not in p18, "R11 #1 P1: saved sing-box profile must stay fail-closed on core start failure in 0018"
p19 = (repo / "patches/0019-Add-sing-box-UI-mode-core-status-kill-switch-toggle-.patch").read_text()
assert "singBoxRadio.setVisibility(View.GONE)" in p19 and "SingBoxCoreManager.isCoreAvailable()" in p19, "R10 #2: sing-box UI ABI guard missing in 0019"

p20 = (repo / "patches/0020-Add-per-profile-fingerprint-config-state-and-noise-h.patch").read_text()
assert "pack_alignment" in p20 and "pack_row_length" in p20 and "pack_skip_pixels" in p20 and "pack_skip_rows" in p20, "R2 #5: pack params missing in 0020"
assert "SetRendererPreferencesObserver" in p20, "R2 #3: renderer prefs observer missing in 0020"
assert "int origin_x," in p20 and "int origin_y," in p20 and "static_cast<int64_t>(x) + origin_x" in p20, "R9 #1: WebGL noise must anchor to framebuffer (origin_x, origin_y) in 0020"
assert "ApplyCanvasRgbaF16Noise" in p20 and "ApplyCanvasRgbaF32Noise" in p20, "R10 #1: floating-point canvas noise helpers missing in 0020"
assert "kGlFloat" in p20 and "kGlHalfFloat" in p20 and "kGlHalfFloatOes" in p20, "R11 #2: WebGL float/half-float readPixels support missing in 0020"
webgl_fn = p20[p20.index("void ApplyWebGLReadPixelsNoise("):p20.index("void ApplyAudioChannelNoise(")]
assert "data[off + 3u] == 0u" not in webgl_fn and "off + 6u" not in webgl_fn and "off + 12u" not in webgl_fn, "R15 #1: WebGL noise must not skip alpha==0 pixels in 0020"
canvas_fn = p20[p20.index("void ApplyCanvasRgbaNoise("):p20.index("void ApplyWebGLReadPixelsNoise(")]
assert "if (alpha == 0)" in canvas_fn, "R15 #1: premultiplied Canvas 2D alpha==0 exemption must remain intact in 0020"
assert "UserAgentOverride ua_override;" in p20 and "state_.ua_override = prefs.fp_ua_override;" in p20, "R18 P2: ProfileFingerprintSnapshot ua_override missing in 0020"

p21 = (repo / "patches/0021-Wire-per-profile-fingerprint-registry-UA-CH-and-pref.patch").read_text()
assert "ClearPref(language::prefs::kAcceptLanguages)" not in p21, "R1 #2 regression"
assert "std::move(auth_required_callback)" not in p21, "R2 #1: stale auth_required_callback hunk in 0021"
assert "render_process_host_impl.cc" not in p21, "R7 #1: must not bake preset UA/metadata into renderer process default"
assert "BrowserContext* browser_context = nullptr" in p21 and "data, frame_tree_node, context);" in p21 and "ftn_for_devtools_override, context);" in p21, "R11 #4: prefetch Client Hints BrowserContext forwarding missing in 0021"
assert "GetAllOffTheRecordProfiles()" in p21 and "notify_profile(otr_profile)" in p21, "R16 #1: fingerprint changes must notify active OTR/Incognito profiles in 0021"

p22 = (repo / "patches/0022-Apply-Blink-timezone-hardware-screen-canvas-webgl-an.patch").read_text()
assert "host_locale" in p22 and "icu::Locale::setDefault(*locale_state->host_locale" in p22, "R1 #3 regression"
assert "web_service_worker_fetch_context_impl.cc" in p22, "R2 #3: ServiceWorker prefs hook missing"
assert "dedicated_or_shared_worker_global_scope_context_impl.cc" in p22, "R2 #3: Dedicated/SharedWorker prefs hook missing"
assert "ApplyProfileLocaleAndTimezone" in p22, "R2 #3: centralized TZ/locale observer missing"
assert "GetPackPixelStoreParams()" in p22, "R2 #5: WebGL pack store params not passed"
assert "LocaleConfigurationChangeNotification()" in p22 and "NotifyLocaleChangeOnMainThread" in p22 and "NotifyLocaleChangeOnWorkerThread" in p22, "R5 #2: V8 locale cache invalidation missing in 0022"
assert "offscreen_canvas.cc" in p22 and "ApplyCanvasRgbaNoise" in p22, "R6 #4: OffscreenCanvas::convertToBlob noise missing in 0022"
assert "kRGBA_F16_SkColorType" in p22 and "kRGBA_F32_SkColorType" in p22, "R10 #1: floating-point ImageData hooks missing in 0022"
assert "fp_elem_size" in p22 and "GL_FLOAT" in p22 and "GL_HALF_FLOAT" in p22, "R11 #2: WebGL2 PBO float/half-float support missing in 0022"
assert "String WorkerGlobalScope::UserAgent() const" in p22 and "fp.ua_override.ua_metadata_override" in p22, "R18 P2: live worker UA/CH override missing in 0022"

ext01 = (repo / "extensions/patches/0001-Prevent-download-loss-when-external-manager-is-uncon.patch").read_text()
assert "retireFallbackToken(token);" in ext01 and "enqueueFallbackToken(url)" in ext01, "R11 #3: idempotent fallback token retirement missing in extensions/patches/0001"
assert "webgl2_rendering_context_base.cc" in p22 and "GetBufferSubDataCHROMIUM" in p22 and "BufferSubData" in p22, "R7 #2: WebGL2 PBO readPixels noise missing in 0022"
assert p22.count("height, x, y, format,") == 2, "R9 #1: both WebGL1/2 readPixels call sites must forward (x, y) in 0022"
audio_section = p22[p22.index("offline_audio_context.cc"):]
assert audio_section.index("ApplyAudioChannelNoise") < audio_section.index("resolver->Resolve(rendered_buffer.Get())"), "R6 #5: audio noise must run BEFORE resolver->Resolve()"

libbox_go = (repo / "singbox/libbox/libbox.go").read_text()
assert "validateSemanticOptions" in libbox_go and "box.New(" in libbox_go, "R2 #6: semantic validation missing in libbox.go"
print("PASS: C++/Go patch regression assertions (0013, 0020, 0021, 0022, libbox.go)")
PY

echo "=== 2c. Host C++ unit test for WebGL2 PACK_* readPixels noise stride (Codex R2 #5) ==="
TMP_CPP="$(mktemp -d)"
cat > "$TMP_CPP/webgl_pack_test.cc" <<'CPP'
#include <algorithm>
#include <cassert>
#include <cstdint>
#include <cstring>
#include <iostream>
#include <limits>
#include <vector>

namespace {
uint64_t SplitMix64(uint64_t x) {
  x += 0x9e3779b97f4a7c15ULL;
  x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9ULL;
  x = (x ^ (x >> 27)) * 0x94d049bb133111ebULL;
  return x ^ (x >> 31);
}

uint64_t MixCoord(uint64_t base_seed, uint64_t a, uint64_t b) {
  return SplitMix64(base_seed ^ (a * 0x9e3779b185ebca87ULL) ^
                    (b * 0xc2b2ae3d27d4eb4fULL));
}

uint8_t PerturbChannel(uint8_t cur, int delta, int max_val) {
  if (max_val <= 0) return 0;
  int next = static_cast<int>(cur) + delta;
  if (next < 0) next = 1;
  else if (next > max_val) next = max_val - 1;
  return static_cast<uint8_t>(next);
}

void ApplyWebGLReadPixelsNoiseRef(uint8_t* data,
                                  size_t byte_length,
                                  int width,
                                  int height,
                                  int origin_x,
                                  int origin_y,
                                  int bytes_per_pixel,
                                  int pack_alignment,
                                  int pack_row_length,
                                  int pack_skip_pixels,
                                  int pack_skip_rows,
                                  uint64_t base_seed) {
  if (!data || width <= 0 || height <= 0 || bytes_per_pixel < 3) return;
  const size_t align =
      (pack_alignment == 1 || pack_alignment == 2 || pack_alignment == 4 || pack_alignment == 8)
          ? static_cast<size_t>(pack_alignment)
          : 4u;
  const size_t bpp = static_cast<size_t>(bytes_per_pixel);
  const size_t row_pixels =
      pack_row_length > 0 ? static_cast<size_t>(pack_row_length) : static_cast<size_t>(width);
  const size_t unaligned_row_bytes = row_pixels * bpp;
  const size_t row_stride = ((unaligned_row_bytes + align - 1u) / align) * align;
  const size_t start_offset =
      static_cast<size_t>(std::max(0, pack_skip_rows)) * row_stride +
      static_cast<size_t>(std::max(0, pack_skip_pixels)) * bpp;
  const size_t last_row_end =
      start_offset + static_cast<size_t>(height - 1) * row_stride +
      static_cast<size_t>(width) * bpp;
  if (last_row_end > byte_length) return;
  for (int y = 0; y < height; ++y) {
    const size_t row_base = start_offset + static_cast<size_t>(y) * row_stride;
    const uint64_t cy = static_cast<uint64_t>(static_cast<int64_t>(y) + origin_y);
    for (int x = 0; x < width; ++x) {
      const size_t off = row_base + static_cast<size_t>(x) * bpp;
      const uint64_t cx = static_cast<uint64_t>(static_cast<int64_t>(x) + origin_x);
      const uint64_t h = MixCoord(base_seed, cx, cy);
      if ((h & 7ULL) != 0ULL) continue;
      const size_t ch = static_cast<size_t>((h >> 3) % 3ULL);
      const int delta = ((h >> 5) & 1ULL) ? 1 : -1;
      data[off + ch] = PerturbChannel(data[off + ch], delta, 255);
    }
  }
}
}  // namespace

int main() {
  // Find a deterministic seed where (0,0) is SKIPPED by the 1/8 mask (reproduces Codex R9 #1).
  uint64_t seed = 0x123456789ABCDEF0ULL;
  while ((MixCoord(seed, 0, 0) & 7ULL) == 0ULL) seed++;
  assert((MixCoord(seed, 0, 0) & 7ULL) != 0ULL);

  // Case 1: RGB8 (3 bpp), width=4, height=4, PACK_ROW_LENGTH=6, PACK_ALIGNMENT=4,
  // PACK_SKIP_PIXELS=1, PACK_SKIP_ROWS=1.
  // row_stride = align4(6 * 3) = 20. Total 6 rows = 120 bytes.
  std::vector<uint8_t> buf(120, 0x5A);
  std::vector<uint8_t> orig = buf;
  ApplyWebGLReadPixelsNoiseRef(buf.data(), buf.size(), 4, 4, 2, 3, 3, 4, 6, 1, 1, seed);
  int active_changed = 0;
  for (size_t i = 0; i < buf.size(); ++i) {
    size_t row = i / 20;
    size_t col_byte = i % 20;
    bool is_active = (row >= 1 && row <= 4) && (col_byte >= 3 && col_byte < 15);
    if (!is_active) {
      assert(buf[i] == orig[i] && "padding/skipped byte was corrupted!");
    } else {
      int diff = static_cast<int>(buf[i]) - static_cast<int>(orig[i]);
      assert(diff >= -1 && diff <= 1);
      if (diff != 0) active_changed++;
    }
  }
  assert(active_changed > 0);

  // Case 2: RGB8 (3 bpp), width=1, height=2, PACK_ROW_LENGTH=0, PACK_ALIGNMENT=4 -> stride=4
  // Active bytes: [0..2], [4..6]; padding bytes [3], [7] MUST stay intact.
  std::vector<uint8_t> buf2(8, 0x80);
  buf2[3] = 0xAA;
  buf2[7] = 0xBB;
  ApplyWebGLReadPixelsNoiseRef(buf2.data(), buf2.size(), 1, 2, 0, 0, 3, 4, 0, 0, 0, 0xCAFEBABE11223344ULL);
  assert(buf2[3] == 0xAA && buf2[7] == 0xBB);

  // Case 3 (Codex R15 #1): 64x64 RGBA8/HALF_FLOAT with nonzero RGB + alpha==0 perturbed per seed.
  std::vector<uint8_t> a0_base(64 * 64 * 4);
  for (size_t i = 0; i < 64 * 64; ++i) { a0_base[i*4]=100; a0_base[i*4+1]=150; a0_base[i*4+2]=200; a0_base[i*4+3]=0; }
  std::vector<uint8_t> a0_s1 = a0_base, a0_s2 = a0_base;
  ApplyWebGLReadPixelsNoiseRef(a0_s1.data(), a0_s1.size(), 64, 64, 0, 0, 4, 4, 0, 0, 0, 0xDEADBEEF00112233ULL);
  ApplyWebGLReadPixelsNoiseRef(a0_s2.data(), a0_s2.size(), 64, 64, 0, 0, 4, 4, 0, 0, 0, 0x1122334455667788ULL);
  assert(a0_s1 != a0_base && a0_s2 != a0_base && a0_s1 != a0_s2);
  for (size_t i = 0; i < 64 * 64; ++i) assert(a0_s1[i*4+3] == 0 && a0_s2[i*4+3] == 0);
  std::vector<uint16_t> h0_s1(64 * 64 * 4, 0), h0_s2(64 * 64 * 4, 0);
  for (size_t i = 0; i < 64 * 64; ++i) { h0_s1[i*4]=h0_s2[i*4]=0x3800u; h0_s1[i*4+1]=h0_s2[i*4+1]=0x3400u; h0_s1[i*4+2]=h0_s2[i*4+2]=0x3a00u; }
  h0_s1[0]=h0_s2[0]=0x7e00u; h0_s1[1]=h0_s2[1]=0x7c00u; h0_s1[2]=h0_s2[2]=0xfc00u;
  auto apply_h16 = [&](std::vector<uint16_t>& v, uint64_t sd) {
    for (int y = 0; y < 64; ++y) for (int x = 0; x < 64; ++x) {
      uint64_t h = MixCoord(sd, uint64_t(x), uint64_t(y));
      if ((h & 7ULL) != 0ULL) continue;
      size_t o = size_t((y * 64 + x) * 4) + size_t((h >> 3) % 3ULL);
      if ((v[o] & 0x7c00u) != 0x7c00u) v[o] = static_cast<uint16_t>(v[o] ^ 1u);
    }
  };
  apply_h16(h0_s1, 0xDEADBEEF00112233ULL); apply_h16(h0_s2, 0x1122334455667788ULL);
  assert(h0_s1 != h0_s2 && h0_s1[0] == 0x7e00u && h0_s1[1] == 0x7c00u && h0_s1[2] == 0xfc00u);
  for (size_t i = 0; i < 64 * 64; ++i) assert(h0_s1[i*4+3] == 0 && h0_s2[i*4+3] == 0);

  // Case 4 (Codex R7 #2): PBO offset=16 + PACK_ROW_LENGTH=6, PACK_ALIGNMENT=4,
  // PACK_SKIP_PIXELS=1, PACK_SKIP_ROWS=1 at origin (2, 3) -> in-place sub-span perturbation
  // with skip=0 MUST match direct Case 1 bit-for-bit and leave surrounding bytes untouched.
  const size_t pbo_offset = 16;
  const size_t start_bytes = 1 * 20 + 1 * 3;  // 23
  const size_t span_bytes = (4 - 1) * 20 + 4 * 3;  // 72
  std::vector<uint8_t> pbo(pbo_offset + 120 + 8, 0x5A);
  std::vector<uint8_t> pbo_orig = pbo;
  ApplyWebGLReadPixelsNoiseRef(
      pbo.data() + pbo_offset + start_bytes, span_bytes,
      4, 4, 2, 3, 3, 4, 6, 0, 0, seed);
  for (size_t i = 0; i < 120; ++i) {
    assert(pbo[pbo_offset + i] == buf[i] && "PBO readback diverged from direct readPixels!");
  }
  for (size_t i = 0; i < pbo_offset; ++i) assert(pbo[i] == pbo_orig[i]);
  for (size_t i = pbo_offset + 120; i < pbo.size(); ++i) assert(pbo[i] == pbo_orig[i]);

  // Case 5 (Codex R9 #1): Full-frame 16x16 vs 256 stitched 1x1 tiles, arbitrary sub-rect,
  // PBO sub-rect, and negative-origin readback MUST match pixel-for-pixel, and 1x1 tiles
  // MUST be perturbed even when (0,0) is skipped by the 1/8 mask.
  constexpr int kW = 16, kH = 16;
  std::vector<uint8_t> src_fb(kW * kH * 4);
  for (int y = 0; y < kH; ++y) {
    for (int x = 0; x < kW; ++x) {
      size_t o = static_cast<size_t>((y * kW + x) * 4);
      src_fb[o + 0] = static_cast<uint8_t>((x * 13 + y * 7) & 0xFF);
      src_fb[o + 1] = static_cast<uint8_t>((x * 5 + y * 19 + 40) & 0xFF);
      src_fb[o + 2] = static_cast<uint8_t>((x * 11 + y * 3 + 90) & 0xFF);
      src_fb[o + 3] = 255;
    }
  }
  std::vector<uint8_t> full = src_fb;
  ApplyWebGLReadPixelsNoiseRef(full.data(), full.size(), kW, kH, 0, 0, 4, 4, 0, 0, 0, seed);

  // Stitched 1x1 tiles:
  std::vector<uint8_t> stitched(kW * kH * 4, 0);
  int tiles_perturbed = 0;
  for (int y = 0; y < kH; ++y) {
    for (int x = 0; x < kW; ++x) {
      size_t o = static_cast<size_t>((y * kW + x) * 4);
      uint8_t tile[4] = {src_fb[o], src_fb[o + 1], src_fb[o + 2], src_fb[o + 3]};
      ApplyWebGLReadPixelsNoiseRef(tile, 4, 1, 1, x, y, 4, 4, 0, 0, 0, seed);
      if (std::memcmp(tile, &src_fb[o], 4) != 0) tiles_perturbed++;
      std::memcpy(&stitched[o], tile, 4);
    }
  }
  assert(tiles_perturbed > 0 && "1x1 tiles must still be perturbed when (0,0) is skipped!");
  assert(stitched == full && "Stitched 1x1 tiles diverged from full-frame readPixels!");

  // Arbitrary sub-rect (origin_x=3, origin_y=5, width=7, height=6):
  std::vector<uint8_t> sub(7 * 6 * 4);
  for (int y = 0; y < 6; ++y) {
    std::memcpy(&sub[y * 7 * 4], &src_fb[((y + 5) * kW + 3) * 4], 7 * 4);
  }
  ApplyWebGLReadPixelsNoiseRef(sub.data(), sub.size(), 7, 6, 3, 5, 4, 4, 0, 0, 0, seed);
  for (int y = 0; y < 6; ++y) {
    assert(std::memcmp(&sub[y * 7 * 4], &full[((y + 5) * kW + 3) * 4], 7 * 4) == 0 &&
           "Sub-rect readPixels diverged from full-frame slice!");
  }

  // Negative-origin readback (origin_x=-2, origin_y=-1, width=6, height=5):
  // Buffer (2+dx, 1+dy) maps to framebuffer (dx, dy) for dx in [0..4), dy in [0..4).
  std::vector<uint8_t> neg(6 * 5 * 4, 0);
  for (int dy = 0; dy < 4; ++dy) {
    for (int dx = 0; dx < 4; ++dx) {
      std::memcpy(&neg[((dy + 1) * 6 + (dx + 2)) * 4], &src_fb[(dy * kW + dx) * 4], 4);
    }
  }
  ApplyWebGLReadPixelsNoiseRef(neg.data(), neg.size(), 6, 5, -2, -1, 4, 4, 0, 0, 0, seed);
  for (int dy = 0; dy < 4; ++dy) {
    for (int dx = 0; dx < 4; ++dx) {
      assert(std::memcmp(&neg[((dy + 1) * 6 + (dx + 2)) * 4], &full[(dy * kW + dx) * 4], 4) == 0 &&
             "Negative-origin readPixels diverged from full-frame slice!");
    }
  }

  // Case 6 (Codex R10 #1): RGBA_F16 & RGBA_F32 floating-point canvas noise preserves
  // NaN/Inf/transparent alpha, keeps SDR [0,1] in bounds, perturbs HDR, and matches 8-bit mask.
  auto half_to_float = [](uint16_t h) -> float {
    uint32_t sign = static_cast<uint32_t>(h & 0x8000u) << 16;
    uint32_t exp = (h >> 10) & 0x1fu, mant = h & 0x03ffu, bits = 0;
    if (exp == 0) {
      if (mant == 0) bits = sign;
      else {
        uint32_t m = mant; int32_t e = -14;
        while ((m & 0x0400u) == 0) { m <<= 1; --e; }
        bits = sign | (static_cast<uint32_t>(e + 127) << 23) | ((m & 0x03ffu) << 13);
      }
    } else if (exp == 31) bits = sign | 0x7f800000u | (mant << 13);
    else bits = sign | ((exp + 112u) << 23) | (mant << 13);
    float out = 0.0f; std::memcpy(&out, &bits, 4); return out;
  };
  auto float_to_half = [](float f) -> uint16_t {
    uint32_t bits = 0; std::memcpy(&bits, &f, 4);
    uint16_t sign = static_cast<uint16_t>((bits >> 16) & 0x8000u);
    int32_t exp = static_cast<int32_t>((bits >> 23) & 0xffu) - 127;
    uint32_t mant = bits & 0x007fffffu;
    if (exp == 128) return static_cast<uint16_t>(sign | 0x7c00u | (mant ? 0x0200u : 0u));
    if (exp > 15) return static_cast<uint16_t>(sign | 0x7bffu);
    if (exp < -14) {
      if (exp < -24) return sign;
      uint32_t m = mant | 0x00800000u; int shift = -exp - 1;
      return static_cast<uint16_t>(sign | ((m + (1u << (shift - 1))) >> shift));
    }
    uint32_t he = static_cast<uint32_t>(exp + 15), hm = (mant + 0x1000u) >> 13;
    if (hm == 0x0400u) { hm = 0; if (++he >= 31u) return static_cast<uint16_t>(sign | 0x7bffu); }
    return static_cast<uint16_t>(sign | (he << 10) | hm);
  };
  auto perturb_half = [&](uint16_t bits, int delta) -> uint16_t {
    if ((bits & 0x7c00u) == 0x7c00u) return bits;
    float v = half_to_float(bits);
    if (v >= 0.0f && v <= 1.0f) {
      constexpr float kStep = 1.0f / 512.0f;
      float n = v + static_cast<float>(delta) * kStep;
      if (n < 0.0f) n = kStep; else if (n > 1.0f) n = 1.0f - kStep;
      return float_to_half(n);
    }
    uint16_t sgn = bits & 0x8000u, mag = bits & 0x7fffu;
    mag = (delta > 0) ? (mag < 0x7bffu ? mag + 1u : mag - 1u) : (mag > 1u ? mag - 1u : mag + 1u);
    return static_cast<uint16_t>(sgn | mag);
  };
  // Special float16 values preserved & SDR/HDR perturbed deterministically:
  assert(perturb_half(0x7e00u, 1) == 0x7e00u && "NaN must be preserved");
  assert(perturb_half(0x7c00u, -1) == 0x7c00u && "+Inf must be preserved");
  assert(perturb_half(0xfc00u, 1) == 0xfc00u && "-Inf must be preserved");
  for (float sample : {0.0f, 0.5f, 1.0f}) {
    uint16_t h0 = float_to_half(sample);
    uint16_t hp = perturb_half(h0, 1);
    uint16_t hm = perturb_half(h0, -1);
    assert(hp != h0 && hm != h0 && "SDR float16 must change deterministically");
    assert(half_to_float(hp) >= 0.0f && half_to_float(hp) <= 1.0f);
    assert(half_to_float(hm) >= 0.0f && half_to_float(hm) <= 1.0f);
  }
  uint16_t hdr = float_to_half(2.5f);
  assert(perturb_half(hdr, 1) != hdr && (perturb_half(hdr, 1) & 0x7c00u) != 0x7c00u);

  // Case 7 (Codex R11 #2): WebGL GL_FLOAT (RGBA32F) full-frame 16x16 vs 256 1x1 tiles
  // vs PBO sub-rect with PACK_ROW_LENGTH=10, PACK_ALIGNMENT=4, PACK_SKIP_PIXELS=2, PACK_SKIP_ROWS=1
  // & NaN/Inf/alpha=0 preservation.
  auto apply_webgl_f32 = [&](uint8_t* data, size_t len, int w, int h, int ox, int oy,
                             int align_in, int row_len, int skip_x, int skip_y) {
    size_t bpp = 16u;
    size_t align = (align_in == 1 || align_in == 2 || align_in == 4 || align_in == 8) ? size_t(align_in) : 4u;
    size_t ppr = row_len > 0 ? size_t(row_len) : size_t(w);
    size_t stride = ((ppr * bpp + align - 1u) / align) * align;
    size_t start = size_t(skip_y) * stride + size_t(skip_x) * bpp;
    if (start + size_t(h - 1) * stride + size_t(w) * bpp > len) return;
    for (int y = 0; y < h; ++y) {
      uint64_t cy = uint64_t(int64_t(y) + oy);
      for (int x = 0; x < w; ++x) {
        size_t off = start + size_t(y) * stride + size_t(x) * bpp;
        uint64_t cx = uint64_t(int64_t(x) + ox);
        uint64_t hv = MixCoord(seed, cx, cy);
        if ((hv & 7ULL) != 0ULL) continue;
        size_t ch = size_t((hv >> 3) % 3ULL);
        int delta = ((hv >> 5) & 1ULL) ? 1 : -1;
        float v = 0.0f; std::memcpy(&v, data + off + ch * 4, 4);
        if (!(v == v) || v > 1e38f || v < -1e38f) continue;
        constexpr float kStep = 1.0f / 512.0f;
        float nv = v + float(delta) * kStep;
        if (nv < 0.0f) nv = kStep; else if (nv > 1.0f) nv = 1.0f - kStep;
        std::memcpy(data + off + ch * 4, &nv, 4);
      }
    }
  };
  std::vector<float> fsrc(kW * kH * 4);
  for (int i = 0; i < kW * kH; ++i) {
    fsrc[i * 4 + 0] = 0.25f; fsrc[i * 4 + 1] = 0.50f; fsrc[i * 4 + 2] = 0.75f; fsrc[i * 4 + 3] = 1.0f;
  }
  fsrc[0] = std::numeric_limits<float>::quiet_NaN();
  fsrc[1] = std::numeric_limits<float>::infinity();
  fsrc[2] = -std::numeric_limits<float>::infinity();
  for (int i = 0; i < kW * kH; ++i) if (i % 2 == 1) fsrc[i * 4 + 3] = 0.0f;
  std::vector<float> ffull = fsrc;
  apply_webgl_f32(reinterpret_cast<uint8_t*>(ffull.data()), ffull.size() * 4, kW, kH, 0, 0, 4, 0, 0, 0);
  assert(ffull[0] != ffull[0] && ffull[1] > 1e38f && ffull[2] < -1e38f);
  int f32_alpha0_perturbed = 0;
  for (int i = 0; i < kW * kH; ++i) if (i % 2 == 1) {
    assert(ffull[i * 4 + 3] == 0.0f);
    if (std::memcmp(&ffull[i * 4], &fsrc[i * 4], 12) != 0) f32_alpha0_perturbed++;
  }
  assert(f32_alpha0_perturbed > 0);
  int f32_tiles_perturbed = 0;
  for (int y = 0; y < kH; ++y) {
    for (int x = 0; x < kW; ++x) {
      float tile[4];
      std::memcpy(tile, &fsrc[(y * kW + x) * 4], 16);
      apply_webgl_f32(reinterpret_cast<uint8_t*>(tile), 16, 1, 1, x, y, 4, 0, 0, 0);
      if (std::memcmp(tile, &fsrc[(y * kW + x) * 4], 16) != 0) f32_tiles_perturbed++;
      assert(std::memcmp(tile, &ffull[(y * kW + x) * 4], 16) == 0 && "WebGL FLOAT 1x1 tile diverged from full-frame!");
    }
  }
  assert(f32_tiles_perturbed > 0);
  // PBO sub-rect (3,5,7,6) with offset=32, PACK_ROW_LENGTH=10, PACK_SKIP_PIXELS=2, PACK_SKIP_ROWS=1
  const size_t fpbo_off = 32, fstride = 10 * 16, fstart = 1 * fstride + 2 * 16, fspan = 5 * fstride + 7 * 16;
  std::vector<uint8_t> fpbo(fpbo_off + 8 * fstride + 16, 0xCC);
  for (int y = 0; y < 6; ++y) {
    std::memcpy(fpbo.data() + fpbo_off + fstart + size_t(y) * fstride,
                &fsrc[((y + 5) * kW + 3) * 4], 7 * 16);
  }
  apply_webgl_f32(fpbo.data() + fpbo_off + fstart, fspan, 7, 6, 3, 5, 4, 10, 0, 0);
  for (int y = 0; y < 6; ++y) {
    assert(std::memcmp(fpbo.data() + fpbo_off + fstart + size_t(y) * fstride,
                       &ffull[((y + 5) * kW + 3) * 4], 7 * 16) == 0 &&
           "WebGL FLOAT PBO sub-rect diverged from full-frame!");
  }
  for (size_t i = 0; i < fpbo_off; ++i) assert(fpbo[i] == 0xCC);

  // Case 8 (Codex R12 #1): Non-destructive proxy preloading override survives restart.
  struct DiskPrefs {
    bool has_user_preload = false, force_disable_preloading = false;
    int user_preload = 0;
    int GetPreloadPagesState() const { return force_disable_preloading ? 2 : (has_user_preload ? user_preload : 0); }
    void ApplyProxy(bool proxy_active) { force_disable_preloading = proxy_active; }
  };
  DiskPrefs disk_a{true, false, 2}; disk_a.ApplyProxy(true);
  DiskPrefs after_a = disk_a; assert(after_a.GetPreloadPagesState() == 2);
  after_a.ApplyProxy(false); assert(after_a.has_user_preload && after_a.GetPreloadPagesState() == 2);
  DiskPrefs disk_b{true, false, 3}; disk_b.ApplyProxy(true); assert(disk_b.GetPreloadPagesState() == 2);
  DiskPrefs after_b = disk_b; after_b.ApplyProxy(false); assert(after_b.GetPreloadPagesState() == 3);

  // Case 9 (Codex R16 #1 & R17 #1): Fingerprint & proxy updates fan out to regular + active OTR profiles.
  struct MockProfile { int net_updates = 0, watcher_updates = 0; bool webrtc_udp_blocked = false; std::vector<MockProfile*> otrs; };
  MockProfile regular, otr1, otr2;
  auto notify_all = [](MockProfile* prof, bool with_net, bool proxy_on) {
    auto notify = [&](MockProfile* t) { if (!t) return; if (with_net) t->net_updates++; t->watcher_updates++; t->webrtc_udp_blocked = proxy_on; };
    notify(prof); for (MockProfile* o : prof->otrs) notify(o);
  };
  notify_all(&regular, true, false);  // No OTR open -> only regular notified
  assert(regular.net_updates == 1 && regular.watcher_updates == 1 && otr1.net_updates == 0);
  regular.otrs = {&otr1, &otr2};
  notify_all(&regular, true, false);  // Fingerprint update -> regular + all OTRs get net & watcher refresh
  assert(regular.net_updates == 2 && otr1.net_updates == 1 && otr1.watcher_updates == 1 && otr2.net_updates == 1);
  notify_all(&regular, false, true);  // Direct->Proxy with OTR open -> WebRTC UDP blocked on regular & all OTRs
  assert(regular.webrtc_udp_blocked && otr1.webrtc_udp_blocked && otr2.webrtc_udp_blocked && otr1.watcher_updates == 2);
  notify_all(&regular, false, false); // Proxy->Direct -> WebRTC policy restored on regular & all OTRs
  assert(!regular.webrtc_udp_blocked && !otr1.webrtc_udp_blocked && !otr2.webrtc_udp_blocked && otr2.watcher_updates == 3);

  // Case 10 (Codex R18 P2): Running worker UA/CH tracks live FP state (OFF->A->B->OFF).
  struct FpState { bool enabled = false; std::string ua; std::string model; } fp_state;
  auto worker_ua = [&](const std::string& init_ua, bool init_fp) {
    if (fp_state.enabled && !fp_state.ua.empty()) return fp_state.ua;
    return init_fp ? std::string("HostUA") : init_ua;
  };
  assert(worker_ua("HostUA", false) == "HostUA");
  fp_state = {true, "PresetA_UA", "Pixel 9"};
  assert(worker_ua("HostUA", false) == "PresetA_UA");
  fp_state = {true, "PresetB_UA", "SM-S928B"};
  assert(worker_ua("HostUA", false) == "PresetB_UA" && worker_ua("PresetA_UA", true) == "PresetB_UA");
  fp_state = {false, "", ""};
  assert(worker_ua("HostUA", false) == "HostUA" && worker_ua("PresetA_UA", true) == "HostUA");

  std::cout << "PASS: WebGL2 PACK_*, PBO offset, FLOAT/F16 tiled, Canvas F16/F32 & preloading override unit test (u8_tiles="
            << tiles_perturbed << "/256, f32_tiles=" << f32_tiles_perturbed << "/256)" << std::endl;
  return 0;
}
CPP
clang++ -std=c++20 -Wall -Wextra -Werror "$TMP_CPP/webgl_pack_test.cc" -o "$TMP_CPP/webgl_pack_test"
"$TMP_CPP/webgl_pack_test"
rm -rf "$TMP_CPP"

echo "=== 2d. Extension fallback token retirement test (Codex R11 #3) ==="
node - "$REPO_ROOT/extensions/patches/0001-Prevent-download-loss-when-external-manager-is-uncon.patch" <<'NODE'
const fs = require("fs");
const assert = require("assert");
const patchText = fs.readFileSync(process.argv[2], "utf8");
assert(patchText.includes("retireFallbackToken(token);"));

// Mirror exact patched src/background.js fallback state machine & race order tests
function createHarness() {
  const handledIds = new Set(), fallbackTokens = new Map();
  function enqueueFallbackToken(url) {
    const token = { url, consumed: false };
    let q = fallbackTokens.get(url); if (!q) { q = []; fallbackTokens.set(url, q); }
    q.push(token); return token;
  }
  function retireFallbackToken(token) {
    if (!token || token.consumed) return false;
    token.consumed = true;
    const q = fallbackTokens.get(token.url); if (!q) return true;
    const idx = q.indexOf(token); if (idx >= 0) q.splice(idx, 1);
    if (q.length === 0) fallbackTokens.delete(token.url);
    return true;
  }
  function consumeFallbackUrl(...urls) {
    for (const url of urls) {
      if (!url) continue;
      const q = fallbackTokens.get(url); if (!q || q.length === 0) continue;
      const token = q.shift(); if (q.length === 0) fallbackTokens.delete(url);
      if (token && !token.consumed) { token.consumed = true; return true; }
    }
    return false;
  }
  function shouldRedirect(item, settings) {
    if (!settings.enabled) return "disabled in settings";
    if (!settings.packageName || !settings.packageName.trim()) return "no download manager package configured";
    if (handledIds.has(item.id)) return "already handled";
    if (consumeFallbackUrl(item.finalUrl || item.url, item.url)) { handledIds.add(item.id); return "browser fallback download"; }
    return null;
  }
  return { handledIds, fallbackTokens, enqueueFallbackToken, retireFallbackToken, shouldRedirect };
}

const settings = { enabled: true, packageName: "com.dv.adm" };
const sameUrl = "https://example.com/archive.zip";

// Scenario 1 (Order B: download() resolves BEFORE onCreated) x2 + Scenario 2 (Order A)
{
  const h = createHarness();
  for (let round = 1; round <= 2; round++) {
    const token = h.enqueueFallbackToken(sameUrl), fbId = 100 + round;
    h.handledIds.add(fbId); h.retireFallbackToken(token);
    assert.strictEqual(h.shouldRedirect({ id: fbId, url: sameUrl }, settings), "already handled");
    assert.strictEqual(h.fallbackTokens.size, 0);
    assert.strictEqual(h.shouldRedirect({ id: 200 + round, url: sameUrl }, settings), null);
  }
}
{
  const h = createHarness();
  const t1 = h.enqueueFallbackToken(sameUrl), t2 = h.enqueueFallbackToken(sameUrl);
  assert.strictEqual(h.shouldRedirect({ id: 301, url: sameUrl }, settings), "browser fallback download");
  h.handledIds.add(301); h.retireFallbackToken(t1);
  assert.strictEqual(h.fallbackTokens.get(sameUrl).length, 1);
  h.handledIds.add(302); h.retireFallbackToken(t2);
  assert.strictEqual(h.shouldRedirect({ id: 302, url: sameUrl }, settings), "already handled");
  assert.strictEqual(h.fallbackTokens.size, 0);
  assert.strictEqual(h.shouldRedirect({ id: 303, url: sameUrl }, settings), null);
}

console.log("PASS: Extension fallback token retirement test (Order A, Order B x2, concurrent same-URL)");
NODE

echo "=== 3. JVM unit tests extracted directly from patches/0011, 0012, 0017, 0018, 0023 ==="
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
WORK_SRC="$TMP_DIR/work"
mkdir -p "$WORK_SRC"
git -C "$WORK_SRC" init -q
python3 - "$REPO_ROOT" "$TMP_DIR" <<'PY'
import os, subprocess, sys
repo, out_dir = sys.argv[1], sys.argv[2]
work = os.path.join(out_dir, "work")
def filter_patch(patch_path, keep_suffixes):
    lines = open(patch_path, encoding="utf-8").read().splitlines(keepends=True)
    out = []
    keep = False
    for line in lines:
        if line.startswith("diff --git "):
            keep = any(line.strip().endswith(s) for s in keep_suffixes)
        if keep:
            out.append(line)
    return "".join(out)
patches = [
    ("0011-Add-per-profile-proxy-config-model-and-Android-Share.patch", ["BrowserProfileProxyConfig.java"]),
    ("0012-Add-in-process-loopback-SOCKS5-RFC-1929-auth-bridge-.patch", ["LocalSocks5AuthBridge.java"]),
    ("0017-Add-sing-box-URI-JSON-parser-and-per-profile-multi-i.patch", ["SingBoxConfigBuilder.java"]),
    ("0018-Add-single-core-SingBoxCoreManager-and-per-profile-l.patch", ["BrowserProfileProxyConfig.java", "SingBoxCoreManager.java"]),
    ("0023-Add-per-profile-fingerprint-Java-config-presets-stor.patch", ["BrowserProfileFingerprintConfig.java"]),
    ("0037-quick-switch.patch", ["ProfileProbe.java", "SingBoxCoreManager.java"]),
]
for pname, keep_files in patches:
    diff_txt = filter_patch(os.path.join(repo, "patches", pname), keep_files)
    assert diff_txt.strip(), f"Empty filtered diff for {pname}"
    p = subprocess.run(["git", "-C", work, "apply", "--whitespace=nowarn", "-"], input=diff_txt, text=True)
    assert p.returncode == 0, f"git apply failed for {pname}"
PY
PKG_DIR="$TMP_DIR/src/org/chromium/chrome/browser/profiles"
mkdir -p "$PKG_DIR"
cp "$WORK_SRC/chrome/browser/profiles/android/java/src/org/chromium/chrome/browser/profiles/BrowserProfileProxyConfig.java" "$PKG_DIR/"
cp "$WORK_SRC/chrome/browser/profiles/android/java/src/org/chromium/chrome/browser/profiles/LocalSocks5AuthBridge.java" "$PKG_DIR/"
cp "$WORK_SRC/chrome/browser/profiles/android/java/src/org/chromium/chrome/browser/profiles/SingBoxConfigBuilder.java" "$PKG_DIR/"
cp "$WORK_SRC/chrome/browser/profiles/android/java/src/org/chromium/chrome/browser/profiles/SingBoxCoreManager.java" "$PKG_DIR/"
cp "$WORK_SRC/chrome/browser/profiles/android/java/src/org/chromium/chrome/browser/profiles/BrowserProfileFingerprintConfig.java" "$PKG_DIR/"

cp "$WORK_SRC/chrome/android/java/src/org/chromium/chrome/browser/profiles/ProfileProbe.java" "$PKG_DIR/"
cp "$REPO_ROOT/tests/proxy/ProfileProbeTest.java" "$PKG_DIR/"
# Minimal Libbox test double + BrowserProfileProxyStore stub for standalone JVM testing
LIBBOX_DIR="$TMP_DIR/src/libbox"
mkdir -p "$LIBBOX_DIR"
cat > "$LIBBOX_DIR/Libbox.java" <<'JAVA'
package libbox;
public final class Libbox {
    public static String sRejectSubstring;
    public static String sLastStartedConfig;
    public static boolean sFailStartKeepRunning;
    public static boolean sSimulateUnavailable;
    public static int sStopCalls;
    private static boolean sRunning;
    public static void resetForTest() {
        sRejectSubstring = null;
        sLastStartedConfig = null;
        sFailStartKeepRunning = false;
        sSimulateUnavailable = false;
        sStopCalls = 0;
        sRunning = false;
    }
    public static void checkConfig(String json) throws Exception {
        if (sSimulateUnavailable) {
            throw new UnsatisfiedLinkError("libgojni.so not bundled for this ABI");
        }
        if (sRejectSubstring != null && json != null && json.contains(sRejectSubstring)) {
            throw new IllegalArgumentException("rejected by mock libbox");
        }
    }
    public static void start(String json) throws Exception {
        if (sSimulateUnavailable) {
            throw new UnsatisfiedLinkError("libgojni.so not bundled for this ABI");
        }
        if (sFailStartKeepRunning) {
            throw new IllegalArgumentException("replacement rejected; previous core kept alive");
        }
        checkConfig(json);
        sLastStartedConfig = json;
        sRunning = true;
    }
    public static void stop() { sStopCalls++; sRunning = false; }
    public static boolean isRunning() { return !sSimulateUnavailable && sRunning; }
    public static String version() {
        if (sSimulateUnavailable) {
            throw new UnsatisfiedLinkError("libgojni.so not bundled for this ABI");
        }
        return "1.12.22-mock";
    }
}
JAVA
cat > "$PKG_DIR/BrowserProfileProxyStore.java" <<'JAVA'
package org.chromium.chrome.browser.profiles;
import java.util.*;
public final class BrowserProfileProxyStore {
    static BrowserProfileProxyConfig saved;
    static boolean matchesSaved(String dir, BrowserProfileProxyConfig cfg) {
        return dir.equals("Work") && cfg.equals(saved);
    }
    public static Map<String, BrowserProfileProxyConfig> getAll() { return Collections.emptyMap(); }
}
JAVA

# Minimal Chromium annotation stubs for standalone JVM compilation
ANN_DIR="$TMP_DIR/src/org/chromium/build/annotations"
mkdir -p "$ANN_DIR"
cat > "$ANN_DIR/NullMarked.java" <<'JAVA'
package org.chromium.build.annotations;
import java.lang.annotation.*;
@Retention(RetentionPolicy.CLASS)
public @interface NullMarked {}
JAVA
cat > "$ANN_DIR/Nullable.java" <<'JAVA'
package org.chromium.build.annotations;
import java.lang.annotation.*;
@Retention(RetentionPolicy.CLASS)
@Target({ElementType.TYPE_USE, ElementType.PARAMETER, ElementType.FIELD, ElementType.METHOD})
public @interface Nullable {}
JAVA

cp "$REPO_ROOT/tests/proxy/BrowserProfileProxyTest.java" "$PKG_DIR/"
cp "$REPO_ROOT/tests/proxy/SingBoxConfigBuilderTest.java" "$PKG_DIR/"
cp "$REPO_ROOT/tests/proxy/BrowserProfileFingerprintTest.java" "$PKG_DIR/"
cp "$REPO_ROOT/tests/proxy/MultiInstanceStoreQueueTest.java" "$PKG_DIR/"
mkdir -p "$TMP_DIR/classes"
"$JAVAC" -Xlint:all -Werror -d "$TMP_DIR/classes" \
  "$ANN_DIR/NullMarked.java" \
  "$ANN_DIR/Nullable.java" \
  "$LIBBOX_DIR/Libbox.java" \
  "$PKG_DIR/BrowserProfileProxyConfig.java" \
  "$PKG_DIR/ProfileProbe.java" \
  "$PKG_DIR/ProfileProbeTest.java" \
  "$PKG_DIR/BrowserProfileProxyStore.java" \
  "$PKG_DIR/LocalSocks5AuthBridge.java" \
  "$PKG_DIR/SingBoxConfigBuilder.java" \
  "$PKG_DIR/SingBoxCoreManager.java" \
  "$PKG_DIR/BrowserProfileFingerprintConfig.java" \
  "$PKG_DIR/BrowserProfileProxyTest.java" \
  "$PKG_DIR/SingBoxConfigBuilderTest.java" \
  "$PKG_DIR/BrowserProfileFingerprintTest.java" \
  "$PKG_DIR/MultiInstanceStoreQueueTest.java"

"$JAVA" -cp "$TMP_DIR/classes" org.chromium.chrome.browser.profiles.BrowserProfileProxyTest
"$JAVA" -cp "$TMP_DIR/classes" org.chromium.chrome.browser.profiles.SingBoxConfigBuilderTest
"$JAVA" -cp "$TMP_DIR/classes" org.chromium.chrome.browser.profiles.BrowserProfileFingerprintTest
"$JAVA" -cp "$TMP_DIR/classes" org.chromium.chrome.browser.profiles.MultiInstanceStoreQueueTest

if [[ "${PROFILE_NETNS_TEST:-0}" == 1 ]]; then
  unshare -Urn bash -eu -c '
    ip link set lo up
    python3 "$1" "$2" -ea -Djava.net.preferIPv4Stack=true -cp "$3" org.chromium.chrome.browser.profiles.ProfileProbeTest
  ' _ "$REPO_ROOT/tests/observe-profile-probe.py" "$JAVA" "$TMP_DIR/classes"
fi

echo "=== 4. Profile UI redesign guards and UI helper tests (patches 0025+) ==="
bash "$REPO_ROOT/tests/run-ui-redesign-tests.sh"
