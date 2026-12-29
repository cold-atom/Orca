#!/usr/bin/env python3
"""Install the pinned CI Godot editor and export its path to subsequent steps."""
from __future__ import annotations

import hashlib
import os
import platform
import stat
import urllib.request
import zipfile
from pathlib import Path

VERSION = os.environ.get("ORCA_CI_GODOT_VERSION", "4.7.2")
if VERSION not in ("4.7.2", "4.8"):
    raise ValueError("Unsupported CI editor version")
ROOT = Path(__file__).resolve().parents[1]
MACOS_48 = {
    "arm64": ("macos.arm64", "dfeed8673bc0795672fd895cec7ec0b0a7fe11185b1bff75cfe9883af6f1868a"),
    "x86_64": ("macos.x86_64", "257f25b6b488a922db01ada7bb417284d77b8655cde27bb7f52a2835db39fdde"),
}


def install() -> Path:
    system = platform.system()
    suffix, executable = {
        "Linux": ("linux.x86_64", f"Godot_v{VERSION}-stable_linux.x86_64"),
        "Darwin": ("macos.universal", "Godot.app/Contents/MacOS/Godot"),
        "Windows": ("win64.exe", f"Godot_v{VERSION}-stable_win64_console.exe"),
    }[system]
    expected = None
    if system == "Darwin" and VERSION == "4.8":
        # Godot 4.8 publishes separate macOS archives by architecture.
        suffix, expected = MACOS_48[platform.machine()]
    destination = ROOT / ".ci"
    if VERSION != "4.7.2":
        destination = destination / VERSION
    destination.mkdir(exist_ok=True, parents=True)
    archive = destination / "godot.zip"
    url = f"https://github.com/godotengine/godot/releases/download/{VERSION}-stable/Godot_v{VERSION}-stable_{suffix}.zip"
    urllib.request.urlretrieve(url, archive)
    if expected is not None:
        with archive.open("rb") as stream:
            if hashlib.file_digest(stream, "sha256").hexdigest() != expected:
                raise RuntimeError("Godot archive did not match the expected SHA-256")
    with zipfile.ZipFile(archive) as reader:
        reader.extractall(destination)
        if system != "Windows":
            for entry in reader.infolist():
                mode = entry.external_attr >> 16
                if mode & stat.S_IXUSR and not entry.is_dir():
                    (destination / entry.filename).chmod(mode & 0o777)
    binary = destination / executable
    if not binary.is_file():
        raise RuntimeError("Pinned Godot archive did not contain the expected executable")
    binary.chmod(0o755)
    if os.environ.get("GITHUB_ENV"):
        with Path(os.environ["GITHUB_ENV"]).open("a", encoding="utf-8") as stream:
            stream.write(f"GODOT_BIN={binary}\n")
    print(f"Installed Godot {VERSION} for {system} ({suffix})")
    return binary


if __name__ == "__main__":
    install()
