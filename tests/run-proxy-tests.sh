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
bash -n "$REPO_ROOT/common.sh" "$REPO_ROOT/build.sh" "$REPO_ROOT/foss.sh" "$REPO_ROOT/build-local.sh" "$REPO_ROOT/scripts/build-libbox.sh" "$REPO_ROOT/tests/run-proxy-tests.sh"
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

p04 = (repo / "patches/0004-Add-Android-browser-profile-list-create-switch-updat.patch").read_text()
assert "GetProfileByPath(target_path)" in p04 and "GetKeepAlivesByPath(target_path)" in p04, "R3 #2: loaded profile check missing in 0004"
assert "NotifyOnProfileMarkedForPermanentDeletion(loaded_profile)" in p04 and "OnStoreDeletionFromDisk()" in p04, "R3 #2: loaded profile deletion notification missing in 0004"
assert "if (!is_loaded)" in p04 and "prefs::kProfilesDeleted" in p04, "R3 #2: deferred disk cleanup for loaded profile missing in 0004"

p09 = (repo / "patches/0009-Wire-Android-browser-profile-manager-entry-points-an.patch").read_text()
assert "EXTRA_SWITCH_BROWSER_PROFILE" in p09 and "handlePendingProfileSwitchIntent" in p09, "R6 #2: Settings profile switch must route through ChromeTabbedActivity recreate flow"

p13 = (repo / "patches/0013-Apply-per-profile-proxy-prefs-leak-guards-and-HTTP-p.patch").read_text()
assert "&auth_required_callback" in p13 and "std::move(auth_required_callback)" not in p13, "R1 #1 regression"
assert "ClearPref(prefs::kWebRTCIPHandlingPolicy)" not in p13, "R2 #4: Direct must not clear user WebRTC pref"
assert "IsProxyEnabled(" in p13 and "SaveUserPreloadingPrefIfUnset(" in p13, "R2 #4: non-destructive proxy guards missing"

p20 = (repo / "patches/0020-Add-per-profile-fingerprint-config-state-and-noise-h.patch").read_text()
assert "pack_alignment" in p20 and "pack_row_length" in p20 and "pack_skip_pixels" in p20 and "pack_skip_rows" in p20, "R2 #5: pack params missing in 0020"
assert "SetRendererPreferencesObserver" in p20, "R2 #3: renderer prefs observer missing in 0020"

p21 = (repo / "patches/0021-Wire-per-profile-fingerprint-registry-UA-CH-and-pref.patch").read_text()
assert "ClearPref(language::prefs::kAcceptLanguages)" not in p21, "R1 #2 regression"
assert "std::move(auth_required_callback)" not in p21, "R2 #1: stale auth_required_callback hunk in 0021"
assert "render_process_host_impl.cc" not in p21, "R7 #1: must not bake preset UA/metadata into renderer process default"

p22 = (repo / "patches/0022-Apply-Blink-timezone-hardware-screen-canvas-webgl-an.patch").read_text()
assert "host_locale" in p22 and "icu::Locale::setDefault(*locale_state->host_locale" in p22, "R1 #3 regression"
assert "web_service_worker_fetch_context_impl.cc" in p22, "R2 #3: ServiceWorker prefs hook missing"
assert "dedicated_or_shared_worker_global_scope_context_impl.cc" in p22, "R2 #3: Dedicated/SharedWorker prefs hook missing"
assert "ApplyProfileLocaleAndTimezone" in p22, "R2 #3: centralized TZ/locale observer missing"
assert "GetPackPixelStoreParams()" in p22, "R2 #5: WebGL pack store params not passed"
assert "LocaleConfigurationChangeNotification()" in p22 and "NotifyLocaleChangeOnMainThread" in p22 and "NotifyLocaleChangeOnWorkerThread" in p22, "R5 #2: V8 locale cache invalidation missing in 0022"
assert "offscreen_canvas.cc" in p22 and "ApplyCanvasRgbaNoise" in p22, "R6 #4: OffscreenCanvas::convertToBlob noise missing in 0022"
assert "webgl2_rendering_context_base.cc" in p22 and "GetBufferSubDataCHROMIUM" in p22 and "BufferSubData" in p22, "R7 #2: WebGL2 PBO readPixels noise missing in 0022"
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
#include <vector>

namespace {
uint64_t SplitMix64(uint64_t x) {
  x += 0x9e3779b97f4a7c15ULL;
  x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9ULL;
  x = (x ^ (x >> 27)) * 0x94d049bb133111ebULL;
  return x ^ (x >> 31);
}

void ApplyWebGLReadPixelsNoiseRef(uint8_t* data,
                                  size_t byte_length,
                                  int width,
                                  int height,
                                  int bytes_per_pixel,
                                  int pack_alignment,
                                  int pack_row_length,
                                  int pack_skip_pixels,
                                  int pack_skip_rows,
                                  uint64_t seed) {
  if (!data || width <= 0 || height <= 0 || bytes_per_pixel < 3) return;
  const int alignment = std::max(1, pack_alignment);
  const size_t bpp = static_cast<size_t>(bytes_per_pixel);
  const size_t row_pixels =
      pack_row_length > 0 ? static_cast<size_t>(pack_row_length) : static_cast<size_t>(width);
  const size_t unaligned_row_bytes = row_pixels * bpp;
  const size_t row_stride =
      ((unaligned_row_bytes + static_cast<size_t>(alignment) - 1) /
       static_cast<size_t>(alignment)) *
      static_cast<size_t>(alignment);
  const size_t base_offset =
      static_cast<size_t>(std::max(0, pack_skip_rows)) * row_stride +
      static_cast<size_t>(std::max(0, pack_skip_pixels)) * bpp;
  const size_t active_row_bytes = static_cast<size_t>(width) * bpp;
  const int channels = std::min(3, bytes_per_pixel);
  for (int y = 0; y < height; ++y) {
    const size_t row_start = base_offset + static_cast<size_t>(y) * row_stride;
    if (row_start + active_row_bytes > byte_length) break;
    for (int x = 0; x < width; ++x) {
      const size_t idx = row_start + static_cast<size_t>(x) * bpp;
      if (bytes_per_pixel >= 4 && data[idx + 3] == 0) continue;
      for (int c = 0; c < channels; ++c) {
        uint64_t h = SplitMix64(seed ^ (static_cast<uint64_t>(y) << 32) ^
                                (static_cast<uint64_t>(x) << 8) ^ static_cast<uint64_t>(c));
        int delta = static_cast<int>(h % 3) - 1;
        int val = std::clamp(static_cast<int>(data[idx + c]) + delta, 0, 255);
        data[idx + c] = static_cast<uint8_t>(val);
      }
    }
  }
}
}  // namespace

int main() {
  // Case 1: RGB8 (3 bpp), width=2, height=2, PACK_ROW_LENGTH=4, PACK_ALIGNMENT=4,
  // PACK_SKIP_PIXELS=1, PACK_SKIP_ROWS=1.
  // row_stride = align4(4 * 3) = 12. Total 4 rows = 48 bytes.
  // Active pixels: rows 1..2, cols 1..2 => byte offsets:
  //   row 1: [12+3 .. 12+8] = [15..20]
  //   row 2: [24+3 .. 24+8] = [27..32]
  std::vector<uint8_t> buf(48, 0x5A);
  std::vector<uint8_t> orig = buf;
  ApplyWebGLReadPixelsNoiseRef(buf.data(), buf.size(), 2, 2, 3, 4, 4, 1, 1, 0x123456789ABCDEF0ULL);
  int active_changed = 0;
  for (size_t i = 0; i < buf.size(); ++i) {
    bool is_active = (i >= 15 && i <= 20) || (i >= 27 && i <= 32);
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
  ApplyWebGLReadPixelsNoiseRef(buf2.data(), buf2.size(), 1, 2, 3, 4, 0, 0, 0, 0xCAFEBABE11223344ULL);
  assert(buf2[3] == 0xAA && buf2[7] == 0xBB);

  // Case 3: RGBA8 with alpha == 0 skipped
  std::vector<uint8_t> buf3 = {100, 100, 100, 0, 100, 100, 100, 255};
  ApplyWebGLReadPixelsNoiseRef(buf3.data(), buf3.size(), 2, 1, 4, 4, 0, 0, 0, 0xDEADBEEF00112233ULL);
  assert(buf3[0] == 100 && buf3[1] == 100 && buf3[2] == 100 && buf3[3] == 0);

  // Case 4 (Codex R7 #2): PBO offset=16 + PACK_ROW_LENGTH=4, PACK_ALIGNMENT=4,
  // PACK_SKIP_PIXELS=1, PACK_SKIP_ROWS=1 -> in-place sub-span perturbation at
  // [offset + start_bytes, offset + start_bytes + span_bytes) with skip=0 MUST match
  // direct readPixels bit-for-bit and leave prefix/skipped/padding/trailing bytes untouched.
  const size_t pbo_offset = 16;
  const size_t start_bytes = 1 * 12 + 1 * 3;  // 15
  const size_t span_bytes = (2 - 1) * 12 + 2 * 3;  // 18
  std::vector<uint8_t> pbo(pbo_offset + 48 + 8, 0x5A);
  std::vector<uint8_t> pbo_orig = pbo;
  ApplyWebGLReadPixelsNoiseRef(
      pbo.data() + pbo_offset + start_bytes, span_bytes,
      2, 2, 3, 4, 4, 0, 0, 0x123456789ABCDEF0ULL);
  // Every byte inside [pbo_offset .. pbo_offset + 48) MUST equal direct Case 1 `buf`!
  for (size_t i = 0; i < 48; ++i) {
    assert(pbo[pbo_offset + i] == buf[i] && "PBO readback diverged from direct readPixels!");
  }
  // Prefix [0..16) and trailing [64..72) bytes MUST stay untouched!
  for (size_t i = 0; i < pbo_offset; ++i) assert(pbo[i] == pbo_orig[i]);
  for (size_t i = pbo_offset + 48; i < pbo.size(); ++i) assert(pbo[i] == pbo_orig[i]);

  std::cout << "PASS: WebGL2 PACK_* & PBO offset parity unit test" << std::endl;
  return 0;
}
CPP
clang++ -std=c++20 -Wall -Wextra -Werror "$TMP_CPP/webgl_pack_test.cc" -o "$TMP_CPP/webgl_pack_test"
"$TMP_CPP/webgl_pack_test"
rm -rf "$TMP_CPP"

echo "=== 3. JVM unit tests extracted directly from patches/0011, 0012, 0017, 0018, 0023 ==="
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# Apply patches 0011, 0012, 0017, 0018 in a temporary git tree so tests run against exact patched sources
WORK_SRC="$TMP_DIR/work"
mkdir -p "$WORK_SRC"
git -C "$WORK_SRC" init -q
# Extract the 3 pure-Java files by reconstructing via git apply on filtered patches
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

# Minimal Libbox test double + BrowserProfileProxyStore stub for standalone JVM testing
LIBBOX_DIR="$TMP_DIR/src/libbox"
mkdir -p "$LIBBOX_DIR"
cat > "$LIBBOX_DIR/Libbox.java" <<'JAVA'
package libbox;
public final class Libbox {
    public static String sRejectSubstring;
    public static String sLastStartedConfig;
    public static boolean sFailStartKeepRunning;
    public static int sStopCalls;
    private static boolean sRunning;
    public static void resetForTest() {
        sRejectSubstring = null;
        sLastStartedConfig = null;
        sFailStartKeepRunning = false;
        sStopCalls = 0;
        sRunning = false;
    }
    public static void checkConfig(String json) throws Exception {
        if (sRejectSubstring != null && json != null && json.contains(sRejectSubstring)) {
            throw new IllegalArgumentException("rejected by mock libbox");
        }
    }
    public static void start(String json) throws Exception {
        if (sFailStartKeepRunning) {
            throw new IllegalArgumentException("replacement rejected; previous core kept alive");
        }
        checkConfig(json);
        sLastStartedConfig = json;
        sRunning = true;
    }
    public static void stop() { sStopCalls++; sRunning = false; }
    public static boolean isRunning() { return sRunning; }
    public static String version() { return "1.12.22-mock"; }
}
JAVA
cat > "$PKG_DIR/BrowserProfileProxyStore.java" <<'JAVA'
package org.chromium.chrome.browser.profiles;
import java.util.*;
public final class BrowserProfileProxyStore {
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
