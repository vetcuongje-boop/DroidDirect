#!/usr/bin/env bash
# Build LWJGL 3.4.3 liblwjgl_vma.dylib (VMA 3.4.0, Vulkan 1.4) for iOS arm64.
# Kept separate from Scripts/build_missing_natives.sh so existing shaderc,
# spirv-cross, and mobileglues CI caches remain valid.
# License: BSD-3-Clause (LWJGL 3) / MIT (VulkanMemoryAllocator).

set -euo pipefail

OUT_DIR="${1:-$(cd "$(dirname "$0")/.." && pwd)/Native/natives}"
LWJGL_REF="${LWJGL_REF:-3.4.3}"

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
JH="${JAVA_HOME:-$(/usr/libexec/java_home 2>/dev/null || true)}"
[ -f "$JH/include/jni.h" ] || { echo "ERROR: JDK with jni.h not found (JAVA_HOME='$JH')" >&2; exit 1; }

mkdir -p "$OUT_DIR"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dd-vma.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

echo "==> Building liblwjgl_vma.dylib (LWJGL $LWJGL_REF, iOS arm64 minos 14.0)"
git clone --depth 1 --filter=blob:none --sparse --branch "$LWJGL_REF" \
  https://github.com/LWJGL/lwjgl3.git "$WORK/lwjgl3"
git -C "$WORK/lwjgl3" sparse-checkout set \
  modules/lwjgl/core/src/main/c \
  modules/lwjgl/vulkan/src/main/c \
  modules/lwjgl/vma/src

M="$WORK/lwjgl3/modules/lwjgl"
CXX="$(xcrun --sdk iphoneos --find clang++)"

mkdir -p "$WORK/obj"
for src in "$M"/vma/src/generated/c/*.cpp; do
  obj="$WORK/obj/$(basename "$src").o"
  "$CXX" -c -std=c++17 -stdlib=libc++ -O2 -fPIC -DNDEBUG \
    -DLWJGL_MACOS -DLWJGL_arm64 \
    -target arm64-apple-ios14.0 -isysroot "$SDK" \
    -Wno-everything \
    -I"$JH/include" -I"$JH/include/darwin" \
    -I"$M/core/src/main/c" -I"$M/core/src/main/c/macos" \
    -I"$M/vma/src/main/c" -I"$M/vulkan/src/main/c" \
    "$src" -o "$obj"
done

"$CXX" -dynamiclib -stdlib=libc++ \
  -target arm64-apple-ios14.0 -isysroot "$SDK" \
  -install_name "@rpath/liblwjgl_vma.dylib" \
  "$WORK"/obj/*.o -o "$OUT_DIR/liblwjgl_vma.dylib"

info="$(lipo -info "$OUT_DIR/liblwjgl_vma.dylib")"
case "$info" in *arm64*) ;; *) echo "ERROR: not arm64 ($info)" >&2; exit 1 ;; esac
plats="$(otool -l "$OUT_DIR/liblwjgl_vma.dylib" | sed -n 's/^ *platform //p' | sort -u | tr '\n' ' ')"
case "$plats" in "2 "|"IOS ") ;; *) echo "ERROR: not iOS platform ($plats)" >&2; exit 1 ;; esac

syms="$(nm -gU "$OUT_DIR/liblwjgl_vma.dylib")"
case "$syms" in
  *" _Java_org_lwjgl_util_vma_Vma_nvmaCreateAllocator"*) ;;
  *) echo "ERROR: liblwjgl_vma.dylib missing _Java_org_lwjgl_util_vma_Vma_nvmaCreateAllocator" >&2; exit 1 ;;
esac

echo "    OK: $OUT_DIR/liblwjgl_vma.dylib ($(du -h "$OUT_DIR/liblwjgl_vma.dylib" | cut -f1))"
