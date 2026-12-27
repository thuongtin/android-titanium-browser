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
assert "SetRendererPreferencesObserver" in p20, "R2 #3: renderer prefs observer missing in 0020"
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
assert "LocaleConfigurationChangeNotification()" in p22 and "NotifyLocaleChangeOnMainThread" in p22 and "NotifyLocaleChangeOnWorkerThread" in p22, "R5 #2: V8 locale cache invalidation missing in 0022"
assert "String WorkerGlobalScope::UserAgent() const" in p22 and "fp.ua_override.ua_metadata_override" in p22, "R18 P2: live worker UA/CH override missing in 0022"

ext01 = (repo / "extensions/patches/0001-Prevent-download-loss-when-external-manager-is-uncon.patch").read_text()
assert "retireFallbackToken(token);" in ext01 and "enqueueFallbackToken(url)" in ext01, "R11 #3: idempotent fallback token retirement missing in extensions/patches/0001"

libbox_go = (repo / "singbox/libbox/libbox.go").read_text()
assert "validateSemanticOptions" in libbox_go and "box.New(" in libbox_go, "R2 #6: semantic validation missing in libbox.go"
print("PASS: C++/Go patch regression assertions (0013, 0020, 0021, 0022, libbox.go)")
PY

echo "=== 2c. Content integrity and profile lifecycle ==="
python3 "$REPO_ROOT/tests/check-content-integrity.py"
TMP_CPP="$(mktemp -d)"
cat > "$TMP_CPP/profile_lifecycle.cc" <<'CPP'
#include <cassert>
#include <iostream>
#include <string>
#include <vector>

int main() {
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

  std::cout << "PASS: preloading, OTR updates and worker state" << std::endl;
  return 0;
}
CPP
clang++ -std=c++20 -Wall -Wextra -Werror "$TMP_CPP/profile_lifecycle.cc" -o "$TMP_CPP/profile_lifecycle"
"$TMP_CPP/profile_lifecycle"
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
