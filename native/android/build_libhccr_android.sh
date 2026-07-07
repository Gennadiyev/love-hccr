#!/usr/bin/env bash
# Rebuilds libhccr.so for Android arm64-v8a.
# Requires the Android NDK. Set ANDROID_NDK_HOME or ANDROID_NDK_ROOT first.
set -euo pipefail

cd "$(dirname "$0")"

ABI="arm64-v8a"
API="${API:-23}"
ORT_VERSION="${ORT_VERSION:-1.27.0}"
NDK_HOME="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"

if [ -z "$NDK_HOME" ] || [ ! -d "$NDK_HOME/toolchains/llvm/prebuilt" ]; then
    echo "Set ANDROID_NDK_HOME to your Android NDK directory." >&2
    exit 1
fi

TOOLCHAIN="$(find "$NDK_HOME/toolchains/llvm/prebuilt" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
CLANG="$TOOLCHAIN/bin/aarch64-linux-android${API}-clang"

if [ ! -x "$CLANG" ]; then
    echo "Android clang not found: $CLANG" >&2
    exit 1
fi

DEPS_DIR=".deps"
AAR="$DEPS_DIR/onnxruntime-android-${ORT_VERSION}.aar"
ORT_DIR="$DEPS_DIR/onnxruntime-android-${ORT_VERSION}"
URL="https://repo1.maven.org/maven2/com/microsoft/onnxruntime/onnxruntime-android/${ORT_VERSION}/onnxruntime-android-${ORT_VERSION}.aar"

mkdir -p "$DEPS_DIR"
if [ ! -f "$AAR" ]; then
    command -v curl >/dev/null 2>&1 || { echo "curl is required to download ONNX Runtime." >&2; exit 1; }
    curl -L "$URL" -o "$AAR"
fi

if [ ! -d "$ORT_DIR" ]; then
    command -v unzip >/dev/null 2>&1 || { echo "unzip is required to extract ONNX Runtime." >&2; exit 1; }
    rm -rf "$ORT_DIR"
    mkdir -p "$ORT_DIR"
    unzip -q "$AAR" -d "$ORT_DIR"
fi

mkdir -p "$ABI"

"$CLANG" -shared -O2 -fPIC \
    -I "$ORT_DIR/headers" \
    -L "$ORT_DIR/jni/$ABI" -lonnxruntime \
    -Wl,--no-undefined -Wl,-soname,libhccr.so \
    -o "$ABI/libhccr.so" hccr.c

cp "$ORT_DIR/jni/$ABI/libonnxruntime.so" "$ABI/libonnxruntime.so"

if [ -x "$TOOLCHAIN/bin/llvm-readelf" ]; then
    "$TOOLCHAIN/bin/llvm-readelf" -d "$ABI/libhccr.so" | grep -E "NEEDED|SONAME" || true
fi

echo "Wrote $PWD/$ABI/libhccr.so"
echo "Wrote $PWD/$ABI/libonnxruntime.so"
