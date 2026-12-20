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

echo "=== 2. Shell syntax & build-local.sh RETURN-trap regression gate ==="
bash -n "$REPO_ROOT/common.sh" "$REPO_ROOT/build-local.sh" "$REPO_ROOT/scripts/build-libbox.sh" "$REPO_ROOT/tests/run-proxy-tests.sh"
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

echo "=== 2b. Patch regression assertions (Codex findings #1, #2, #3) ==="
python3 - "$REPO_ROOT" <<'PY'
from pathlib import Path
import sys
repo = Path(sys.argv[1])
p13 = (repo / "patches/0013-Apply-per-profile-proxy-prefs-leak-guards-and-HTTP-p.patch").read_text()
assert "&auth_required_callback" in p13 and "std::move(auth_required_callback)" not in p13, "Finding #1 regression"
p21 = (repo / "patches/0021-Wire-per-profile-fingerprint-registry-UA-CH-and-pref.patch").read_text()
assert "ClearPref(language::prefs::kAcceptLanguages)" not in p21, "Finding #2 regression"
p22 = (repo / "patches/0022-Apply-Blink-timezone-hardware-screen-canvas-webgl-an.patch").read_text()
assert "host_locale" in p22 and "icu::Locale::setDefault(*locale_state->host_locale" in p22, "Finding #3 regression"
print("PASS: C++ patch regression assertions (0013, 0021, 0022)")
PY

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
    private static boolean sRunning;
    public static void resetForTest() { sRejectSubstring = null; sLastStartedConfig = null; sRunning = false; }
    public static void checkConfig(String json) throws Exception {
        if (sRejectSubstring != null && json != null && json.contains(sRejectSubstring)) {
            throw new IllegalArgumentException("rejected by mock libbox");
        }
    }
    public static void start(String json) throws Exception {
        checkConfig(json);
        sLastStartedConfig = json;
        sRunning = true;
    }
    public static void stop() { sRunning = false; }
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
  "$PKG_DIR/BrowserProfileFingerprintTest.java"

"$JAVA" -cp "$TMP_DIR/classes" org.chromium.chrome.browser.profiles.BrowserProfileProxyTest
"$JAVA" -cp "$TMP_DIR/classes" org.chromium.chrome.browser.profiles.SingBoxConfigBuilderTest
"$JAVA" -cp "$TMP_DIR/classes" org.chromium.chrome.browser.profiles.BrowserProfileFingerprintTest
