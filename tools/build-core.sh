#!/usr/bin/env bash
# 构建 TierPulse 的 Rust 控制面（tierpulse_core）并放入 Flutter 工程的 jniLibs。
# 用法: tools/build-core.sh [abi]      abi 默认 arm64-v8a（当前仅支持 arm64-v8a / armeabi-v7a）
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ABI="${1:-arm64-v8a}"
export PATH="$HOME/.cargo/bin:$PATH"

case "$ABI" in
  arm64-v8a)   TARGET="aarch64-linux-android";  CLANG="aarch64-linux-android";  ABI_TRIPLE="aarch64-linux-android24" ;;
  armeabi-v7a) TARGET="armv7-linux-androideabi"; CLANG="armv7a-linux-androideabi"; ABI_TRIPLE="armv7a-linux-androideabi24" ;;
  *) echo "不支持的 ABI: $ABI"; exit 2 ;;
esac

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/toolchain/android/sdk}}"
NDK="$(ls -d "$SDK"/ndk/* 2>/dev/null | sort -V | tail -1)"
if [ -z "${NDK:-}" ] || [ ! -d "$NDK" ]; then echo "未找到 Android NDK（ANDROID_HOME=$SDK）"; exit 1; fi
TC="$NDK/toolchains/llvm/prebuilt/linux-x86_64"
export "CC_${TARGET//-/_}=$TC/bin/${ABI_TRIPLE}-clang"
export "CXX_${TARGET//-/_}=$TC/bin/${ABI_TRIPLE}-clang++"
export "AR_${TARGET//-/_}=$TC/bin/llvm-ar"
LINK_ENV="CARGO_TARGET_${TARGET//-/_}_LINKER"
LINK_ENV="${LINK_ENV^^}"
export "$LINK_ENV=$TC/bin/${ABI_TRIPLE}-clang"

cd "$ROOT/core"
cargo test
cargo build --release --target "$TARGET"
OUT="$ROOT/app/android/app/src/main/jniLibs/$ABI"
mkdir -p "$OUT"
cp "target/$TARGET/release/libtierpulse_core.so" "$OUT/libtierpulse_core.so"
echo "已生成: $OUT/libtierpulse_core.so"
