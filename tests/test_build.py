#!/usr/bin/env python3
"""Unit tests for DroidDirect Native build scripts, shims, manifest, and source hygiene."""

from __future__ import annotations

import json
import os
from pathlib import Path
import plistlib
import re
import stat
import struct
import sys
import tempfile
import unittest
import zipfile

REPO_ROOT = Path(__file__).resolve().parent.parent
NATIVE_DIR = REPO_ROOT / "Native"
sys.path.insert(0, str(NATIVE_DIR))

import build as dd_build  # noqa: E402
import make_shims  # noqa: E402


def _make_macho_64(cputype: int = dd_build.CPU_TYPE_ARM64, platform_id: int = 2, minos: tuple[int, int, int] = (14, 0, 0)) -> bytes:
    raw_min = (minos[0] << 16) | (minos[1] << 8) | minos[2]
    lc = struct.pack("<IIIIII", dd_build.LC_BUILD_VERSION, 24, platform_id, raw_min, raw_min, 0)
    hdr = struct.pack("<IiiIIIII", dd_build.MH_MAGIC_64, cputype, 0, 6, 1, len(lc), 0, 0)
    return hdr + lc


def _parse_classfile(data: bytes) -> dict:
    """Strictly parse a JVM classfile to verify structural validity and descriptors."""
    off = 0
    magic, minor, major, cp_count = struct.unpack_from(">IHHH", data, off)
    off += 10
    assert magic == 0xCAFEBABE, f"bad magic 0x{magic:x}"
    assert (major, minor) == (52, 0), f"unexpected version {major}.{minor}"
    cp: list = [None]
    i = 1
    while i < cp_count:
        tag = data[off]
        off += 1
        if tag == 1:
            ln, = struct.unpack_from(">H", data, off)
            off += 2
            cp.append(("utf8", data[off : off + ln].decode("utf-8")))
            off += ln
        elif tag in (7, 8):
            idx, = struct.unpack_from(">H", data, off)
            off += 2
            cp.append((tag, idx))
        elif tag in (9, 10, 11, 12):
            a, b = struct.unpack_from(">HH", data, off)
            off += 4
            cp.append((tag, a, b))
        else:
            raise AssertionError(f"unsupported CP tag {tag} at index {i}")
        i += 1

    def utf8(idx: int) -> str:
        kind, val = cp[idx]
        assert kind == "utf8"
        return val

    def cls_name(idx: int) -> str:
        kind, ni = cp[idx]
        assert kind == 7
        return utf8(ni)

    access, this_c, super_c, if_cnt = struct.unpack_from(">HHHH", data, off)
    off += 8
    ifaces = []
    for _ in range(if_cnt):
        ci, = struct.unpack_from(">H", data, off)
        off += 2
        ifaces.append(cls_name(ci))

    def read_members():
        nonlocal off
        cnt, = struct.unpack_from(">H", data, off)
        off += 2
        out = []
        for _ in range(cnt):
            acc, ni, di, ac = struct.unpack_from(">HHHH", data, off)
            off += 8
            attrs = {}
            for _ in range(ac):
                an, al = struct.unpack_from(">HI", data, off)
                off += 6
                attrs[utf8(an)] = data[off : off + al]
                off += al
            out.append((acc, utf8(ni), utf8(di), attrs))
        return out

    fields = read_members()
    methods = read_members()
    ac, = struct.unpack_from(">H", data, off)
    off += 2
    cattrs = {}
    for _ in range(ac):
        an, al = struct.unpack_from(">HI", data, off)
        off += 6
        cattrs[utf8(an)] = data[off : off + al]
        off += al
    assert off == len(data), f"trailing bytes: {len(data) - off}"
    return {
        "access": access,
        "this": cls_name(this_c),
        "super": cls_name(super_c),
        "interfaces": ifaces,
        "fields": fields,
        "methods": methods,
        "attrs": cattrs,
    }


class TestManifestAndEntitlements(unittest.TestCase):
    def test_manifest_schema_and_hashes(self):
        m = dd_build.load_manifest()
        self.assertEqual(m["app"]["bundle_id"], "vn.starling.droiddirect03")
        self.assertEqual(m["app"]["default_mc_version"], "26.3")
        self.assertEqual(m["app"]["min_ios"], "16.0")
        hex64 = re.compile(r"^[0-9a-f]{64}$")
        self.assertRegex(m["jre25"]["sha256"], hex64)
        ids = set()
        for fw in m["frameworks"]:
            self.assertRegex(fw["sha256"], hex64)
            self.assertNotIn(fw["id"], ids)
            ids.add(fw["id"])
        self.assertTrue({
            "sdl3", "lwjgl343", "moltenvk", "openal", "freetype", "lwjgl_vma",
            "angle_egl", "angle_egl_plist", "angle_glesv2", "angle_glesv2_plist",
        }.issubset(ids))
        req_built = {x["file"] for x in m["built_natives"]["required_vulkan"]}
        self.assertEqual(req_built, {"libshaderc.dylib", "libspirv-cross.dylib"})
        opt_built = {x["file"] for x in m["built_natives"]["optional"]}
        self.assertIn("libmobileglues.dylib", opt_built)
        self.assertIn("GameController", dd_build.FRAMEWORKS)

    def test_entitlements_ppl_safe(self):
        for fname, expect_nosandbox in [
            ("entitlements.trollstore.xml", True),
            ("entitlements.sandboxed.xml", False),
        ]:
            data = plistlib.loads((NATIVE_DIR / fname).read_bytes())
            dd_build.validate_entitlements_plist(data, fname)
            self.assertTrue(data["get-task-allow"])
            self.assertTrue(data["com.apple.developer.kernel.increased-memory-limit"])
            self.assertTrue(data["com.apple.developer.kernel.extended-virtual-addressing"])
            self.assertEqual(bool(data.get("com.apple.private.security.no-sandbox")), expect_nosandbox)
            for banned in dd_build.FORBIDDEN_PPL_ENTITLEMENTS:
                self.assertNotIn(banned, data)

    def test_prepare_entitlements_overrides_bundle_id(self):
        with tempfile.TemporaryDirectory() as td:
            out = Path(td) / "ent.xml"
            dd_build.prepare_entitlements(NATIVE_DIR / "entitlements.trollstore.xml", "com.example.test", out)
            d = plistlib.loads(out.read_bytes())
            self.assertEqual(d["application-identifier"], "com.example.test")
            self.assertEqual(d["keychain-access-groups"], ["com.example.test"])


class TestPurePythonShims(unittest.TestCase):
    def test_all_shim_classes_parse_and_match_signatures(self):
        with tempfile.TemporaryDirectory() as td:
            jar = Path(td) / "DroidDirectShims.jar"
            mode = make_shims.build_shims(jar, force_pure_python=True)
            self.assertIn("pure-python", mode)
            with zipfile.ZipFile(jar) as zf:
                names = set(zf.namelist())
                expected = {
                    "META-INF/MANIFEST.MF",
                    "ca/weblite/objc/Client.class",
                    "ca/weblite/objc/Proxy.class",
                    "com/mojang/text2speech/Narrator.class",
                    "com/mojang/text2speech/Narrator$InitializeException.class",
                    "com/mojang/text2speech/NarratorDummy.class",
                    "com/mojang/text2speech/NarratorMac.class",
                    "com/mojang/text2speech/OperatingSystem.class",
                }
                self.assertEqual(names, expected)
                parsed = {
                    n: _parse_classfile(zf.read(n))
                    for n in expected
                    if n.endswith(".class")
                }

        proxy_methods = {(n, d) for _, n, d, _ in parsed["ca/weblite/objc/Proxy.class"]["methods"]}
        self.assertIn(("sendRaw", "(Ljava/lang/String;[Ljava/lang/Object;)Ljava/lang/Object;"), proxy_methods)
        self.assertIn(("sendProxy", "(Ljava/lang/String;[Ljava/lang/Object;)Lca/weblite/objc/Proxy;"), proxy_methods)

        narr_methods = {(n, d) for _, n, d, _ in parsed["com/mojang/text2speech/Narrator.class"]["methods"]}
        self.assertIn(("say", "(Ljava/lang/String;Z)V"), narr_methods)
        self.assertIn(("say", "(Ljava/lang/String;ZF)V"), narr_methods)
        self.assertIn(("getNarrator", "()Lcom/mojang/text2speech/Narrator;"), narr_methods)
        self.assertIn("InnerClasses", parsed["com/mojang/text2speech/Narrator.class"]["attrs"])
        self.assertIn("InnerClasses", parsed["com/mojang/text2speech/Narrator$InitializeException.class"]["attrs"])

        os_fields = {n for _, n, _, _ in parsed["com/mojang/text2speech/OperatingSystem.class"]["fields"]}
        self.assertTrue({"LINUX", "WINDOWS", "MAC_OS", "UNSUPPORTED", "$VALUES"}.issubset(os_fields))


class TestMachOAndPackaging(unittest.TestCase):
    def test_macho_verify_accepts_ios_arm64_and_rejects_bad(self):
        with tempfile.TemporaryDirectory() as td:
            app = Path(td) / "DroidDirect.app"
            (app / "Frameworks").mkdir(parents=True)
            (app / "DroidDirect").write_bytes(_make_macho_64(minos=(16, 0, 0)))
            (app / "Frameworks" / "libSDL3.dylib").write_bytes(_make_macho_64(minos=(14, 0, 0)))
            (app / "Frameworks" / "libMoltenVK.dylib").write_bytes(_make_macho_64(minos=(15, 0, 0)))
            self.assertEqual(dd_build.verify_macho_tree(app, max_ios=(16, 3, 0)), 3)

            # ELF rejection
            elf = app / "Frameworks" / "libbad.so"
            elf.write_bytes(b"\x7fELF" + b"\x00" * 64)
            with self.assertRaises(RuntimeError):
                dd_build.verify_macho_tree(app)
            elf.unlink()

            # minos > 16.3 rejection
            hi = app / "Frameworks" / "libnew.dylib"
            hi.write_bytes(_make_macho_64(minos=(17, 0, 0)))
            with self.assertRaises(RuntimeError):
                dd_build.verify_macho_tree(app)
            hi.unlink()

            # macOS platform rejection
            mac = app / "Frameworks" / "libmac.dylib"
            mac.write_bytes(_make_macho_64(platform_id=1, minos=(13, 0, 0)))
            with self.assertRaises(RuntimeError):
                dd_build.verify_macho_tree(app)

    def test_extract_zip_rejects_traversal(self):
        with tempfile.TemporaryDirectory() as td:
            zpath = Path(td) / "evil.zip"
            with zipfile.ZipFile(zpath, "w") as zf:
                zf.writestr("../escape.txt", "boom")
            with self.assertRaises(ValueError):
                dd_build.extract_zip_safe(zpath, Path(td) / "out")

    def test_stage_jre25_flattens_nested_root(self):
        with tempfile.TemporaryDirectory() as td:
            zpath = Path(td) / "jre25.zip"
            with zipfile.ZipFile(zpath, "w") as zf:
                zf.writestr("jre25-ios-aarch64/lib/libjli.dylib", _make_macho_64(minos=(12, 0, 0)))
                zf.writestr("jre25-ios-aarch64/bin/java", _make_macho_64(minos=(12, 0, 0)))
                zf.writestr("jre25-ios-aarch64/release", 'JAVA_VERSION="25.0.5"\n')
            dest = Path(td) / "java-runtime"
            dd_build.stage_jre25(zpath, dest)
            self.assertTrue((dest / "lib" / "libjli.dylib").is_file())
            self.assertTrue((dest / "release").is_file())
            self.assertTrue(bool((dest / "bin" / "java").stat().st_mode & 0o111))

    def test_package_ipa_preserves_exec_and_symlinks(self):
        with tempfile.TemporaryDirectory() as td:
            app = Path(td) / "DroidDirect.app"
            (app / "Frameworks").mkdir(parents=True)
            exe = app / "DroidDirect"
            exe.write_bytes(_make_macho_64(minos=(16, 0, 0)))
            os.chmod(exe, 0o755)
            (app / "Frameworks" / "real.dylib").write_bytes(_make_macho_64(minos=(14, 0, 0)))
            os.symlink("real.dylib", app / "Frameworks" / "link.dylib")
            m = dd_build.load_manifest()
            (app / "Info.plist").write_bytes(plistlib.dumps(dd_build.make_info_plist(m, "vn.starling.droiddirect03", "DroidDirect", False)))

            out = Path(td) / "out.tipa"
            dd_build.package_ipa(app, out)
            with zipfile.ZipFile(out) as zf:
                exe_info = zf.getinfo("Payload/DroidDirect.app/DroidDirect")
                self.assertEqual((exe_info.external_attr >> 16) & 0o777, 0o755)
                link_info = zf.getinfo("Payload/DroidDirect.app/Frameworks/link.dylib")
                self.assertTrue(stat.S_ISLNK((link_info.external_attr >> 16) & 0xFFFF))
                self.assertEqual(zf.read(link_info), b"real.dylib")
                pl = plistlib.loads(zf.read("Payload/DroidDirect.app/Info.plist"))
                self.assertEqual(pl["MinimumOSVersion"], "16.0")
                self.assertIn("apple-magnifier", pl["LSApplicationQueriesSchemes"])
                self.assertEqual(pl["CFBundleURLTypes"][0]["CFBundleURLSchemes"], ["droiddirect"])
                self.assertIn("CFBundleIcons", pl)
                self.assertEqual(len(pl["CFBundleDocumentTypes"]), 2)

    def test_stage_jre25_unpacks_zip_wrapped_tar_xz(self):
        import io, tarfile
        with tempfile.TemporaryDirectory() as td:
            td_p = Path(td)
            txz = td_p / "jre25-ios-aarch64.tar.xz"
            with tarfile.open(txz, "w:xz") as tf:
                data = b"macho"
                ti = tarfile.TarInfo("jre25/lib/libjli.dylib")
                ti.size = len(data)
                ti.mode = 0o755
                tf.addfile(ti, io.BytesIO(data))
            zp = td_p / "jre25-ios-aarch64.zip"
            with zipfile.ZipFile(zp, "w") as zf:
                zf.write(txz, arcname="jre25-ios-aarch64.tar.xz")
            dest = td_p / "java-runtime"
            dd_build.stage_jre25(zp, dest)
            self.assertEqual((dest / "lib" / "libjli.dylib").read_bytes(), b"macho")
            self.assertFalse((dest / "jre25-ios-aarch64.tar.xz").exists())

    def test_app_icon_and_luros_generator(self):
        icon = NATIVE_DIR / "resources" / "AppIcon.png"
        self.assertTrue(icon.is_file())
        hdr = icon.read_bytes()[:24]
        self.assertEqual(hdr[:8], b"\x89PNG\r\n\x1a\n")
        w, h = struct.unpack(">II", hdr[16:24])
        self.assertGreaterEqual(w, 1024)
        self.assertEqual(w, h)

        sys.path.insert(0, str(REPO_ROOT / "Scripts"))
        import setup_luros  # noqa: E402
        with tempfile.TemporaryDirectory() as td:
            out = Path(td) / "luros-project.json"
            setup_luros.main(["--luros-root", td, "-o", str(out)])
            proj = json.loads(out.read_text(encoding="utf-8"))
            self.assertEqual(proj["schemaVersion"], 1)
            self.assertEqual(proj["language"], "objc")
            self.assertEqual(proj["kind"], "app")
            self.assertEqual(proj["package"]["id"], "vn.starling.droiddirect03")
            self.assertEqual(proj["deploymentTarget"], "16.0")
            self.assertTrue(any(s.get("style") == "non-global" for s in proj["build"]["steps"]))


class TestObjCSourceHygiene(unittest.TestCase):
    def test_no_private_or_broken_headers_or_flags(self):
        files = list((NATIVE_DIR / "src").rglob("*.m")) + list((NATIVE_DIR / "include").rglob("*.h"))
        self.assertGreaterEqual(len(files), 10)
        banned_includes = (
            "<mach/mach_vm.h>",
            "<sys/codesign.h>",
            "<sys/ptrace.h>",
            "<Security/SecTask.h>",
            "<sys/kern_memorystatus.h>",
        )
        token_re = re.compile(r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|//[^\n]*|/\*.*?\*/', re.S)
        for f in files:
            txt = f.read_text(encoding="utf-8")
            code = token_re.sub(lambda m: '""' if m.group(0)[0] in ('"', "'") else "", txt)
            for inc in banned_includes:
                self.assertNotIn(inc, code, f"{f.name} includes unavailable iOS SDK header {inc}")
            self.assertNotIn("resolvingSymlinksInPath", code, f"{f.name} should use DDRealPath() instead")
            self.assertEqual(code.count("{"), code.count("}"), f"{f.name} has unbalanced curly braces")
            self.assertEqual(code.count("("), code.count(")"), f"{f.name} has unbalanced parentheses")
            self.assertEqual(code.count("["), code.count("]"), f"{f.name} has unbalanced square brackets")
            # Ensure ARC-forbidden `NSString *` is not placed inside C structs.
            for m in re.finditer(r"\bstruct\b[^{;]*\{([^{}]*)\}", code):
                self.assertNotIn("NSString *", m.group(1), f"{f.name} puts NSString * inside a C struct (forbidden under ARC)")

        ui_src = (NATIVE_DIR / "src" / "dd_ui.m").read_text(encoding="utf-8")
        self.assertIn("openURL:(NSURL *)url options:", ui_src, "DDAppDelegate must implement application:openURL:options:")
        main_src = (NATIVE_DIR / "src" / "main.m").read_text(encoding="utf-8")
        self.assertIn('visibility("default")', main_src, "main() must remain exported for JLI dlsym re-entry")
        hooks_src = (NATIVE_DIR / "src" / "dd_hooks.m").read_text(encoding="utf-8")
        self.assertIn("DDStripBenignLogLines", hooks_src)
        self.assertNotIn('{ "libspirv-cross",', hooks_src, "Bare libspirv-cross rule falsely matches MC 26.3 directory dump")
        jvm_src = (NATIVE_DIR / "src" / "dd_jvm.m").read_text(encoding="utf-8")
        self.assertIn("if (hasMobileGlues)", jvm_src)


if __name__ == "__main__":
    unittest.main()
