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

echo "=== 2. Shell syntax gate (bash -n) ==="
bash -n "$REPO_ROOT/common.sh" "$REPO_ROOT/build-local.sh" "$REPO_ROOT/scripts/build-libbox.sh" "$REPO_ROOT/tests/run-proxy-tests.sh"
echo "PASS: shell scripts syntax valid"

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
    ("0018-Add-single-core-SingBoxCoreManager-and-per-profile-l.patch", ["BrowserProfileProxyConfig.java"]),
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
cp "$WORK_SRC/chrome/browser/profiles/android/java/src/org/chromium/chrome/browser/profiles/BrowserProfileFingerprintConfig.java" "$PKG_DIR/"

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
  "$PKG_DIR/BrowserProfileProxyConfig.java" \
  "$PKG_DIR/LocalSocks5AuthBridge.java" \
  "$PKG_DIR/SingBoxConfigBuilder.java" \
  "$PKG_DIR/BrowserProfileFingerprintConfig.java" \
  "$PKG_DIR/BrowserProfileProxyTest.java" \
  "$PKG_DIR/SingBoxConfigBuilderTest.java" \
  "$PKG_DIR/BrowserProfileFingerprintTest.java"

"$JAVA" -cp "$TMP_DIR/classes" org.chromium.chrome.browser.profiles.BrowserProfileProxyTest
"$JAVA" -cp "$TMP_DIR/classes" org.chromium.chrome.browser.profiles.SingBoxConfigBuilderTest
"$JAVA" -cp "$TMP_DIR/classes" org.chromium.chrome.browser.profiles.BrowserProfileFingerprintTest
