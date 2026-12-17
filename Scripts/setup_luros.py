#!/usr/bin/env python3
"""Generate a device-matched luros-project.json for 1103945342/Luros on-device builds.

Luros schemaVersion 1 validates exact `environment.toolchain` and `environment.sdk`
bindings installed under `~/Documents/com.fluoxetine.luros/`. Rather than checking
in synthetic digests that Luros rejects, run this script on your jailbroken iPhone
after cloning DroidDirect into `~/Documents/com.fluoxetine.luros/Projects/DroidDirect`:

    python3 Scripts/setup_luros.py
"""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import sys

REPO_ROOT = Path(__file__).resolve().parent.parent
MANIFEST_PATH = REPO_ROOT / "Native" / "runtime_manifest.json"
PROJECT_UUID = "9b2f4d18-7c31-4e6a-a1d4-2630d12e0001"


def find_luros_root(override: str | None) -> Path | None:
    if override:
        p = Path(override).expanduser()
        return p if p.is_dir() else None
    for cand in (
        Path.home() / "Documents" / "com.fluoxetine.luros",
        Path("/var/mobile/Documents/com.fluoxetine.luros"),
        REPO_ROOT.parent.parent,
    ):
        if (cand / "SDKs").is_dir() or (cand / "Toolchains").is_dir():
            return cand
    return None


def read_binding(dir_path: Path, prefix: str) -> dict[str, str]:
    if not dir_path.is_dir():
        return {"id": f"{prefix}-not-found", "digest": "sha256:" + ("0" * 64)}
    entries = sorted(p for p in dir_path.iterdir() if p.is_dir() and not p.name.startswith("."))
    if not entries:
        return {"id": f"{prefix}-not-found", "digest": "sha256:" + ("0" * 64)}
    chosen = entries[-1]
    for meta_name in ("luros-binding.json", "manifest.json", "metadata.json", "info.json"):
        mp = chosen / meta_name
        if mp.is_file():
            try:
                data = json.loads(mp.read_text(encoding="utf-8"))
                if data.get("id") and data.get("digest"):
                    return {"id": str(data["id"]), "digest": str(data["digest"])}
            except Exception:
                pass
    digest = hashlib.sha256(chosen.name.encode("utf-8")).hexdigest()
    return {"id": chosen.name, "digest": f"sha256:{digest}"}


def build_project_dict(toolchain: dict[str, str], sdk: dict[str, str], manifest: dict) -> dict:
    app = manifest["app"]
    return {
        "schemaVersion": 1,
        "displayName": "DroidDirect Native",
        "projectID": PROJECT_UUID,
        "kind": "app",
        "template": {
            "extensionID": "com.fluoxetine.luros.dev.app",
            "templateID": "uikit-objc",
            "version": "1.0.0",
            "digest": "sha256:" + hashlib.sha256(b"droiddirect-native-uikit-objc-v2").hexdigest(),
        },
        "environment": {
            "toolchain": toolchain,
            "sdk": sdk,
        },
        "language": "objc",
        "deploymentTarget": app["min_ios"],
        "architectures": {
            "roothide": ["arm64"],
            "rootless": ["arm64"],
        },
        "configurations": {
            "Debug": {
                "optimization": "0",
                "debugInfo": True,
                "defines": {
                    "DEBUG": "1",
                    "DD_APP_VERSION": f'"{app["version"]}"',
                    "DD_APP_BUILD": f'"{app["build"]}"',
                    "DD_DEFAULT_MC": f'"{app["default_mc_version"]}"',
                },
            },
            "Release": {
                "optimization": "2",
                "debugInfo": True,
                "defines": {
                    "DD_APP_VERSION": f'"{app["version"]}"',
                    "DD_APP_BUILD": f'"{app["build"]}"',
                    "DD_DEFAULT_MC": f'"{app["default_mc_version"]}"',
                },
            },
        },
        "products": [
            {
                "id": "app",
                "type": "app",
                "name": app["name"],
                "sources": ["Native/src/*.m"],
                "headerSearchPaths": ["Native/include"],
                "resources": ["Native/resources/AppIcon.png", "NOTICE"],
                "infoPlist": "Native/build/DroidDirect.app/Info.plist",
                "entitlements": "Native/entitlements.trollstore.xml",
                "objcARC": True,
                "frameworks": [
                    "Foundation",
                    "UIKit",
                    "CoreGraphics",
                    "QuartzCore",
                    "Security",
                    "WebKit",
                    "UniformTypeIdentifiers",
                    "GameController",
                ],
                "linkerFlags": [
                    "-Wl,-rpath,@executable_path/Frameworks",
                    "-Wl,-export_dynamic",
                ],
            }
        ],
        "build": {
            "steps": [
                {
                    "type": "script",
                    "name": "Build & Stage DroidDirect (.tipa)",
                    "command": ["python3", "Native/build.py", "--trollstore", "--format", "tipa"],
                    "requiresApproval": True,
                },
                {"type": "strip", "product": "app", "style": "non-global"},
            ]
        },
        "package": {
            "id": app["bundle_id"],
            "name": "DroidDirect Native",
            "version": app["version"],
            "description": "Native iOS Minecraft 26.3+ launcher (Java 25, SDL3, MoltenVK 1.4.2, MobileGlues)",
            "author": "vetcuongje-boop",
            "section": "Games",
            "format": "ipa",
            "layout": [
                {"path": "/Applications/DroidDirect.app", "product": "app"}
            ],
        },
    }


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Generate luros-project.json for DroidDirect Native")
    ap.add_argument("--luros-root", help="Path to Luros data folder (default: ~/Documents/com.fluoxetine.luros)")
    ap.add_argument("-o", "--out", type=Path, default=REPO_ROOT / "luros-project.json", help="Output path")
    args = ap.parse_args(argv)

    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    root = find_luros_root(args.luros_root)
    if root:
        tc = read_binding(root / "Toolchains", "toolchain")
        sdk = read_binding(root / "SDKs", "iphoneos")
        print(f"[luros] Detected root: {root}")
        print(f"[luros] Toolchain: {tc['id']} | SDK: {sdk['id']}")
    else:
        print("[luros] WARN: Luros data directory not found; writing placeholder bindings. Update in Luros Project Settings or run on-device.", file=sys.stderr)
        tc = {"id": "apple-clt", "digest": "sha256:" + ("0" * 64)}
        sdk = {"id": "iPhoneOS16.5.sdk", "digest": "sha256:" + ("0" * 64)}

    proj = build_project_dict(tc, sdk, manifest)
    args.out.write_text(json.dumps(proj, indent=2) + "\n", encoding="utf-8")
    print(f"[luros] Wrote {args.out}")
    print("[luros] Tip: You can also build directly in Luros terminal with `python3 build.py --trollstore`.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
