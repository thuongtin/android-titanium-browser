#!/bin/bash
set -euo pipefail

# Reproducible arm64 libbox builder for Titanium Browser (no TUN/gVisor/lwip).
# Source: github.com/sagernet/sing-box v1.12.22 (wrapped by singbox/libbox/libbox.go)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
LIBBOX_SRC="$REPO_ROOT/singbox/libbox"

OUT_DIR="${LIBBOX_OUT_DIR:-$REPO_ROOT/third_party/singbox}"
ANDROID_API="${ANDROID_API:-29}"
BUILD_TAGS="${LIBBOX_TAGS:-with_quic,with_utls,with_clash_api}"

resolve_sdk_dir() {
  for cand in \
    "${ANDROID_HOME:-}" \
    "$PWD/third_party/android_sdk/public" \
    "$REPO_ROOT/chromium/src/third_party/android_sdk/public"; do
    if [ -n "$cand" ] && [ -d "$cand" ]; then
      echo "$cand"
      return 0
    fi
  done
  echo "$REPO_ROOT/chromium/src/third_party/android_sdk/public"
}

resolve_jdk_dir() {
  for cand in \
    "${JAVA_HOME:-}" \
    "$PWD/third_party/jdk/current" \
    "$REPO_ROOT/chromium/src/third_party/jdk/current"; do
    if [ -n "$cand" ] && [ -d "$cand" ]; then
      echo "$cand"
      return 0
    fi
  done
  echo "$REPO_ROOT/chromium/src/third_party/jdk/current"
}

SDK_DIR="$(resolve_sdk_dir)"
JDK_DIR="$(resolve_jdk_dir)"

resolve_ndk_dir() {
  for cand in \
    "${ANDROID_NDK_HOME:-}" \
    "$PWD/third_party/android_toolchain/ndk" \
    "$REPO_ROOT/chromium/src/third_party/android_toolchain/ndk" \
    "$SDK_DIR"/ndk/* \
    "/home/ethan/titanium-build/android-ndk-r27c"; do
    if [ -n "$cand" ] && [ -x "$cand/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android${ANDROID_API}-clang" ]; then
      echo "$cand"
      return 0
    fi
  done
  echo "${ANDROID_NDK_HOME:-$PWD/third_party/android_toolchain/ndk}"
}

NDK_DIR="$(resolve_ndk_dir)"

export PATH="/usr/lib/go-1.24/bin:/usr/local/go/bin:$HOME/go/bin:$JDK_DIR/bin:$PATH"
export ANDROID_HOME="$SDK_DIR"
export ANDROID_SDK_ROOT="$SDK_DIR"
export ANDROID_NDK_HOME="$NDK_DIR"
export JAVA_HOME="$JDK_DIR"
export CGO_ENABLED=1
export CGO_LDFLAGS="-Wl,-z,max-page-size=16384"

SINGBOX_VERSION="1.12.22"

if ! command -v go >/dev/null 2>&1; then
  echo "ERROR: go not found in PATH" >&2
  exit 1
fi
if ! command -v gomobile >/dev/null 2>&1; then
  echo "Installing gomobile and gobind..."
  go install golang.org/x/mobile/cmd/gomobile@latest
  go install golang.org/x/mobile/cmd/gobind@latest
fi
if [ ! -x "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android${ANDROID_API}-clang" ]; then
  echo "ERROR: Android NDK clang not found at $ANDROID_NDK_HOME" >&2
  exit 1
fi

mkdir -p "$OUT_DIR/jni/arm64-v8a"
TMP_WORK="$(mktemp -d)"
trap 'rm -rf "$TMP_WORK"' EXIT
cp -a "$LIBBOX_SRC/." "$TMP_WORK/"

cd "$TMP_WORK"
go mod tidy
gomobile bind \
  -v \
  -target=android/arm64 \
  -androidapi="$ANDROID_API" \
  -tags="$BUILD_TAGS" \
  -trimpath \
  -ldflags="-s -w -buildid= -X github.com/sagernet/sing-box/constant.Version=${SINGBOX_VERSION}" \
  -o "$OUT_DIR/libbox.aar" \
  .

# Unpack classes.jar and arm64-v8a/libgojni.so for explicit Chromium GN packaging
rm -f "$OUT_DIR/libbox_classes.jar" "$OUT_DIR/jni/arm64-v8a/libgojni.so"
unzip -q -o "$OUT_DIR/libbox.aar" classes.jar -d "$TMP_WORK/aar"
unzip -q -o "$OUT_DIR/libbox.aar" jni/arm64-v8a/libgojni.so -d "$TMP_WORK/aar"
cp "$TMP_WORK/aar/classes.jar" "$OUT_DIR/libbox_classes.jar"
cp "$TMP_WORK/aar/jni/arm64-v8a/libgojni.so" "$OUT_DIR/jni/arm64-v8a/libgojni.so"

# Strip any remaining symbols with llvm-strip from NDK
STRIP_BIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip"
if [ -x "$STRIP_BIN" ]; then
  "$STRIP_BIN" --strip-unneeded "$OUT_DIR/jni/arm64-v8a/libgojni.so" || true
fi

echo "=== libbox arm64 artifacts ready in $OUT_DIR ==="
ls -lh "$OUT_DIR/libbox.aar" "$OUT_DIR/libbox_classes.jar" "$OUT_DIR/jni/arm64-v8a/libgojni.so"
sha256sum "$OUT_DIR/libbox.aar" "$OUT_DIR/libbox_classes.jar" "$OUT_DIR/jni/arm64-v8a/libgojni.so"
