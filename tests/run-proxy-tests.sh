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
done < <(find "$REPO_ROOT/patches" "$REPO_ROOT/docs" "$REPO_ROOT/tests" -type f -print0)
if [ "$FAIL" -ne 0 ]; then
  exit 1
fi
echo "PASS: all patches/docs/tests files < 800 lines"

echo "=== 2. Shell syntax gate (bash -n) ==="
bash -n "$REPO_ROOT/common.sh" "$REPO_ROOT/build-local.sh" "$REPO_ROOT/tests/run-proxy-tests.sh"
echo "PASS: shell scripts syntax valid"

echo "=== 3. JVM unit tests extracted directly from patches/0011 & 0012 ==="
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# Extract BrowserProfileProxyConfig.java and LocalSocks5AuthBridge.java directly from patches
python3 - "$REPO_ROOT" "$TMP_DIR" <<'PY'
import os, re, sys
repo, out_dir = sys.argv[1], sys.argv[2]
targets = {
    "BrowserProfileProxyConfig.java": os.path.join(repo, "patches", "0011-Add-per-profile-proxy-config-model-and-Android-Share.patch"),
    "LocalSocks5AuthBridge.java": os.path.join(repo, "patches", "0012-Add-in-process-loopback-SOCKS5-RFC-1929-auth-bridge-.patch"),
}
pkg_dir = os.path.join(out_dir, "src", "org", "chromium", "chrome", "browser", "profiles")
os.makedirs(pkg_dir, exist_ok=True)
for fname, ppath in targets.items():
    lines = open(ppath, encoding="utf-8").read().splitlines()
    collecting = False
    collected = []
    for line in lines:
        if line.startswith("+++ b/") and line.endswith("/" + fname):
            collecting = True
            continue
        if collecting and line.startswith("diff --git "):
            break
        if collecting and line.startswith("@@"):
            continue
        if collecting and line.startswith("+"):
            collected.append(line[1:])
    assert collected, f"Failed to extract {fname} from {ppath}"
    open(os.path.join(pkg_dir, fname), "w", encoding="utf-8").write("\n".join(collected) + "\n")
PY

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

cp "$REPO_ROOT/tests/proxy/BrowserProfileProxyTest.java" "$TMP_DIR/src/org/chromium/chrome/browser/profiles/"
mkdir -p "$TMP_DIR/classes"
"$JAVAC" -Xlint:all -Werror -d "$TMP_DIR/classes" \
  "$ANN_DIR/NullMarked.java" \
  "$ANN_DIR/Nullable.java" \
  "$TMP_DIR/src/org/chromium/chrome/browser/profiles/BrowserProfileProxyConfig.java" \
  "$TMP_DIR/src/org/chromium/chrome/browser/profiles/LocalSocks5AuthBridge.java" \
  "$TMP_DIR/src/org/chromium/chrome/browser/profiles/BrowserProfileProxyTest.java"

"$JAVA" -cp "$TMP_DIR/classes" org.chromium.chrome.browser.profiles.BrowserProfileProxyTest
