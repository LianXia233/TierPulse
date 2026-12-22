#!/usr/bin/env bash
# 独立构建 EasyTier Android 内核（upstream easytier-android-jni，不改动其 JNI ABI）。
# 产物: build-cache/kernel/<abi>/libeasytier_android_jni.so
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ET_DIR="$ROOT/third_party/EasyTier"

NDK="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
if [[ -z "$NDK" ]]; then
  for d in "$HOME/toolchain/android/sdk/ndk"/*; do
    [[ -d "$d" ]] && NDK="$d"
  done
fi
[[ -d "$NDK" ]] || { echo "未找到 Android NDK，请设置 ANDROID_NDK_HOME" >&2; exit 1; }

HOST_TAG="linux-x86_64"
[[ "$(uname -s)" == "Darwin" ]] && HOST_TAG="darwin-x86_64"
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/$HOST_TAG"
API="${ANDROID_API:-24}"

export PATH="$HOME/.cargo/bin:$PATH"
export RUSTUP_TOOLCHAIN="${RUSTUP_TOOLCHAIN:-1.95}"
export PROTOC="${PROTOC:-$HOME/toolchain/protoc/bin/protoc}"
export PROTOC_INCLUDE="${PROTOC_INCLUDE:-$HOME/toolchain/protoc/include}"
# NDK r27 的 libclang.so 位于 musl/lib 子目录（可被宿主 dlopen 加载）
export LIBCLANG_PATH="$TOOLCHAIN/musl/lib"
export LD_LIBRARY_PATH="$TOOLCHAIN/musl/lib:${LD_LIBRARY_PATH:-}"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$ROOT/build-cache/target-kernel}"
# 低内存构建机可用 thin LTO 替代上游 full LTO，功能不受影响。
export CARGO_PROFILE_RELEASE_LTO="${CARGO_PROFILE_RELEASE_LTO:-thin}"
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS="${CARGO_PROFILE_RELEASE_CODEGEN_UNITS:-16}"
export CARGO_PROFILE_RELEASE_OPT_LEVEL="${CARGO_PROFILE_RELEASE_OPT_LEVEL:-2}"
export ZSTD_SYS_STATIC=1

TARGETS=("${@:-arm64-v8a}")
if [[ "${1:-}" == "" ]]; then TARGETS=("arm64-v8a"); fi

rust_target_for() {
  case "$1" in
    arm64-v8a) echo "aarch64-linux-android" ;;
    armeabi-v7a) echo "armv7-linux-androideabi" ;;
    x86_64) echo "x86_64-linux-android" ;;
    *) echo "不支持的 ABI: $1" >&2; exit 1 ;;
  esac
}

triple_upper() { echo "$1" | tr '[:lower:]-' '[:upper:]_'; }

build_one() {
  local abi="$1" target prefix env_name out
  target="$(rust_target_for "$abi")"
  case "$abi" in
    arm64-v8a) prefix="aarch64-linux-android" ;;
    armeabi-v7a) prefix="armv7a-linux-androideabi" ;;
    x86_64) prefix="x86_64-linux-android" ;;
  esac
  env_name="$(triple_upper "$target")"
  export "CC_${target//-/_}=$TOOLCHAIN/bin/${prefix}${API}-clang"
  export "CXX_${target//-/_}=$TOOLCHAIN/bin/${prefix}${API}-clang++"
  export "AR_${target//-/_}=$TOOLCHAIN/bin/llvm-ar"
  export "CARGO_TARGET_${env_name}_LINKER=$TOOLCHAIN/bin/${prefix}${API}-clang"
  # 通用变量 + 下划线形式目标变量一起设置：避免 CI 上加载系统 libclang 时
  # bindgen 找不到 NDK sysroot 的 stdint.h / bits 头文件。
  export BINDGEN_EXTRA_CLANG_ARGS="--sysroot=$TOOLCHAIN/sysroot"
  export "BINDGEN_EXTRA_CLANG_ARGS_${target//-/_}=--sysroot=$TOOLCHAIN/sysroot"
  # 生成一个 stdint.h 转发垫片，强制 bindgen 使用 NDK sysroot 的类型定义，
  # 避免 CI 环境里 <stdint.h> 命中宿主头文件导致 uint32_t 等类型未定义。
  local shim_dir="$CARGO_TARGET_DIR/bindgen-shim"
  mkdir -p "$shim_dir"
  printf '#pragma once\n#include "%s"\n' "$TOOLCHAIN/sysroot/usr/include/stdint.h" > "$shim_dir/stdint.h"
  export "KCP_SYS_EXTRA_HEADER_PATH=$shim_dir:$TOOLCHAIN/lib/clang/18/include:$TOOLCHAIN/sysroot/usr/include"

  echo "==> 构建 EasyTier Android 内核 [$abi / $target]"
  (
    cd "$ET_DIR"
    rustup target add "$target" >/dev/null 2>&1 || true
    cargo build -p easytier-android-jni --release --locked --target "$target"
  )
  out="$ROOT/build-cache/kernel/$abi"
  mkdir -p "$out"
  cp "$CARGO_TARGET_DIR/$target/release/libeasytier_android_jni.so" "$out/libeasytier_android_jni.so"
  "$TOOLCHAIN/bin/llvm-strip" --strip-unneeded "$out/libeasytier_android_jni.so" 2>/dev/null || true
  ls -lh "$out/libeasytier_android_jni.so"
}

for abi in "${TARGETS[@]}"; do
  build_one "$abi"
done