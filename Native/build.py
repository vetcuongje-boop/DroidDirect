#!/usr/bin/env python3
"""Build script for DroidDirect Native (iOS arm64, Luros on-device & macOS CI).

Evolved from HorizonDroid/Native/build.py (commit 029fcad).
Compiles pure Objective-C/C sources targeting arm64-apple-ios16.0 (Apple A12+),
stages pinned Java 25 / SDL3 / LWJGL 3.4.3 / MoltenVK 1.4.2 / audio / font
runtimes, merges CI-built shader libraries (libshaderc.dylib v2026.4 and
libspirv-cross.dylib), verifies Mach-O deployment targets (<= iOS 16.3), signs
all binaries with ldid (or codesign fallback), and packages a .tipa/.ipa.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import plistlib
import shutil
import stat
import struct
import subprocess
import sys
import tarfile
import urllib.request
import zipfile

NATIVE_DIR = Path(__file__).resolve().parent
REPO_ROOT = NATIVE_DIR.parent
MANIFEST_PATH = NATIVE_DIR / "runtime_manifest.json"

sys.path.insert(0, str(NATIVE_DIR))
import make_shims  # noqa: E402

FRAMEWORKS = [
    "UIKit",
    "Foundation",
    "CoreGraphics",
    "QuartzCore",
    "Security",
    "WebKit",
    "UniformTypeIdentifiers",
    "GameController",
]

FORBIDDEN_PPL_ENTITLEMENTS = (
    "dynamic-codesigning",
    "com.apple.private.cs.debugger",
    "com.apple.private.skip-library-validation",
)

CPU_TYPE_ARM64 = 0x0100000C
MH_MAGIC_64 = 0xFEEDFACF
FAT_MAGIC = 0xCAFEBABE
FAT_CIGAM = 0xBEBAFECA
FAT_MAGIC_64 = 0xCAFEBABF
FAT_CIGAM_64 = 0xBFBAFECA
LC_VERSION_MIN_IPHONEOS = 0x25
LC_BUILD_VERSION = 0x32
PLATFORM_IOS = 2


def is_ios_host() -> bool:
    return platform.machine().startswith(("iPhone", "iPad", "iPod")) or bool(os.environ.get("STUDIO_CLANG"))


def load_manifest(path: Path = MANIFEST_PATH) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_file(path: Path, expected_sha256: str | None = None, expected_size: int | None = None) -> None:
    if not path.is_file():
        raise FileNotFoundError(path)
    if expected_size is not None:
        actual_size = path.stat().st_size
        if actual_size != expected_size:
            raise ValueError(f"{path.name}: size mismatch (got {actual_size}, expected {expected_size})")
    if expected_sha256:
        actual = sha256_file(path).lower()
        if actual != expected_sha256.lower():
            raise ValueError(f"{path.name}: SHA-256 mismatch\n  got:      {actual}\n  expected: {expected_sha256}")


def download_verified(url: str, dest: Path, sha256: str | None = None, size: int | None = None, skip_download: bool = False) -> Path:
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.is_file():
        try:
            verify_file(dest, sha256, size)
            print(f"[cache] OK {dest.name}")
            return dest
        except ValueError as exc:
            if skip_download:
                raise
            print(f"[cache] Re-downloading {dest.name} ({exc})")
            dest.unlink()
    if skip_download:
        raise FileNotFoundError(f"Missing cached file {dest} and --skip-download was set")

    part = dest.with_name(dest.name + ".part")
    if part.exists():
        part.unlink()
    print(f"[fetch] {dest.name} <- {url}", flush=True)
    curl = shutil.which("curl")
    if curl:
        subprocess.run(
            [curl, "-fsSL", "--retry", "3", "--retry-delay", "2", "--connect-timeout", "20", "-o", str(part), url],
            check=True,
        )
    else:
        req = urllib.request.Request(url, headers={"User-Agent": "DroidDirect-Builder/1.5"})
        with urllib.request.urlopen(req, timeout=60) as resp, part.open("wb") as out:
            shutil.copyfileobj(resp, out, length=1 << 20)
    verify_file(part, sha256, size)
    part.replace(dest)
    print(f"[fetch] Verified {dest.name} ({dest.stat().st_size:,} bytes)")
    return dest


def _parse_macho_64_slice(data: bytes, off: int) -> dict:
    if off + 32 > len(data):
        raise ValueError("Truncated Mach-O 64 header")
    magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, _ = struct.unpack_from("<IiiIIIII", data, off)
    if magic != MH_MAGIC_64:
        raise ValueError(f"Not MH_MAGIC_64 (0x{magic:08x})")
    cmd_off = off + 32
    platform_id = None
    minos = None
    for _ in range(ncmds):
        if cmd_off + 8 > len(data):
            break
        cmd, cmdsize = struct.unpack_from("<II", data, cmd_off)
        if cmdsize < 8:
            break
        if cmd == LC_BUILD_VERSION and cmd_off + 24 <= len(data):
            platform_id, raw_min, _, _ = struct.unpack_from("<IIII", data, cmd_off + 8)
            minos = (raw_min >> 16, (raw_min >> 8) & 0xFF, raw_min & 0xFF)
        elif cmd == LC_VERSION_MIN_IPHONEOS and cmd_off + 16 <= len(data):
            raw_min, _ = struct.unpack_from("<II", data, cmd_off + 8)
            platform_id = PLATFORM_IOS
            minos = (raw_min >> 16, (raw_min >> 8) & 0xFF, raw_min & 0xFF)
        cmd_off += cmdsize
    return {"cputype": cputype, "filetype": filetype, "platform": platform_id, "minos": minos}


def inspect_macho(path: Path) -> list[dict] | None:
    """Return Mach-O slice metadata if `path` is a Mach-O binary, else None."""
    if path.is_symlink() or not path.is_file():
        return None
    try:
        with path.open("rb") as f:
            head = f.read(65536)
    except OSError:
        return None
    if len(head) < 4:
        return None
    if head[:4] == b"\x7fELF":
        raise ValueError(f"{path}: ELF binary detected (Linux/Android runtime cannot run natively on iOS)")
    le_magic, = struct.unpack_from("<I", head, 0)
    be_magic, = struct.unpack_from(">I", head, 0)
    if le_magic == MH_MAGIC_64:
        return [_parse_macho_64_slice(head, 0)]
    if be_magic in (FAT_MAGIC, FAT_MAGIC_64):
        nfat, = struct.unpack_from(">I", head, 4)
        # Java .class files share 0xCAFEBABE magic with major version >= 45 in bytes 6..7.
        if nfat == 0 or nfat >= 16:
            return None
        slices = []
        with path.open("rb") as f:
            for i in range(nfat):
                if be_magic == FAT_MAGIC:
                    cputype, _, offset, _size, _ = struct.unpack_from(">iiIII", head, 8 + i * 20)
                else:
                    cputype, _, offset, _size, _, _ = struct.unpack_from(">iiQQII", head, 8 + i * 32)
                if cputype == CPU_TYPE_ARM64:
                    f.seek(offset)
                    shead = f.read(65536)
                    slices.append(_parse_macho_64_slice(shead, 0))
        return slices
    if le_magic in (FAT_CIGAM, FAT_CIGAM_64):
        return None
    return None


def is_macho_file(path: Path) -> bool:
    if path.is_symlink() or not path.is_file():
        return False
    try:
        with path.open("rb") as f:
            raw = f.read(8)
    except OSError:
        return False
    if len(raw) < 4:
        return False
    magic, = struct.unpack_from("<I", raw, 0)
    if magic == MH_MAGIC_64:
        return True
    be_magic, = struct.unpack_from(">I", raw, 0)
    if be_magic in (FAT_MAGIC, FAT_MAGIC_64) and len(raw) >= 8:
        nfat, = struct.unpack_from(">I", raw, 4)
        return 0 < nfat < 16
    return False


def verify_macho_tree(app_dir: Path, max_ios: tuple[int, int, int] = (16, 3, 0)) -> int:
    count = 0
    errors: list[str] = []
    warnings: list[str] = []
    for p in sorted(app_dir.rglob("*")):
        if p.is_symlink() or not p.is_file():
            continue
        try:
            slices = inspect_macho(p)
        except ValueError as exc:
            errors.append(str(exc))
            continue
        if slices is None:
            continue
        count += 1
        rel = p.relative_to(app_dir).as_posix()
        arm64_slices = [s for s in slices if s["cputype"] == CPU_TYPE_ARM64]
        if not arm64_slices:
            errors.append(f"{rel}: missing arm64 slice")
            continue
        for s in arm64_slices:
            plat = s["platform"]
            if plat is not None and plat != PLATFORM_IOS:
                errors.append(f"{rel}: platform={plat} (expected iOS=2)")
            minos = s["minos"]
            if minos is not None and minos > max_ios:
                errors.append(f"{rel}: minos={'.'.join(map(str, minos))} exceeds {'.'.join(map(str, max_ios))}")
            elif minos is not None and minos > (16, 0, 0):
                warnings.append(f"{rel}: minos={'.'.join(map(str, minos))} (> 16.0, still <= 16.3)")
    for w in warnings:
        print(f"[verify] WARN: {w}")
    if errors:
        raise RuntimeError("Mach-O verification failed:\n  " + "\n  ".join(errors))
    print(f"[verify] OK — checked {count} Mach-O binaries (all arm64 iOS, minos <= {'.'.join(map(str, max_ios))})")
    return count


def check_required_symbols(dylib: Path, symbols: list[str]) -> list[str]:
    nm = shutil.which("nm") or shutil.which("llvm-nm")
    if not nm or not symbols:
        return []
    res = subprocess.run([nm, "-gU", str(dylib)], capture_output=True, text=True)
    if res.returncode != 0:
        return []
    out = res.stdout
    missing = []
    for sym in symbols:
        if f" {sym}\n" not in out and not out.endswith(f" {sym}"):
            missing.append(sym)
    return missing


def validate_entitlements_plist(data: dict, source_name: str) -> None:
    bad = [k for k in FORBIDDEN_PPL_ENTITLEMENTS if data.get(k)]
    if bad:
        raise ValueError(f"{source_name} contains PPL-forbidden entitlement(s) on A12+: {', '.join(bad)}")
    if not data.get("get-task-allow"):
        raise ValueError(f"{source_name} is missing get-task-allow=true")


def prepare_entitlements(template_path: Path, bundle_id: str, out_path: Path) -> Path:
    data = plistlib.loads(template_path.read_bytes())
    validate_entitlements_plist(data, template_path.name)
    data["application-identifier"] = bundle_id
    if "keychain-access-groups" in data:
        data["keychain-access-groups"] = [bundle_id]
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(plistlib.dumps(data, fmt=plistlib.FMT_XML, sort_keys=False))
    return out_path


def find_clang() -> Path:
    env_clang = os.environ.get("STUDIO_CLANG")
    if env_clang:
        p = Path(env_clang)
        if p.exists():
            return p
    if sys.platform == "darwin" and not is_ios_host():
        res = subprocess.run(["xcrun", "--sdk", "iphoneos", "--find", "clang"], capture_output=True, text=True)
        if res.returncode == 0 and res.stdout.strip():
            return Path(res.stdout.strip())
    for luros_root in (
        Path.home() / "Documents" / "com.fluoxetine.luros",
        Path("/var/mobile/Documents/com.fluoxetine.luros"),
    ):
        if luros_root.is_dir():
            hits = sorted(luros_root.glob("Toolchains/*/usr/bin/clang"))
            if hits:
                return hits[-1]
    found = shutil.which("clang")
    if found:
        return Path(found)
    raise FileNotFoundError("clang not found (set STUDIO_CLANG in Luros or install Xcode Command Line Tools)")


def find_ios_sdk(override: str | None = None) -> Path:
    if override:
        raw = override.removeprefix("/rootfs")
        return Path(raw)
    if os.environ.get("SDKROOT"):
        return Path(os.environ["SDKROOT"].removeprefix("/rootfs"))
    if sys.platform == "darwin" and not is_ios_host():
        res = subprocess.run(["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], capture_output=True, text=True)
        if res.returncode == 0 and res.stdout.strip():
            return Path(res.stdout.strip())
    roots = [
        Path.cwd(),
        Path.cwd().parent,
        Path.cwd().parent.parent,
        NATIVE_DIR.parent,
        NATIVE_DIR.parent.parent,
        Path.home() / "Documents" / "com.fluoxetine.luros",
        Path("/var/mobile/Documents/com.fluoxetine.luros"),
    ]
    candidates: list[Path] = []
    for r in roots:
        if r.is_dir():
            candidates.extend(r.glob("SDKs/iphoneos*.sdk"))
            candidates.extend(r.glob("SDKs/iphoneos*"))
            candidates.extend(r.glob("SDKs/iPhoneOS*.sdk"))
            candidates.extend(r.glob("SDKs/iPhoneOS*"))
    candidates = sorted({c for c in candidates if c.is_dir()})
    if not candidates:
        raise FileNotFoundError(
            "iPhoneOS SDK not found (expected ~/Documents/com.fluoxetine.luros/SDKs/ or ../../SDKs/iphoneos*.sdk in Luros, or Xcode iphoneos SDK on macOS)"
        )
    chosen = str(candidates[-1]).removeprefix("/rootfs")
    return Path(chosen)


def build_compile_env(clang: Path, sdk: Path) -> dict[str, str]:
    env = os.environ.copy()
    env["PATH"] = f"{clang.parent}:{env.get('PATH', '')}"
    env["SDKROOT"] = str(sdk)
    for var in ("CPATH", "LIBRARY_PATH", "C_INCLUDE_PATH", "CPLUS_INCLUDE_PATH", "OBJC_INCLUDE_PATH"):
        env.pop(var, None)
    if is_ios_host():
        env.pop("DEVELOPER_DIR", None)
    return env


def _safe_rel_path(member_name: str) -> Path:
    p = Path(member_name)
    if p.is_absolute() or ".." in p.parts:
        raise ValueError(f"Unsafe archive entry path: {member_name}")
    return p


def extract_zip_safe(archive: Path, dest: Path) -> None:
    dest.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(archive, "r") as zf:
        for info in zf.infolist():
            if not info.filename or info.filename.endswith("/"):
                if info.filename:
                    (dest / _safe_rel_path(info.filename)).mkdir(parents=True, exist_ok=True)
                continue
            rel = _safe_rel_path(info.filename)
            target = dest / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            mode = (info.external_attr >> 16) & 0xFFFF
            if stat.S_ISLNK(mode):
                link_target = zf.read(info).decode("utf-8")
                if os.path.isabs(link_target):
                    raise ValueError(f"Unsafe absolute symlink in archive: {info.filename} -> {link_target}")
                resolved = (target.parent / link_target).resolve()
                if not str(resolved).startswith(str(dest.resolve())):
                    raise ValueError(f"Symlink escapes extraction directory: {info.filename} -> {link_target}")
                if target.exists() or target.is_symlink():
                    target.unlink()
                os.symlink(link_target, target)
            else:
                with zf.open(info, "r") as src, target.open("wb") as out:
                    shutil.copyfileobj(src, out, length=1 << 20)
                if mode & 0o777:
                    os.chmod(target, mode & 0o777)


def extract_tar_safe(archive: Path, dest: Path) -> None:
    dest.mkdir(parents=True, exist_ok=True)
    dest_resolved = dest.resolve()
    with tarfile.open(archive, "r:*") as tf:
        for member in tf.getmembers():
            name = member.name
            while name.startswith("./"):
                name = name[2:]
            if not name or name == ".":
                continue
            rel = _safe_rel_path(name)
            target = dest / rel
            if member.isdir():
                target.mkdir(parents=True, exist_ok=True)
            elif member.issym():
                link_target = member.linkname
                if os.path.isabs(link_target):
                    raise ValueError(f"Unsafe absolute symlink in tar: {member.name} -> {link_target}")
                target.parent.mkdir(parents=True, exist_ok=True)
                resolved = (target.parent / link_target).resolve()
                if not str(resolved).startswith(str(dest_resolved)):
                    raise ValueError(f"Symlink escapes tar extraction directory: {member.name} -> {link_target}")
                if target.exists() or target.is_symlink():
                    target.unlink()
                os.symlink(link_target, target)
            elif member.isreg():
                target.parent.mkdir(parents=True, exist_ok=True)
                f = tf.extractfile(member)
                if f is None:
                    continue
                if target.exists() or target.is_symlink():
                    target.unlink()
                with f, target.open("wb") as out:
                    shutil.copyfileobj(f, out, length=1 << 20)
                if member.mode & 0o777:
                    os.chmod(target, (member.mode & 0o777) | 0o200)


def stage_jre25(jre_source: Path, dest: Path) -> None:
    if dest.exists():
        shutil.rmtree(dest)
    stage_tmp = dest.parent / ".jre25-stage"
    if stage_tmp.exists():
        shutil.rmtree(stage_tmp)

    low_name = jre_source.name.lower()
    if jre_source.is_dir():
        shutil.copytree(jre_source, stage_tmp, symlinks=True)
    elif low_name.endswith((".tar.xz", ".tar.gz", ".tgz", ".txz", ".tar", ".tar.bz2")):
        extract_tar_safe(jre_source, stage_tmp)
    else:
        extract_zip_safe(jre_source, stage_tmp)

    # GitHub Actions artifact zips (e.g. jre25-ios-aarch64.zip) often wrap one or more .tar.xz archives.
    if not list(stage_tmp.rglob("libjli.dylib")):
        nested_tars = sorted(
            p for p in stage_tmp.rglob("*")
            if p.is_file() and p.name.lower().endswith((".tar.xz", ".tar.gz", ".tgz", ".txz", ".tar"))
        )
        for nt in nested_tars:
            print(f"[stage] Unpacking nested JRE tarball {nt.name}", flush=True)
            extract_tar_safe(nt, nt.parent)
            nt.unlink()

    # Locate the directory containing lib/libjli.dylib or lib/jli/libjli.dylib
    jli_hits = list(stage_tmp.rglob("libjli.dylib"))
    if not jli_hits:
        raise FileNotFoundError(f"libjli.dylib not found inside {jre_source}")
    jli = jli_hits[0]
    if jli.parent.name == "jli" and jli.parent.parent.name == "lib":
        root = jli.parent.parent.parent
    elif jli.parent.name == "lib":
        root = jli.parent.parent
    else:
        root = jli.parent

    if root == stage_tmp:
        stage_tmp.rename(dest)
    else:
        shutil.move(str(root), str(dest))
        shutil.rmtree(stage_tmp, ignore_errors=True)

    # Ensure executable permission on java launcher if present
    java_bin = dest / "bin" / "java"
    if java_bin.is_file() and not java_bin.is_symlink():
        os.chmod(java_bin, java_bin.stat().st_mode | 0o111)
    print(f"[stage] JRE 25 ready at {dest}")


def stage_tar_member(archive: Path, member_suffix: str, dest_file: Path) -> None:
    with tarfile.open(archive, "r:*") as tf:
        for member in tf.getmembers():
            if not member.isfile():
                continue
            norm = member.name.replace("\\", "/")
            if norm.endswith(member_suffix):
                dest_file.parent.mkdir(parents=True, exist_ok=True)
                f = tf.extractfile(member)
                if f is None:
                    continue
                with f, dest_file.open("wb") as out:
                    shutil.copyfileobj(f, out, length=1 << 20)
                os.chmod(dest_file, 0o755)
                print(f"[stage] Extracted {norm} -> {dest_file.name}")
                return
    raise FileNotFoundError(f"Member ending with '{member_suffix}' not found in {archive.name}")


def set_install_name(dylib: Path, install_name: str) -> None:
    tool = shutil.which("install_name_tool")
    if not tool or not dylib.is_file() or dylib.is_symlink():
        return
    subprocess.run([tool, "-id", install_name, str(dylib)], check=False, capture_output=True)


def overlay_natives_from_dir(src_dir: Path, fw_dir: Path) -> list[str]:
    copied: list[str] = []
    if not src_dir.is_dir():
        return copied
    for p in sorted(src_dir.rglob("*.dylib")):
        if p.is_symlink() or not p.is_file():
            continue
        dst = fw_dir / p.name
        shutil.copy2(p, dst)
        os.chmod(dst, 0o755)
        set_install_name(dst, f"@rpath/{p.name}")
        copied.append(p.name)
    return copied


def overlay_natives_from_zip(archive: Path, fw_dir: Path) -> list[str]:
    copied: list[str] = []
    with zipfile.ZipFile(archive, "r") as zf:
        for info in zf.infolist():
            if info.is_dir() or not info.filename.endswith(".dylib"):
                continue
            name = Path(info.filename).name
            dst = fw_dir / name
            with zf.open(info) as src, dst.open("wb") as out:
                shutil.copyfileobj(src, out, length=1 << 20)
            os.chmod(dst, 0o755)
            set_install_name(dst, f"@rpath/{name}")
            copied.append(name)
    return copied


def stage_app_icons(app_dir: Path) -> list[str]:
    """Copy/resize Native/resources/AppIcon.png into standard iOS icon slots."""
    src = NATIVE_DIR / "resources" / "AppIcon.png"
    if not src.is_file():
        return []
    sips = shutil.which("sips")
    slots = [
        ("AppIcon60x60@2x.png", 120),
        ("AppIcon60x60@3x.png", 180),
        ("AppIcon76x76@2x.png", 152),
        ("AppIcon83.5x83.5@2x.png", 167),
        ("AppIcon1024x1024.png", 1024),
    ]
    if sips and sys.platform == "darwin" and not is_ios_host():
        names: list[str] = []
        for fname, px in slots:
            dst = app_dir / fname
            subprocess.run(
                [sips, "-z", str(px), str(px), "-s", "format", "png", str(src), "--out", str(dst)],
                check=True,
                capture_output=True,
            )
            names.append(fname)
        print(f"[stage] Generated {len(names)} resized AppIcon PNGs via sips")
        return ["AppIcon60x60", "AppIcon76x76", "AppIcon83.5x83.5", "AppIcon1024x1024"]
    shutil.copy2(src, app_dir / "AppIcon.png")
    print("[stage] Copied AppIcon.png directly (sips unavailable)")
    return ["AppIcon.png"]


def make_info_plist(manifest: dict, bundle_id: str, app_name: str, sandboxed: bool, icon_files: list[str] | None = None) -> dict:
    app = manifest["app"]
    icons = icon_files if icon_files is not None else ["AppIcon60x60", "AppIcon76x76", "AppIcon83.5x83.5"]
    plist: dict = {
        "CFBundleDevelopmentRegion": "vi",
        "CFBundleDisplayName": app_name,
        "CFBundleExecutable": app_name,
        "CFBundleIdentifier": bundle_id,
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": app_name,
        "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": app["version"],
        "CFBundleVersion": app["build"],
        "LSRequiresIPhoneOS": True,
        "MinimumOSVersion": app["min_ios"],
        "UIDeviceFamily": [1, 2],
        "UIRequiredDeviceCapabilities": ["arm64", "metal"],
        "UIRequiresFullScreen": True,
        "UIStatusBarHidden": True,
        "UIViewControllerBasedStatusBarAppearance": True,
        "CADisableMinimumFrameDurationOnPhone": True,
        "UILaunchScreen": {},
        "UIFileSharingEnabled": True,
        "LSSupportsOpeningDocumentsInPlace": True,
        "LSApplicationQueriesSchemes": ["apple-magnifier", "filza"],
        "CFBundleURLTypes": [
            {
                "CFBundleTypeRole": "Editor",
                "CFBundleURLName": bundle_id,
                "CFBundleURLSchemes": ["droiddirect"],
            }
        ],
        "CFBundleDocumentTypes": [
            {
                "CFBundleTypeName": "Minecraft Mod JAR",
                "CFBundleTypeRole": "Viewer",
                "LSHandlerRank": "Alternate",
                "LSItemContentTypes": ["com.sun.java-archive"],
            },
            {
                "CFBundleTypeName": "Minecraft Resource or Shader Pack",
                "CFBundleTypeRole": "Viewer",
                "LSHandlerRank": "Alternate",
                "LSItemContentTypes": ["public.zip-archive"],
            },
        ],
        "UISupportedInterfaceOrientations": [
            "UIInterfaceOrientationLandscapeLeft",
            "UIInterfaceOrientationLandscapeRight",
            "UIInterfaceOrientationPortrait",
        ],
        "UISupportedInterfaceOrientations~ipad": [
            "UIInterfaceOrientationLandscapeLeft",
            "UIInterfaceOrientationLandscapeRight",
            "UIInterfaceOrientationPortrait",
            "UIInterfaceOrientationPortraitUpsideDown",
        ],
        "DDDefaultMinecraftVersion": app["default_mc_version"],
        "DDPackagingMode": "sandboxed" if sandboxed else "trollstore",
        "NSAppTransportSecurity": {
            "NSAllowsArbitraryLoads": False,
            "NSAllowsLocalNetworking": True,
        },
    }
    if icons:
        icon_dict = {"CFBundlePrimaryIcon": {"CFBundleIconFiles": icons, "UIPrerenderedIcon": True}}
        plist["CFBundleIcons"] = icon_dict
        plist["CFBundleIcons~ipad"] = icon_dict
    return plist


def sign_bundle(app_dir: Path, exe_name: str, entitlements_path: Path, no_sign: bool = False) -> str:
    if no_sign:
        print("[sign] Skipped (--no-sign)")
        return "skipped"

    ldid = shutil.which("ldid") or shutil.which("ldid2")
    codesign = shutil.which("codesign")
    main_exe = app_dir / exe_name

    nested = sorted(
        p for p in app_dir.rglob("*")
        if p != main_exe and is_macho_file(p)
    )

    if ldid:
        print(f"[sign] Signing {len(nested)} nested Mach-O file(s) + main executable with {ldid}", flush=True)
        for p in nested:
            if not os.access(p, os.W_OK):
                os.chmod(p, p.stat().st_mode | 0o200)
            subprocess.run([ldid, "-S", str(p)], check=True)
        subprocess.run([ldid, f"-S{entitlements_path}", str(main_exe)], check=True)
        return "ldid"

    if codesign and sys.platform == "darwin":
        print(f"[sign] ldid not found; falling back to ad-hoc codesign ({len(nested)} nested binaries)")
        for p in nested:
            subprocess.run([codesign, "--force", "--sign", "-", "--timestamp=none", str(p)], check=True)
        subprocess.run(
            [codesign, "--force", "--sign", "-", "--timestamp=none", "--entitlements", str(entitlements_path), str(main_exe)],
            check=True,
        )
        return "codesign"

    print("[sign] WARN: neither ldid nor codesign found — archive is UNSIGNED (sign before TrollStore install)")
    return "unsigned"


def package_ipa(app_dir: Path, out_path: Path) -> None:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = out_path.with_suffix(out_path.suffix + ".tmp")
    app_parent = app_dir.parent
    with zipfile.ZipFile(tmp, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for p in sorted(app_dir.rglob("*")):
            arcname = "Payload/" + p.relative_to(app_parent).as_posix()
            st = p.lstat()
            if stat.S_ISLNK(st.st_mode):
                zi = zipfile.ZipInfo(arcname)
                zi.create_system = 3
                zi.external_attr = (stat.S_IFLNK | 0o777) << 16
                zf.writestr(zi, os.readlink(p).encode("utf-8"))
            elif stat.S_ISDIR(st.st_mode):
                zi = zipfile.ZipInfo(arcname + "/")
                zi.create_system = 3
                zi.external_attr = (stat.S_IFDIR | 0o755) << 16
                zf.writestr(zi, b"")
            else:
                zi = zipfile.ZipInfo.from_file(p, arcname)
                zi.create_system = 3
                perm = st.st_mode & 0o777
                zi.external_attr = (stat.S_IFREG | perm) << 16
                zi.compress_type = zipfile.ZIP_DEFLATED
                with p.open("rb") as src, zf.open(zi, "w") as dst:
                    shutil.copyfileobj(src, dst, length=1 << 20)
    tmp.replace(out_path)
    print(f"[pack] Wrote {out_path} ({out_path.stat().st_size / (1024 * 1024):.2f} MiB)")


def compile_app(sources: list[Path], out_exe: Path, manifest: dict, sdk_override: str | None) -> None:
    clang = find_clang()
    sdk = find_ios_sdk(sdk_override)
    env = build_compile_env(clang, sdk)
    app = manifest["app"]
    out_exe.parent.mkdir(parents=True, exist_ok=True)
    cmd = [
        str(clang),
        "-target", "arm64-apple-ios16.0",
        "-mcpu=apple-a12",
        "-O2",
        "-fobjc-arc",
        "-fblocks",
        "-Wall",
        "-Wextra",
        "-Wno-unused-parameter",
        "-Wno-deprecated-declarations",
        "-Wno-nullability-completeness",
        "-isysroot", str(sdk),
        f"-I{NATIVE_DIR / 'include'}",
        f'-DDD_APP_VERSION="{app["version"]}"',
        f'-DDD_APP_BUILD="{app["build"]}"',
        f'-DDD_DEFAULT_MC="{app["default_mc_version"]}"',
        "-Wl,-rpath,@executable_path/Frameworks",
        "-Wl,-export_dynamic",
        *[str(s) for s in sources],
        "-o", str(out_exe),
    ]
    for fw in FRAMEWORKS:
        cmd.extend(["-framework", fw])
    print(f"[cc] Compiling {len(sources)} source(s) with {clang.name} (SDK: {sdk.name})")
    subprocess.run(cmd, env=env, check=True)
    os.chmod(out_exe, 0o755)


def collect_sources(src_dir: Path | None = None) -> list[Path]:
    base = src_dir or (NATIVE_DIR / "src")
    sources = sorted(p for p in base.rglob("*") if p.suffix in (".m", ".c"))
    if not sources:
        raise FileNotFoundError(f"No .m/.c sources found in {base}")
    return sources


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    ap = argparse.ArgumentParser(description="Build DroidDirect Native for iOS arm64")
    ap.add_argument("--trollstore", action="store_true", help="Use unsandboxed TrollStore entitlements (default)")
    ap.add_argument("--sandboxed", action="store_true", help="Use sandboxed TrollStore/Dopamine entitlements")
    ap.add_argument("--ui-only", action="store_true", help="Compile app shell + shims only (skip JRE & dylibs)")
    ap.add_argument("--allow-incomplete", action="store_true", help="Do not fail if libshaderc/libspirv-cross are absent")
    ap.add_argument("--skip-download", action="store_true", help="Never access the network; require local cache")
    ap.add_argument("--jre25", type=Path, help="Path to local jre25-ios-aarch64.zip or extracted JRE directory")
    ap.add_argument("--natives-dir", type=Path, action="append", default=[], help="Directory containing extra .dylib files (e.g. libshaderc, libspirv-cross)")
    ap.add_argument("--natives-zip", type=Path, help="Path to droiddirect-natives-ios-arm64.zip")
    ap.add_argument("--sdk", type=str, help="Explicit iPhoneOS SDK path")
    ap.add_argument("--bundle-id", type=str, help="Override CFBundleIdentifier")
    ap.add_argument("--cache-dir", type=Path, default=NATIVE_DIR / ".cache", help="Download cache directory")
    ap.add_argument("--build-dir", type=Path, default=NATIVE_DIR / "build", help="Staging build directory")
    ap.add_argument("--format", choices=("tipa", "ipa"), default="tipa", help="Output archive extension")
    ap.add_argument("-o", "--out", type=Path, help="Output .tipa/.ipa path")
    ap.add_argument("--no-sign", action="store_true", help="Skip ldid/codesign signing")
    ap.add_argument("--pure-python-shims", action="store_true", help="Build DroidDirectShims.jar without javac")
    ap.add_argument("--verify-only", action="store_true", help="Verify manifest, entitlements, and source layout then exit")
    return ap.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    if args.trollstore and args.sandboxed:
        raise SystemExit("Pass only one of --trollstore or --sandboxed")
    sandboxed = bool(args.sandboxed)
    manifest = load_manifest()
    app = manifest["app"]
    app_name = app["name"]
    bundle_id = args.bundle_id or app["bundle_id"]

    ent_template = NATIVE_DIR / ("entitlements.sandboxed.xml" if sandboxed else "entitlements.trollstore.xml")
    validate_entitlements_plist(plistlib.loads(ent_template.read_bytes()), ent_template.name)
    sources = collect_sources()

    if args.verify_only:
        print(f"[verify] Manifest OK ({app_name} {app['version']}+{app['build']}, {len(sources)} sources, {ent_template.name})")
        return 0

    build_dir: Path = args.build_dir
    if build_dir.exists():
        shutil.rmtree(build_dir)
    app_dir = build_dir / f"{app_name}.app"
    fw_dir = app_dir / "Frameworks"
    app_dir.mkdir(parents=True, exist_ok=True)
    fw_dir.mkdir(parents=True, exist_ok=True)

    # 1. App icons, Info.plist & entitlements
    icon_files = stage_app_icons(app_dir)
    plist_data = make_info_plist(manifest, bundle_id, app_name, sandboxed, icon_files=icon_files)
    (app_dir / "Info.plist").write_bytes(plistlib.dumps(plist_data, fmt=plistlib.FMT_XML, sort_keys=False))
    (app_dir / "PkgInfo").write_bytes(b"APPL????")
    notice = REPO_ROOT / "NOTICE"
    if notice.is_file():
        shutil.copy2(notice, app_dir / "NOTICE.txt")
    ent_path = prepare_entitlements(ent_template, bundle_id, build_dir / "entitlements.xml")

    # 2. Java shim JAR
    shims_jar = app_dir / "DroidDirectShims.jar"
    shim_mode = make_shims.build_shims(shims_jar, force_pure_python=args.pure_python_shims)
    print(f"[stage] DroidDirectShims.jar built via {shim_mode}")

    # 3. Compile executable
    compile_app(sources, app_dir / app_name, manifest, args.sdk)

    # 4. Stage JRE 25 + native dylibs
    if not args.ui_only:
        jre_spec = manifest["jre25"]
        if args.jre25:
            jre_src = args.jre25
        else:
            jre_src = download_verified(
                jre_spec["url"],
                args.cache_dir / jre_spec["name"],
                sha256=jre_spec.get("sha256"),
                size=jre_spec.get("size"),
                skip_download=args.skip_download,
            )
        stage_jre25(jre_src, app_dir / jre_spec["dest"])

        for item in manifest["frameworks"]:
            cached = download_verified(
                item["url"],
                args.cache_dir / item["name"],
                sha256=item.get("sha256"),
                size=item.get("size"),
                skip_download=args.skip_download,
            )
            fmt = item["format"]
            if fmt == "file":
                dst = fw_dir / item["dest_file"]
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(cached, dst)
                is_exec = item.get("executable", True)
                os.chmod(dst, 0o755 if is_exec else 0o644)
                if is_exec and item.get("install_name"):
                    set_install_name(dst, item["install_name"])
            elif fmt == "zip_dylibs":
                copied = overlay_natives_from_zip(cached, fw_dir)
                missing_exp = [f for f in item.get("expected_files", []) if f not in copied]
                if missing_exp:
                    raise RuntimeError(f"{item['name']} missing expected dylibs: {', '.join(missing_exp)}")
            elif fmt == "tar_member":
                dst = fw_dir / item["dest_file"]
                stage_tar_member(cached, item["member_suffix"], dst)
                if item.get("install_name"):
                    set_install_name(dst, item["install_name"])
            else:
                raise ValueError(f"Unknown framework format: {fmt}")

        # Auto-discover extra natives directories (CI artifacts dropped in Native/natives)
        search_dirs = [NATIVE_DIR / "natives", args.cache_dir / "natives", *args.natives_dir]
        for nd in search_dirs:
            copied = overlay_natives_from_dir(nd, fw_dir)
            if copied:
                print(f"[stage] Overlaid {len(copied)} dylib(s) from {nd}: {', '.join(copied)}")
        if args.natives_zip:
            copied = overlay_natives_from_zip(args.natives_zip, fw_dir)
            print(f"[stage] Overlaid {len(copied)} dylib(s) from {args.natives_zip.name}: {', '.join(copied)}")
        else:
            default_zip = NATIVE_DIR / "droiddirect-natives-ios-arm64.zip"
            if default_zip.is_file():
                copied = overlay_natives_from_zip(default_zip, fw_dir)
                print(f"[stage] Overlaid {len(copied)} dylib(s) from {default_zip.name}")

        # Verify required CI-built shader libraries
        missing_built: list[str] = []
        for req in manifest["built_natives"]["required_vulkan"]:
            target = fw_dir / req["file"]
            if not target.is_file():
                missing_built.append(f"{req['file']} ({req['source']})")
                continue
            bad_syms = check_required_symbols(target, req.get("required_symbols", []))
            if bad_syms:
                raise RuntimeError(
                    f"{req['file']} is missing required symbol(s): {', '.join(bad_syms)}. {req.get('note', '')}"
                )
        if missing_built:
            msg = (
                "Missing CI-built iOS arm64 shader dylib(s): "
                + ", ".join(missing_built)
                + ".\nRun GitHub Actions workflow 'Build iOS' (or Scripts/build_missing_natives.sh on macOS), "
                "place droiddirect-natives-ios-arm64.zip in Native/ (or pass --natives-dir), "
                "or re-run with --allow-incomplete for shell/JRE testing."
            )
            if args.allow_incomplete:
                print(f"[stage] WARN: {msg}")
            else:
                raise SystemExit(f"ERROR: {msg}")

    # 5. Verify Mach-O compatibility
    verify_macho_tree(app_dir, max_ios=(16, 3, 0))

    # 6. Sign
    sign_bundle(app_dir, app_name, ent_path, no_sign=args.no_sign)

    # 7. Package
    suffix = "sandboxed" if sandboxed else "trollstore"
    if args.ui_only:
        suffix += "-uionly"
    out_path = args.out or (NATIVE_DIR / f"DroidDirect-Native-{app['build']}-{suffix}.{args.format}")
    package_ipa(app_dir, out_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
