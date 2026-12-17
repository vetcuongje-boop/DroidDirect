#!/usr/bin/env python3
"""Forwarding entry point for running Luros/CLI builds from the repository root."""

from pathlib import Path
import runpy
import sys

ROOT = Path(__file__).resolve().parent
NATIVE_BUILD = ROOT / "Native" / "build.py"
sys.argv[0] = str(NATIVE_BUILD)
runpy.run_path(str(NATIVE_BUILD), run_name="__main__")
