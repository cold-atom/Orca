#!/usr/bin/env python3
"""Embed the locally built, pinned CPython WASI guest into an Orca companion."""

from __future__ import annotations

import argparse
from pathlib import Path
import zipfile

from build_pdf_worker import ROOT, TARGETS, build_worker, native_target

SOURCE = ROOT / "addons/orca/native/analysis"


def component(directory: Path, name: str, limit: int) -> bytes:
    file = directory / name
    if file.is_symlink() or not file.is_file() or not 0 < file.stat().st_size <= limit:
        raise ValueError(f"Missing or invalid analysis component: {name}")
    with file.open("rb") as stream:
        data = stream.read(limit + 1)
    if not 0 < len(data) <= limit:
        raise ValueError(f"Invalid size for {name}")
    return data


def build(output: Path, target: str, guest_dir: Path) -> Path:
    # Only the build's own guest artifact is trusted. The installed worker
    # never reads a separately supplied interpreter, library or configuration.
    wasm = component(guest_dir, "python.wasm", 32 << 20)
    stdlib = component(guest_dir, "python.zip", 32 << 20)
    licenses = component(guest_dir, "PYTHON-NOTICES.txt", 3 << 20)
    if not wasm.startswith(b"\0asm\x01\0\0\0") or not zipfile.is_zipfile(guest_dir / "python.zip"):
        raise ValueError("Expected CPython WebAssembly and its standard library")
    return build_worker(SOURCE, output, target, "analysis", {"python.wasm": wasm, "python.zip": stdlib},
                        [("CPython WASI and its dependencies", licenses)], 32 << 20)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--guest-dir", type=Path, default=ROOT / ".ci/analysis-guest")
    parser.add_argument("--output", type=Path, default=ROOT / ".ci/analysis-worker")
    parser.add_argument("--target", choices=TARGETS, default=native_target())
    args = parser.parse_args()
    if args.target not in TARGETS:
        parser.error("unsupported analysis worker platform")
    build(args.output, args.target, args.guest_dir)
