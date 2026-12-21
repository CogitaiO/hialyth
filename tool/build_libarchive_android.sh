#!/usr/bin/env bash
# Build the minimal libarchive RAR reader shipped for Android arm64-v8a.
# Usage: tool/build_libarchive_android.sh
set -euo pipefail

VERSION="${LIBARCHIVE_VERSION:-3.8.9}"
SDK_ROOT="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"
NDK_DIR="${ANDROID_NDK_HOME:-$(ls -d "$SDK_ROOT"/ndk/* 2>/dev/null | sort -V | tail -1)}"
WORK_DIR="${WORK_DIR:-/tmp/opencode/libarchive-build}"
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ -z "${NDK_DIR:-}" ]; then
  echo "Android NDK not found under $SDK_ROOT/ndk" >&2
  exit 1
fi

mkdir -p "$WORK_DIR"
cd "$WORK_DIR"
if [ ! -d "libarchive-$VERSION" ]; then
  curl -L --fail --max-time 120 -o "libarchive-$VERSION.tar.xz" \
    "https://github.com/libarchive/libarchive/releases/download/v$VERSION/libarchive-$VERSION.tar.xz"
  tar -xf "libarchive-$VERSION.tar.xz"
fi

cmake -S "libarchive-$VERSION" -B build-android-arm64 -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$NDK_DIR/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI=arm64-v8a \
  -DANDROID_PLATFORM=android-24 \
  -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=ON \
  -DENABLE_OPENSSL=OFF \
  -DENABLE_LIBB2=OFF \
  -DENABLE_LZ4=OFF \
  -DENABLE_LZMA=OFF \
  -DENABLE_ZSTD=OFF \
  -DENABLE_ZLIB=OFF \
  -DENABLE_BZip2=OFF \
  -DENABLE_LIBXML2=OFF \
  -DENABLE_EXPAT=OFF \
  -DENABLE_PCREPOSIX=OFF \
  -DENABLE_PCRE2POSIX=OFF \
  -DENABLE_TAR=OFF \
  -DENABLE_CPIO=OFF \
  -DENABLE_CAT=OFF \
  -DENABLE_TEST=OFF \
  -DENABLE_INSTALL=OFF

cmake --build build-android-arm64 -j "$(nproc)"
STRIP="$NDK_DIR/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip"
"$STRIP" --strip-unneeded build-android-arm64/libarchive/libarchive.so

mkdir -p "$REPO_ROOT/android/app/src/main/jniLibs/arm64-v8a"
cp build-android-arm64/libarchive/libarchive.so \
  "$REPO_ROOT/android/app/src/main/jniLibs/arm64-v8a/libarchive.so"
echo "Updated android/app/src/main/jniLibs/arm64-v8a/libarchive.so"
