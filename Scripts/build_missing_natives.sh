#!/usr/bin/env bash
# Build iOS arm64 (minos 14.0) native dylibs required by Minecraft 26.3 that
# do not ship as standalone pinned releases upstream:
#   - libshaderc.dylib     (google/shaderc v2026.4; exposes shaderc_compile_options_set_max_id_bound)
#   - libspirv-cross.dylib (KhronosGroup/SPIRV-Cross spirv-cross-c-shared)
#
# Run on macOS with Xcode, cmake, ninja, git, and python3 installed.
# Usage: Scripts/build_missing_natives.sh [output_dir]

set -euo pipefail

OUT_DIR="${1:-$(cd "$(dirname "$0")/.." && pwd)/Native/natives}"
SHADERC_REF="${SHADERC_REF:-v2026.4}"
SPVC_REF="${SPVC_REF:-main}"
JOBS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"

for tool in cmake ninja git python3 lipo otool nm install_name_tool; do
  command -v "$tool" >/dev/null 2>&1 || { echo "Missing required tool: $tool" >&2; exit 1; }
done

mkdir -p "$OUT_DIR"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dd-natives.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

verify_ios_arm64() {
  local lib="$1"
  local info plats
  info="$(lipo -info "$lib")"
  case "$info" in *arm64*) ;; *) echo "ERROR: $lib is not arm64 ($info)" >&2; exit 1 ;; esac
  plats="$(otool -l "$lib" | sed -n 's/^ *platform //p' | sort -u | tr '\n' ' ')"
  case "$plats" in "2 "|"IOS ") ;; *) echo "ERROR: $lib is not iOS platform ($plats)" >&2; exit 1 ;; esac
}

build_shaderc() {
  echo "==> Building libshaderc.dylib ($SHADERC_REF, iOS arm64 minos 14.0)"
  git clone --depth 1 --branch "$SHADERC_REF" https://github.com/google/shaderc.git "$WORK/shaderc"
  python3 "$WORK/shaderc/utils/git-sync-deps"

  cmake -S "$WORK/shaderc" -B "$WORK/shaderc-build" -G Ninja \
    -DCMAKE_SYSTEM_NAME=iOS \
    -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
    -DCMAKE_BUILD_TYPE=Release \
    -DSHADERC_SKIP_TESTS=ON \
    -DSHADERC_SKIP_EXAMPLES=ON \
    -DSHADERC_SKIP_COPYRIGHT_CHECK=ON \
    -DSHADERC_ENABLE_WERROR_COMPILE=OFF \
    -DBUILD_SHARED_LIBS=OFF \
    -DSPIRV_SKIP_EXECUTABLES=ON \
    -DSPIRV_SKIP_TESTS=ON \
    -DENABLE_GLSLANG_BINARIES=OFF

  cmake --build "$WORK/shaderc-build" --target shaderc_shared -j"$JOBS"

  local lib syms sym
  lib="$(find "$WORK/shaderc-build" -name 'libshaderc_shared*.dylib' -type f | head -n 1)"
  [ -n "$lib" ] || { echo "ERROR: libshaderc_shared dylib not produced" >&2; exit 1; }
  verify_ios_arm64 "$lib"

  syms="$(nm -gU "$lib")"
  for sym in _shaderc_compiler_initialize _shaderc_compile_options_initialize \
             _shaderc_compile_options_set_max_id_bound _shaderc_compile_into_spv \
             _shaderc_result_get_bytes; do
    case "$syms" in
      *" $sym"*) ;;
      *) echo "ERROR: libshaderc missing required symbol $sym" >&2; exit 1 ;;
    esac
  done

  cp "$lib" "$OUT_DIR/libshaderc.dylib"
  install_name_tool -id "@rpath/libshaderc.dylib" "$OUT_DIR/libshaderc.dylib"
  echo "    OK: $OUT_DIR/libshaderc.dylib ($(du -h "$OUT_DIR/libshaderc.dylib" | cut -f1))"
}

build_spirv_cross() {
  echo "==> Building libspirv-cross.dylib ($SPVC_REF, iOS arm64 minos 14.0)"
  git clone --depth 1 --branch "$SPVC_REF" https://github.com/KhronosGroup/SPIRV-Cross.git "$WORK/spvc"

  cmake -S "$WORK/spvc" -B "$WORK/spvc-build" -G Ninja \
    -DCMAKE_SYSTEM_NAME=iOS \
    -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
    -DCMAKE_BUILD_TYPE=Release \
    -DSPIRV_CROSS_SHARED=ON \
    -DSPIRV_CROSS_STATIC=OFF \
    -DSPIRV_CROSS_CLI=OFF \
    -DSPIRV_CROSS_ENABLE_TESTS=OFF \
    -DBUILD_SHARED_LIBS=OFF

  cmake --build "$WORK/spvc-build" --target spirv-cross-c-shared -j"$JOBS"

  local lib syms sym
  lib="$(find "$WORK/spvc-build" -name 'libspirv-cross-c-shared*.dylib' -type f | head -n 1)"
  [ -n "$lib" ] || { echo "ERROR: libspirv-cross-c-shared dylib not produced" >&2; exit 1; }
  verify_ios_arm64 "$lib"

  syms="$(nm -gU "$lib")"
  for sym in _spvc_context_create _spvc_context_parse_spirv; do
    case "$syms" in
      *" $sym"*) ;;
      *) echo "ERROR: libspirv-cross missing required symbol $sym" >&2; exit 1 ;;
    esac
  done

  cp "$lib" "$OUT_DIR/libspirv-cross.dylib"
  install_name_tool -id "@rpath/libspirv-cross.dylib" "$OUT_DIR/libspirv-cross.dylib"
  echo "    OK: $OUT_DIR/libspirv-cross.dylib ($(du -h "$OUT_DIR/libspirv-cross.dylib" | cut -f1))"
}

build_shaderc
build_spirv_cross
ls -lh "$OUT_DIR"
