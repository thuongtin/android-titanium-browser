#!/bin/bash
set -euo pipefail

# Local Linux x86-64 build script for Titanium Browser (outside GitHub Actions).
# Usage:
#   TARGET_CPU=arm64 ./build-local.sh        # default: arm64 APK for physical devices
#   TARGET_CPU=x64 ./build-local.sh          # x86_64 APK for Android emulator
#
# Optional environment variables:
#   LOCAL_TEST_JKS / STORE_TEST_JKS : base64-encoded signing config (same as build.sh)
#   CRX_TEST_PEM                    : base64-encoded PEM key to rebuild titanium.crx
#                                     with extensions/patches/*.patch applied.

source "$(dirname "$0")/common.sh"

TARGET_CPU="${TARGET_CPU:-arm64}"
case "$TARGET_CPU" in
    arm64) APK_ABI="arm64-v8a" ;;
    arm)   APK_ABI="armeabi-v7a" ;;
    x64)   APK_ABI="x86_64" ;;
    *)
        echo "Unsupported TARGET_CPU: $TARGET_CPU (expected arm64, arm, or x64)" >&2
        exit 1
        ;;
esac

if [ "$(uname -s)" != "Linux" ] || [ "$(uname -m)" != "x86_64" ]; then
    echo "Chromium Android builds require a Linux x86_64 host (detected: $(uname -s) $(uname -m))." >&2
    exit 1
fi

AVAIL_GB=$(df -BG --output=avail "$SCRIPT_DIR" | tail -n 1 | tr -dc '0-9')
if [ "${AVAIL_GB:-0}" -lt 100 ]; then
    echo "Warning: less than 100 GB free at $SCRIPT_DIR (${AVAIL_GB:-0} GB available)." >&2
fi

prepare_signing_keys() {
    mkdir -p "$SCRIPT_DIR/keys"
    if [ -n "${LOCAL_TEST_JKS:-}" ] && [ -n "${STORE_TEST_JKS:-}" ]; then
        set_keys
        return
    fi
    if [ -f "$SCRIPT_DIR/keys/test.jks" ] && [ -f "$SCRIPT_DIR/keys/local.properties" ]; then
        return
    fi
    echo "Generating local test signing keystore in $SCRIPT_DIR/keys/ (gitignored)..."
    keytool -genkeypair -v \
        -keystore "$SCRIPT_DIR/keys/test.jks" \
        -alias titanium-local \
        -keyalg RSA -keysize 2048 -validity 10000 \
        -storepass titanium-local-pass \
        -keypass titanium-local-pass \
        -dname "CN=Titanium Local,O=Titanium,C=US"
    cat > "$SCRIPT_DIR/keys/local.properties" <<'EOF'
keyAlias=titanium-local
keyPassword=titanium-local-pass
storePassword=titanium-local-pass
EOF
}

build_patched_extension_if_key_present() {
    if [ -z "${CRX_TEST_PEM:-}" ]; then
        echo "Note: CRX_TEST_PEM not set; using upstream titanium.crx fetched by gclient."
        echo "      To bundle the download-fallback extension patch, supply CRX_TEST_PEM."
        return
    fi
    if ! compgen -G "$SCRIPT_DIR/extensions/patches/*.patch" > /dev/null; then
        return
    fi
    echo "Building patched Titanium extension with supplied CRX_TEST_PEM..."
    (
        tmp_ext="$(mktemp -d)"
        trap 'rm -rf "$tmp_ext"' EXIT
        git clone --depth 1 https://github.com/jqssun/android-titanium-extension.git "$tmp_ext/ext"
        git -C "$tmp_ext/ext" am --whitespace=nowarn "$SCRIPT_DIR"/extensions/patches/*.patch
        (cd "$tmp_ext/ext" && bash ./build.sh)
        python3 "$SCRIPT_DIR/extensions/bundle.py" \
            "$SCRIPT_DIR/extensions/dist" \
            titanium \
            "file://$tmp_ext/ext/dist/titanium.crx"
    )
}

prepare_signing_keys
install_deps
sudo dpkg --add-architecture i386
sudo apt-get update
sudo apt-get install -y libgcc-s1:i386

fetch_chromium
sync_chromium
./build/install-build-deps.sh --no-prompt --android --unsupported

build_patched_extension_if_key_present
source "$SCRIPT_DIR/patch.sh"

if [ "$TARGET_CPU" = "arm64" ] && [ ! -f "$PWD/third_party/singbox/jni/arm64-v8a/libgojni.so" ]; then
    echo "Building embedded arm64 sing-box libbox..."
    LIBBOX_OUT_DIR="$PWD/third_party/singbox" "$SCRIPT_DIR/scripts/build-libbox.sh"
fi

cp "$SCRIPT_DIR/args.gn" out/Default/args.gn
sed -i "s/^target_cpu = .*/target_cpu = \"$TARGET_CPU\"/" out/Default/args.gn
gn gen out/Default

mkdir -p out/tmp out/release
autoninja -C out/Default chrome_public_apk
cp "$(find out/Default/apks -name 'Chrome*.apk' | head -n 1)" "out/tmp/$VERSION-$APK_ABI.apk"

export PATH="$PWD/third_party/jdk/current/bin:$PATH"
export ANDROID_HOME="$PWD/third_party/android_sdk/public"
sign_apk "out/tmp/$VERSION-$APK_ABI.apk" "out/release/$VERSION-$APK_ABI.apk"

echo "Built signed APK: $PWD/out/release/$VERSION-$APK_ABI.apk"
