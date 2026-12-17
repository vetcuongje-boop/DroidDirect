#!/usr/bin/env bash
# Build iOS arm64 native dylibs for DroidDirect Native (Minecraft 26.3+):
#   - libshaderc.dylib     (google/shaderc v2026.4; exposes shaderc_compile_options_set_max_id_bound)
#   - libspirv-cross.dylib (KhronosGroup/SPIRV-Cross spirv-cross-c-shared)
#   - libmobileglues.dylib (MobileGL-Dev/MobileGlues 2.0.1+; OpenGL over ANGLE Metal)
#
# Run on macOS with Xcode, cmake, ninja, git, and python3 installed.
# Usage:
#   Scripts/build_missing_natives.sh [output_dir] [--only shaderc|spirv-cross|mobileglues]

set -euo pipefail

OUT_DIR="$(cd "$(dirname "$0")/.." && pwd)/Native/natives"
ONLY=""

while [ $# -gt 0 ]; do
  case "$1" in
    --only)
      shift
      ONLY="${1:-}"
      ;;
    -h|--help)
      echo "Usage: $0 [output_dir] [--only shaderc|spirv-cross|mobileglues]"
      exit 0
      ;;
    *)
      OUT_DIR="$1"
      ;;
  esac
  shift || true
done

SHADERC_REF="${SHADERC_REF:-v2026.4}"
SPVC_REF="${SPVC_REF:-main}"
MOBILEGLUES_REF="${MOBILEGLUES_REF:-e341beb88fea57e9e4153d36efa0ba1333f77dc0}"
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

check_symbols() {
  local lib="$1"
  shift
  local syms sym
  syms="$(nm -gU "$lib")"
  for sym in "$@"; do
    case "$syms" in
      *" $sym"*) ;;
      *) echo "ERROR: $lib missing required symbol $sym" >&2; exit 1 ;;
    esac
  done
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

  local lib
  lib="$(find "$WORK/shaderc-build" -name 'libshaderc_shared*.dylib' -type f | head -n 1)"
  [ -n "$lib" ] || { echo "ERROR: libshaderc_shared dylib not produced" >&2; exit 1; }
  verify_ios_arm64 "$lib"
  check_symbols "$lib" \
    _shaderc_compiler_initialize \
    _shaderc_compile_options_initialize \
    _shaderc_compile_options_set_max_id_bound \
    _shaderc_compile_into_spv \
    _shaderc_result_get_bytes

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

  local lib
  lib="$(find "$WORK/spvc-build" -name 'libspirv-cross-c-shared*.dylib' -type f | head -n 1)"
  [ -n "$lib" ] || { echo "ERROR: libspirv-cross-c-shared dylib not produced" >&2; exit 1; }
  verify_ios_arm64 "$lib"
  check_symbols "$lib" _spvc_context_create _spvc_context_parse_spirv

  cp "$lib" "$OUT_DIR/libspirv-cross.dylib"
  install_name_tool -id "@rpath/libspirv-cross.dylib" "$OUT_DIR/libspirv-cross.dylib"
  echo "    OK: $OUT_DIR/libspirv-cross.dylib ($(du -h "$OUT_DIR/libspirv-cross.dylib" | cut -f1))"
}

build_mobileglues() {
  echo "==> Building libmobileglues.dylib (MobileGL-Dev/MobileGlues $MOBILEGLUES_REF, iOS arm64 minos 14.0)"
  # Shallow fetch of pinned MobileGlues commit + required C++ submodules (skip huge unused perfetto if not referenced).
  git init "$WORK/mg"
  git -C "$WORK/mg" remote add origin https://github.com/MobileGL-Dev/MobileGlues.git
  git -C "$WORK/mg" fetch --depth 1 origin "$MOBILEGLUES_REF"
  git -C "$WORK/mg" checkout --detach FETCH_HEAD

  git -C "$WORK/mg" submodule update --init --depth 1 \
    MobileGlues-cpp/3rdparty/xxhash \
    MobileGlues-cpp/3rdparty/glslang \
    MobileGlues-cpp/3rdparty/SPIRV-Cross \
    MobileGlues-cpp/include/ska

  local src="$WORK/mg/MobileGlues-cpp"

  # Minimal iOS ANGLE Metal ES 3.0 compatibility adjustments (LGPL-2.1-only derivative of MobileGlues).
  python3 - "$src" <<'PY'
from pathlib import Path
import sys

src = Path(sys.argv[1])

def patch_once(rel: str, old: str, new: str, required: bool = True) -> None:
    p = src / rel
    text = p.read_text(encoding="utf-8")
    if old not in text:
        if required:
            raise RuntimeError(f"Patch anchor not found in {rel}: {old[:80]!r}")
        print(f"    [skip] anchor changed in {rel}")
        return
    p.write_text(text.replace(old, new, 1), encoding="utf-8")
    print(f"    [patch] {rel}")

# 0. Guard config_refresh() against NULL config_file_path when check_path() has not run yet.
patch_once(
    "config/config.cpp",
    "    FILE* file = fopen(config_file_path, \"r\");",
    "    if (!config_file_path && !check_path()) return 0;\n    FILE* file = fopen(config_file_path, \"r\");",
)

# 1. Read MG_DIR_PATH/config.json on Apple platforms and default DSA off for ANGLE ES 3.0.
patch_once(
    "config/settings.cpp",
    """    global_settings.ext_compute_shader = false;
    global_settings.max_glsl_cache_size = 30 * 1024 * 1024;
    global_settings.angle_depth_clear_fix_mode = AngleDepthClearFixMode::Disabled;
    global_settings.ext_direct_state_access = true;
    global_settings.custom_gl_version = {0, 0, 0}; // will go default
    global_settings.fsr1_setting = FSR1_Quality_Preset::Disabled;
    global_settings.hide_mg_env_level = HideMGEnvLevel::Disabled;""",
    """    bool dd_cfg = initialized || (config_refresh() != 0);
    global_settings.ext_compute_shader = dd_cfg ? (config_get_int("enableExtComputeShader") > 0) : false;
    int dd_cache_mb = dd_cfg ? config_get_int("maxGlslCacheSize") : 64;
    if (dd_cache_mb < 0) dd_cache_mb = 64;
    global_settings.max_glsl_cache_size = static_cast<size_t>(dd_cache_mb) * 1024 * 1024;
    global_settings.angle_depth_clear_fix_mode = AngleDepthClearFixMode::Disabled;
    global_settings.ext_direct_state_access = dd_cfg ? (config_get_int("enableExtDirectStateAccess") > 0) : false;
    global_settings.custom_gl_version = {0, 0, 0}; // will go default
    global_settings.fsr1_setting = dd_cfg ? static_cast<FSR1_Quality_Preset>(config_get_int("fsr1Setting")) : FSR1_Quality_Preset::Disabled;
    global_settings.hide_mg_env_level = HideMGEnvLevel::Disabled;""",
)

# 2. Guard ES 3.2 glFramebufferTexture with ES 3.0 glFramebufferTexture2D fallback on ANGLE Metal.
patch_once(
    "gl/framebuffer.cpp",
    """    case attach_kind_t::TextureAll:
        GLES.glFramebufferTexture(target, attachment, a.texture, a.level);
        break;""",
    """    case attach_kind_t::TextureAll:
        if (GLES.glFramebufferTexture) {
            GLES.glFramebufferTexture(target, attachment, a.texture, a.level);
        } else {
            GLES.glFramebufferTexture2D(target, attachment, GL_TEXTURE_2D, a.texture, a.level);
        }
        break;""",
)
patch_once(
    "gl/framebuffer.cpp",
    """    update_attachment(target, attachment, {attach_kind_t::TextureAll, 0, texture, level, 0});
    GLES.glFramebufferTexture(target, attachment, texture, level);""",
    """    update_attachment(target, attachment, {attach_kind_t::TextureAll, 0, texture, level, 0});
    if (GLES.glFramebufferTexture) {
        GLES.glFramebufferTexture(target, attachment, texture, level);
    } else {
        GLES.glFramebufferTexture2D(target, attachment, GL_TEXTURE_2D, texture, level);
    }""",
)

# 3. Restrict emulated buffer-texture sampler slot rebinding to GL_INT_SAMPLER_2D
#    so normal GL_SAMPLER_2D block atlases and lightmaps are not clobbered on MC 26.3.
patch_once(
    "gl/drawing.cpp",
    "if (type == GL_SAMPLER_2D || type == GL_INT_SAMPLER_2D) {",
    "if (type == GL_INT_SAMPLER_2D) {",
)
PY

  cmake -S "$src" -B "$WORK/mg-build" -G Ninja \
    -DCMAKE_SYSTEM_NAME=iOS \
    -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
    -DMACOS=ON \
    -DCMAKE_BUILD_TYPE=Release

  cmake --build "$WORK/mg-build" -j"$JOBS"

  local lib
  lib="$(find "$WORK/mg-build" -name 'libmobileglues*.dylib' -type f | head -n 1)"
  [ -n "$lib" ] || { echo "ERROR: libmobileglues.dylib not produced" >&2; exit 1; }
  verify_ios_arm64 "$lib"
  check_symbols "$lib" _glGetString _eglGetDisplay

  local deps
  deps="$(otool -L "$lib")"
  case "$deps" in
    *"@rpath/libEGL.framework/libEGL"*) ;;
    *) echo "ERROR: libmobileglues does not link @rpath/libEGL.framework/libEGL:" >&2; echo "$deps" >&2; exit 1 ;;
  esac

  cp "$lib" "$OUT_DIR/libmobileglues.dylib"
  install_name_tool -id "@rpath/libmobileglues.dylib" "$OUT_DIR/libmobileglues.dylib"
  echo "    OK: $OUT_DIR/libmobileglues.dylib ($(du -h "$OUT_DIR/libmobileglues.dylib" | cut -f1))"
}

case "$ONLY" in
  "")
    build_shaderc
    build_spirv_cross
    build_mobileglues
    ;;
  shaderc) build_shaderc ;;
  spirv-cross) build_spirv_cross ;;
  mobileglues) build_mobileglues ;;
  *)
    echo "Unknown --only target: $ONLY (expected shaderc, spirv-cross, or mobileglues)" >&2
    exit 1
    ;;
esac

ls -lh "$OUT_DIR"
