#!/usr/bin/env python3
"""Build DroidDirectShims.jar (ca.weblite.objc & com.mojang.text2speech stubs).

Uses `javac --release 8` when a JDK is installed (e.g. macOS CI), and falls
back to a deterministic pure-Python JVM classfile (v52.0 / Java 8) emitter so
on-device builds in Luros succeed without `javac`.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import zipfile

SCRIPT_DIR = Path(__file__).resolve().parent
SHIMS_SRC_DIR = SCRIPT_DIR / "shims"
DEFAULT_OUT = SCRIPT_DIR / "DroidDirectShims.jar"

ACC_PUBLIC = 0x0001
ACC_PRIVATE = 0x0002
ACC_STATIC = 0x0008
ACC_FINAL = 0x0010
ACC_SUPER = 0x0020
ACC_VARARGS = 0x0080
ACC_INTERFACE = 0x0200
ACC_ABSTRACT = 0x0400
ACC_SYNTHETIC = 0x1000
ACC_ENUM = 0x4000

FIXED_ZIP_TIME = (2026, 1, 1, 0, 0, 0)

MANIFEST_TEXT = (
    "Manifest-Version: 1.0\r\n"
    "Implementation-Title: DroidDirectShims\r\n"
    "Implementation-Version: 1.5.0\r\n"
    "Created-By: DroidDirect make_shims.py\r\n"
    "\r\n"
)


class ClassBuilder:
    """Minimal JVM classfile writer (Java 8 / major 52, branch-free bodies)."""

    def __init__(self, access: int, this_cls: str, super_cls: str, interfaces: list[str] | None = None):
        self.access = access
        self._cp: list[bytes] = []
        self._utf8: dict[str, int] = {}
        self._cls: dict[str, int] = {}
        self._str: dict[str, int] = {}
        self._nat: dict[tuple[str, str], int] = {}
        self._ref: dict[tuple[int, str, str, str], int] = {}
        self.fields: list[tuple[int, int, int, list[bytes]]] = []
        self.methods: list[tuple[int, int, int, list[bytes]]] = []
        self.attrs: list[bytes] = []
        self.this_idx = self.cls(this_cls)
        self.super_idx = self.cls(super_cls) if super_cls else 0
        self.iface_idxs = [self.cls(i) for i in (interfaces or [])]

    def _add(self, entry: bytes) -> int:
        self._cp.append(entry)
        return len(self._cp)

    def utf8(self, s: str) -> int:
        idx = self._utf8.get(s)
        if idx is None:
            raw = s.encode("utf-8")
            idx = self._add(struct.pack(">BH", 1, len(raw)) + raw)
            self._utf8[s] = idx
        return idx

    def cls(self, name: str) -> int:
        idx = self._cls.get(name)
        if idx is None:
            idx = self._add(struct.pack(">BH", 7, self.utf8(name)))
            self._cls[name] = idx
        return idx

    def string(self, s: str) -> int:
        idx = self._str.get(s)
        if idx is None:
            idx = self._add(struct.pack(">BH", 8, self.utf8(s)))
            self._str[s] = idx
        return idx

    def nat(self, name: str, desc: str) -> int:
        key = (name, desc)
        idx = self._nat.get(key)
        if idx is None:
            idx = self._add(struct.pack(">BHH", 12, self.utf8(name), self.utf8(desc)))
            self._nat[key] = idx
        return idx

    def _member_ref(self, tag: int, owner: str, name: str, desc: str) -> int:
        key = (tag, owner, name, desc)
        idx = self._ref.get(key)
        if idx is None:
            idx = self._add(struct.pack(">BHH", tag, self.cls(owner), self.nat(name, desc)))
            self._ref[key] = idx
        return idx

    def fieldref(self, owner: str, name: str, desc: str) -> int:
        return self._member_ref(9, owner, name, desc)

    def methodref(self, owner: str, name: str, desc: str) -> int:
        return self._member_ref(10, owner, name, desc)

    def attr(self, name: str, payload: bytes) -> bytes:
        return struct.pack(">HI", self.utf8(name), len(payload)) + payload

    def add_field(self, access: int, name: str, desc: str, attrs: list[bytes] | None = None) -> None:
        self.fields.append((access, self.utf8(name), self.utf8(desc), attrs or []))

    def add_method(
        self,
        access: int,
        name: str,
        desc: str,
        code: bytes | None = None,
        max_stack: int = 0,
        max_locals: int = 0,
    ) -> None:
        attrs: list[bytes] = []
        if code is not None:
            body = struct.pack(">HHI", max_stack, max_locals, len(code)) + code + struct.pack(">HH", 0, 0)
            attrs.append(self.attr("Code", body))
        self.methods.append((access, self.utf8(name), self.utf8(desc), attrs))

    def add_inner_class(self, inner: str, outer: str, simple_name: str, access: int) -> None:
        payload = struct.pack(
            ">HHHHH",
            1,
            self.cls(inner),
            self.cls(outer),
            self.utf8(simple_name),
            access,
        )
        self.attrs.append(self.attr("InnerClasses", payload))

    def add_source_file(self, filename: str) -> None:
        self.attrs.append(self.attr("SourceFile", struct.pack(">H", self.utf8(filename))))

    def to_bytes(self) -> bytes:
        out = bytearray()
        out += struct.pack(">IHHH", 0xCAFEBABE, 0, 52, len(self._cp) + 1)
        for entry in self._cp:
            out += entry
        out += struct.pack(">HHH", self.access, self.this_idx, self.super_idx)
        out += struct.pack(">H", len(self.iface_idxs))
        for idx in self.iface_idxs:
            out += struct.pack(">H", idx)
        out += struct.pack(">H", len(self.fields))
        for access, name_i, desc_i, attrs in self.fields:
            out += struct.pack(">HHHH", access, name_i, desc_i, len(attrs))
            for a in attrs:
                out += a
        out += struct.pack(">H", len(self.methods))
        for access, name_i, desc_i, attrs in self.methods:
            out += struct.pack(">HHHH", access, name_i, desc_i, len(attrs))
            for a in attrs:
                out += a
        out += struct.pack(">H", len(self.attrs))
        for a in self.attrs:
            out += a
        return bytes(out)


def _op_u2(opcode: int, val: int) -> bytes:
    return struct.pack(">BH", opcode, val)


def _ldc(idx: int) -> bytes:
    return struct.pack(">BB", 0x12, idx) if idx <= 0xFF else struct.pack(">BH", 0x13, idx)


def _new_obj(cb: ClassBuilder, cls_name: str) -> bytes:
    return _op_u2(0xBB, cb.cls(cls_name)) + b"\x59" + _op_u2(0xB7, cb.methodref(cls_name, "<init>", "()V"))


def _build_client() -> bytes:
    me = "ca/weblite/objc/Client"
    proxy = "ca/weblite/objc/Proxy"
    cb = ClassBuilder(ACC_PUBLIC | ACC_SUPER, me, "java/lang/Object")
    cb.add_source_file("Client.java")
    cb.add_field(ACC_PRIVATE | ACC_STATIC | ACC_FINAL, "INSTANCE", f"L{me};")

    # <clinit>
    clinit = _new_obj(cb, me) + _op_u2(0xB3, cb.fieldref(me, "INSTANCE", f"L{me};")) + b"\xB1"
    cb.add_method(ACC_STATIC, "<clinit>", "()V", clinit, max_stack=2, max_locals=0)

    # <init>
    init = b"\x2A" + _op_u2(0xB7, cb.methodref("java/lang/Object", "<init>", "()V")) + b"\xB1"
    cb.add_method(ACC_PUBLIC, "<init>", "()V", init, max_stack=1, max_locals=1)

    # getInstance
    gi = _op_u2(0xB2, cb.fieldref(me, "INSTANCE", f"L{me};")) + b"\xB0"
    cb.add_method(ACC_PUBLIC | ACC_STATIC, "getInstance", f"()L{me};", gi, max_stack=1, max_locals=0)

    ret_new_proxy = _new_obj(cb, proxy) + b"\xB0"
    cb.add_method(
        ACC_PUBLIC | ACC_VARARGS,
        "sendProxy",
        f"(Ljava/lang/String;Ljava/lang/String;[Ljava/lang/Object;)L{proxy};",
        ret_new_proxy,
        max_stack=2,
        max_locals=4,
    )
    cb.add_method(
        ACC_PUBLIC | ACC_VARARGS,
        "sendProxy",
        f"(Ljava/lang/Object;Ljava/lang/String;[Ljava/lang/Object;)L{proxy};",
        ret_new_proxy,
        max_stack=2,
        max_locals=4,
    )
    get_proxy = (
        _op_u2(0xBB, cb.cls(proxy))
        + b"\x59\x1F"
        + _op_u2(0xB7, cb.methodref(proxy, "<init>", "(J)V"))
        + b"\xB0"
    )
    cb.add_method(ACC_PUBLIC, "getProxy", f"(J)L{proxy};", get_proxy, max_stack=4, max_locals=3)

    ret_null = b"\x01\xB0"
    cb.add_method(
        ACC_PUBLIC | ACC_VARARGS,
        "send",
        "(Ljava/lang/String;Ljava/lang/String;[Ljava/lang/Object;)Ljava/lang/Object;",
        ret_null,
        max_stack=1,
        max_locals=4,
    )
    cb.add_method(
        ACC_PUBLIC | ACC_VARARGS,
        "send",
        "(Ljava/lang/Object;Ljava/lang/String;[Ljava/lang/Object;)Ljava/lang/Object;",
        ret_null,
        max_stack=1,
        max_locals=4,
    )
    cb.add_method(
        ACC_PUBLIC | ACC_VARARGS,
        "send",
        "(JLjava/lang/String;[Ljava/lang/Object;)Ljava/lang/Object;",
        ret_null,
        max_stack=1,
        max_locals=5,
    )
    cb.add_method(
        ACC_PUBLIC | ACC_VARARGS,
        "sendInt",
        "(Ljava/lang/String;Ljava/lang/String;[Ljava/lang/Object;)I",
        b"\x03\xAC",
        max_stack=1,
        max_locals=4,
    )
    cb.add_method(
        ACC_PUBLIC | ACC_VARARGS,
        "sendBoolean",
        "(Ljava/lang/String;Ljava/lang/String;[Ljava/lang/Object;)Z",
        b"\x03\xAC",
        max_stack=1,
        max_locals=4,
    )
    ret_empty = _ldc(cb.string("")) + b"\xB0"
    cb.add_method(
        ACC_PUBLIC | ACC_VARARGS,
        "sendString",
        "(Ljava/lang/String;Ljava/lang/String;[Ljava/lang/Object;)Ljava/lang/String;",
        ret_empty,
        max_stack=1,
        max_locals=4,
    )
    return cb.to_bytes()


def _build_proxy() -> bytes:
    me = "ca/weblite/objc/Proxy"
    cb = ClassBuilder(ACC_PUBLIC | ACC_SUPER, me, "java/lang/Object")
    cb.add_source_file("Proxy.java")
    init0 = b"\x2A" + _op_u2(0xB7, cb.methodref("java/lang/Object", "<init>", "()V")) + b"\xB1"
    cb.add_method(ACC_PUBLIC, "<init>", "()V", init0, max_stack=1, max_locals=1)
    cb.add_method(ACC_PUBLIC, "<init>", "(J)V", init0, max_stack=1, max_locals=3)
    cb.add_method(ACC_PUBLIC, "getPeer", "()J", b"\x09\xAD", max_stack=2, max_locals=1)
    cb.add_method(
        ACC_PUBLIC | ACC_VARARGS,
        "send",
        "(Ljava/lang/String;[Ljava/lang/Object;)Ljava/lang/Object;",
        b"\x01\xB0",
        max_stack=1,
        max_locals=3,
    )
    cb.add_method(
        ACC_PUBLIC | ACC_VARARGS,
        "sendRaw",
        "(Ljava/lang/String;[Ljava/lang/Object;)Ljava/lang/Object;",
        b"\x01\xB0",
        max_stack=1,
        max_locals=3,
    )
    cb.add_method(
        ACC_PUBLIC | ACC_VARARGS,
        "sendInt",
        "(Ljava/lang/String;[Ljava/lang/Object;)I",
        b"\x03\xAC",
        max_stack=1,
        max_locals=3,
    )
    cb.add_method(
        ACC_PUBLIC | ACC_VARARGS,
        "sendBoolean",
        "(Ljava/lang/String;[Ljava/lang/Object;)Z",
        b"\x03\xAC",
        max_stack=1,
        max_locals=3,
    )
    cb.add_method(
        ACC_PUBLIC | ACC_VARARGS,
        "sendString",
        "(Ljava/lang/String;[Ljava/lang/Object;)Ljava/lang/String;",
        _ldc(cb.string("")) + b"\xB0",
        max_stack=1,
        max_locals=3,
    )
    cb.add_method(
        ACC_PUBLIC | ACC_VARARGS,
        "sendProxy",
        f"(Ljava/lang/String;[Ljava/lang/Object;)L{me};",
        b"\x2A\xB0",
        max_stack=1,
        max_locals=3,
    )
    cb.add_method(ACC_PUBLIC, "get", "(Ljava/lang/String;)Ljava/lang/Object;", b"\x01\xB0", max_stack=1, max_locals=2)
    cb.add_method(ACC_PUBLIC, "getProxy", f"(Ljava/lang/String;)L{me};", b"\x2A\xB0", max_stack=1, max_locals=2)
    cb.add_method(ACC_PUBLIC, "set", "(Ljava/lang/String;Ljava/lang/Object;)V", b"\xB1", max_stack=0, max_locals=3)
    return cb.to_bytes()


def _build_narrator() -> bytes:
    me = "com/mojang/text2speech/Narrator"
    dummy = "com/mojang/text2speech/NarratorDummy"
    inner = f"{me}$InitializeException"
    cb = ClassBuilder(ACC_PUBLIC | ACC_INTERFACE | ACC_ABSTRACT, me, "java/lang/Object")
    cb.add_source_file("Narrator.java")
    cb.add_inner_class(inner, me, "InitializeException", ACC_PUBLIC | ACC_STATIC)
    cb.add_field(ACC_PUBLIC | ACC_STATIC | ACC_FINAL, "EMPTY", f"L{me};")

    clinit = _new_obj(cb, dummy) + _op_u2(0xB3, cb.fieldref(me, "EMPTY", f"L{me};")) + b"\xB1"
    cb.add_method(ACC_STATIC, "<clinit>", "()V", clinit, max_stack=2, max_locals=0)
    cb.add_method(ACC_PUBLIC | ACC_ABSTRACT, "say", "(Ljava/lang/String;Z)V")
    cb.add_method(ACC_PUBLIC, "say", "(Ljava/lang/String;ZF)V", b"\xB1", max_stack=0, max_locals=4)
    cb.add_method(ACC_PUBLIC | ACC_ABSTRACT, "clear", "()V")
    cb.add_method(ACC_PUBLIC | ACC_ABSTRACT, "active", "()Z")
    cb.add_method(ACC_PUBLIC | ACC_ABSTRACT, "destroy", "()V")
    gn = _op_u2(0xB2, cb.fieldref(me, "EMPTY", f"L{me};")) + b"\xB0"
    cb.add_method(ACC_PUBLIC | ACC_STATIC, "getNarrator", f"()L{me};", gn, max_stack=1, max_locals=0)
    cb.add_method(ACC_PUBLIC | ACC_STATIC, "setJNAPath", "(Ljava/lang/String;)V", b"\xB1", max_stack=0, max_locals=1)
    return cb.to_bytes()


def _build_narrator_exception() -> bytes:
    outer = "com/mojang/text2speech/Narrator"
    me = f"{outer}$InitializeException"
    exc = "java/lang/Exception"
    cb = ClassBuilder(ACC_PUBLIC | ACC_SUPER, me, exc)
    cb.add_source_file("Narrator.java")
    cb.add_inner_class(me, outer, "InitializeException", ACC_PUBLIC | ACC_STATIC)
    c1 = b"\x2A\x2B" + _op_u2(0xB7, cb.methodref(exc, "<init>", "(Ljava/lang/String;)V")) + b"\xB1"
    c2 = (
        b"\x2A\x2B\x2C"
        + _op_u2(0xB7, cb.methodref(exc, "<init>", "(Ljava/lang/String;Ljava/lang/Throwable;)V"))
        + b"\xB1"
    )
    c3 = b"\x2A\x2B" + _op_u2(0xB7, cb.methodref(exc, "<init>", "(Ljava/lang/Throwable;)V")) + b"\xB1"
    cb.add_method(ACC_PUBLIC, "<init>", "(Ljava/lang/String;)V", c1, max_stack=2, max_locals=2)
    cb.add_method(ACC_PUBLIC, "<init>", "(Ljava/lang/String;Ljava/lang/Throwable;)V", c2, max_stack=3, max_locals=3)
    cb.add_method(ACC_PUBLIC, "<init>", "(Ljava/lang/Throwable;)V", c3, max_stack=2, max_locals=2)
    return cb.to_bytes()


def _build_narrator_dummy() -> bytes:
    me = "com/mojang/text2speech/NarratorDummy"
    iface = "com/mojang/text2speech/Narrator"
    cb = ClassBuilder(ACC_PUBLIC | ACC_SUPER, me, "java/lang/Object", [iface])
    cb.add_source_file("NarratorDummy.java")
    init = b"\x2A" + _op_u2(0xB7, cb.methodref("java/lang/Object", "<init>", "()V")) + b"\xB1"
    cb.add_method(ACC_PUBLIC, "<init>", "()V", init, max_stack=1, max_locals=1)
    cb.add_method(ACC_PUBLIC, "say", "(Ljava/lang/String;Z)V", b"\xB1", max_stack=0, max_locals=3)
    cb.add_method(ACC_PUBLIC, "say", "(Ljava/lang/String;ZF)V", b"\xB1", max_stack=0, max_locals=4)
    cb.add_method(ACC_PUBLIC, "clear", "()V", b"\xB1", max_stack=0, max_locals=1)
    cb.add_method(ACC_PUBLIC, "active", "()Z", b"\x03\xAC", max_stack=1, max_locals=1)
    cb.add_method(ACC_PUBLIC, "destroy", "()V", b"\xB1", max_stack=0, max_locals=1)
    return cb.to_bytes()


def _build_narrator_mac() -> bytes:
    me = "com/mojang/text2speech/NarratorMac"
    parent = "com/mojang/text2speech/NarratorDummy"
    cb = ClassBuilder(ACC_PUBLIC | ACC_SUPER, me, parent)
    cb.add_source_file("NarratorMac.java")
    init = b"\x2A" + _op_u2(0xB7, cb.methodref(parent, "<init>", "()V")) + b"\xB1"
    cb.add_method(ACC_PUBLIC, "<init>", "()V", init, max_stack=1, max_locals=1)
    return cb.to_bytes()


def _build_operating_system() -> bytes:
    me = "com/mojang/text2speech/OperatingSystem"
    arr = f"[L{me};"
    desc = f"L{me};"
    names = ["LINUX", "WINDOWS", "MAC_OS", "UNSUPPORTED"]
    cb = ClassBuilder(ACC_PUBLIC | ACC_FINAL | ACC_SUPER | ACC_ENUM, me, "java/lang/Enum")
    cb.add_source_file("OperatingSystem.java")
    for n in names:
        cb.add_field(ACC_PUBLIC | ACC_STATIC | ACC_FINAL | ACC_ENUM, n, desc)
    cb.add_field(ACC_PRIVATE | ACC_STATIC | ACC_FINAL | ACC_SYNTHETIC, "$VALUES", arr)

    init = b"\x2A\x2B\x1C" + _op_u2(0xB7, cb.methodref("java/lang/Enum", "<init>", "(Ljava/lang/String;I)V")) + b"\xB1"
    cb.add_method(ACC_PRIVATE, "<init>", "(Ljava/lang/String;I)V", init, max_stack=3, max_locals=3)

    clinit = bytearray()
    for i, n in enumerate(names):
        clinit += _op_u2(0xBB, cb.cls(me))
        clinit += b"\x59"
        clinit += _ldc(cb.string(n))
        clinit += bytes([0x03 + i])  # iconst_0..iconst_3
        clinit += _op_u2(0xB7, cb.methodref(me, "<init>", "(Ljava/lang/String;I)V"))
        clinit += _op_u2(0xB3, cb.fieldref(me, n, desc))
    clinit += b"\x07"  # iconst_4
    clinit += _op_u2(0xBD, cb.cls(me))
    for i, n in enumerate(names):
        clinit += b"\x59" + bytes([0x03 + i]) + _op_u2(0xB2, cb.fieldref(me, n, desc)) + b"\x53"
    clinit += _op_u2(0xB3, cb.fieldref(me, "$VALUES", arr))
    clinit += b"\xB1"
    cb.add_method(ACC_STATIC, "<clinit>", "()V", bytes(clinit), max_stack=4, max_locals=0)

    vals = (
        _op_u2(0xB2, cb.fieldref(me, "$VALUES", arr))
        + _op_u2(0xB6, cb.methodref(arr, "clone", "()Ljava/lang/Object;"))
        + _op_u2(0xC0, cb.cls(arr))
        + b"\xB0"
    )
    cb.add_method(ACC_PUBLIC | ACC_STATIC, "values", f"(){arr}", vals, max_stack=1, max_locals=0)

    vof = (
        _ldc(cb.cls(me))
        + b"\x2A"
        + _op_u2(
            0xB8,
            cb.methodref("java/lang/Enum", "valueOf", "(Ljava/lang/Class;Ljava/lang/String;)Ljava/lang/Enum;"),
        )
        + _op_u2(0xC0, cb.cls(me))
        + b"\xB0"
    )
    cb.add_method(ACC_PUBLIC | ACC_STATIC, "valueOf", f"(Ljava/lang/String;){desc}", vof, max_stack=2, max_locals=1)

    # Branch-free on-device fallback: iOS OpenJDK always reports os.name = "Mac OS X".
    get_os = _op_u2(0xB2, cb.fieldref(me, "MAC_OS", desc)) + b"\xB0"
    cb.add_method(ACC_PUBLIC | ACC_STATIC, "get", f"(){desc}", get_os, max_stack=1, max_locals=0)
    return cb.to_bytes()


def generate_pure_python_classes() -> dict[str, bytes]:
    return {
        "ca/weblite/objc/Client.class": _build_client(),
        "ca/weblite/objc/Proxy.class": _build_proxy(),
        "com/mojang/text2speech/Narrator.class": _build_narrator(),
        "com/mojang/text2speech/Narrator$InitializeException.class": _build_narrator_exception(),
        "com/mojang/text2speech/NarratorDummy.class": _build_narrator_dummy(),
        "com/mojang/text2speech/NarratorMac.class": _build_narrator_mac(),
        "com/mojang/text2speech/OperatingSystem.class": _build_operating_system(),
    }


def _write_jar(out_path: Path, entries: dict[str, bytes]) -> None:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = out_path.with_suffix(out_path.suffix + ".tmp")
    with zipfile.ZipFile(tmp, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        zi = zipfile.ZipInfo("META-INF/MANIFEST.MF", FIXED_ZIP_TIME)
        zf.writestr(zi, MANIFEST_TEXT.encode("utf-8"))
        for rel in sorted(entries):
            ci = zipfile.ZipInfo(rel, FIXED_ZIP_TIME)
            zf.writestr(ci, entries[rel])
    tmp.replace(out_path)


def build_shims(out_path: Path, force_pure_python: bool = False, src_dir: Path = SHIMS_SRC_DIR) -> str:
    javac = None if force_pure_python else shutil.which("javac")
    if javac:
        sources = sorted(src_dir.rglob("*.java"))
        if not sources:
            raise FileNotFoundError(f"No .java sources found under {src_dir}")
        with tempfile.TemporaryDirectory(prefix="dd-shims-") as td:
            cmd = [javac, "--release", "8", "-encoding", "UTF-8", "-d", td, *[str(s) for s in sources]]
            res = subprocess.run(cmd, capture_output=True, text=True)
            if res.returncode != 0:
                cmd_fb = [javac, "-source", "8", "-target", "8", "-encoding", "UTF-8", "-d", td, *[str(s) for s in sources]]
                res2 = subprocess.run(cmd_fb, capture_output=True, text=True)
                if res2.returncode != 0:
                    raise RuntimeError(f"javac failed:\n{res.stderr}\n{res2.stderr}")
            classes = {
                p.relative_to(td).as_posix(): p.read_bytes()
                for p in Path(td).rglob("*.class")
            }
            _write_jar(out_path, classes)
            return f"javac ({len(classes)} classes)"

    classes = generate_pure_python_classes()
    _write_jar(out_path, classes)
    return f"pure-python ({len(classes)} classes)"


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Build DroidDirectShims.jar")
    ap.add_argument("-o", "--out", type=Path, default=DEFAULT_OUT, help="Output JAR path")
    ap.add_argument("--pure-python", action="store_true", help="Force built-in classfile emitter (skip javac)")
    args = ap.parse_args(argv)
    mode = build_shims(args.out, force_pure_python=args.pure_python)
    print(f"[shims] Built {args.out} via {mode} ({args.out.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
