#!/usr/bin/env python3
"""Build Orca's optional offline PDF worker from checksum-pinned inputs."""
from __future__ import annotations

import argparse
import gzip
import hashlib
import io
import os
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "addons/orca/native/pdf"
PDFIUM = "8230"
ARCHIVE_URL = f"https://github.com/bblanchon/pdfium-binaries/releases/download/chromium%2F{PDFIUM}/pdfium-wasm.tgz"
ARCHIVE_SIZE = 2_816_476
ARCHIVE_SHA = "d745eed8ab8e8c966936a92f63c7f575d60e291abb52291ebbee6c860c465560"
EMSCRIPTEN_URL = "https://raw.githubusercontent.com/emscripten-core/emscripten/3.1.72/"
EMSCRIPTEN_NOTICES = {
    "LICENSE": "620a78084fc7ca97c0b5dea9abf891f3ffcadfdbf305276f099c9c4e12fc1d86",
    "system/lib/libc/musl/COPYRIGHT": "f9bc4423732350eb0b3f7ed7e91d530298476f8fec0c6c427a1c04ade22655af",
    "system/lib/libcxx/LICENSE.TXT": "539dd7aed86e8a4f12cbdd0e6c50c189c7d74847e4fecc64ce2c6ee3a01da38b",
    "system/lib/libcxxabi/LICENSE.TXT": "e2b35be49f7284a45b7baca8fc7b3ab7440e7902392b2528a457816b5bb2a15c",
    "system/lib/compiler-rt/LICENSE.TXT": "1a8f1058753f1ba890de984e48f0242a3a5c29a6a8f2ed9fd813f36985387e8d",
}
RETRYABLE_HTTP_STATUS = {408, 429, 500, 502, 503, 504}
DOWNLOAD_RETRY_DELAYS = (2, 4, 8)
TARGETS = {
    "linux.x86_64": ("linux", "amd64"),
    "windows.x86_64": ("windows", "amd64"),
    "macos.x86_64": ("darwin", "amd64"),
    "macos.arm64": ("darwin", "arm64"),
}


def fetch(url: str, maximum: int) -> bytes:
    for attempt in range(len(DOWNLOAD_RETRY_DELAYS) + 1):
        try:
            with urllib.request.urlopen(url, timeout=30) as reply:
                data = reply.read(maximum + 1)
            break
        except urllib.error.HTTPError as error:
            if error.code not in RETRYABLE_HTTP_STATUS or attempt == len(DOWNLOAD_RETRY_DELAYS):
                raise
            error.close()
            delay = DOWNLOAD_RETRY_DELAYS[attempt]
            print(f"HTTP {error.code} fetching {url}; retrying in {delay}s", file=sys.stderr, flush=True)
            time.sleep(delay)
    if len(data) > maximum:
        raise ValueError(f"Download exceeds its bound: {url}")
    return data


def verified(data: bytes, digest: str) -> bytes:
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError("PDF dependency does not match its pinned SHA-256")
    return data


def pdfium_files(archive: Path | None) -> tuple[bytes, list[tuple[str, bytes]]]:
    if archive is None:
        data = fetch(ARCHIVE_URL, ARCHIVE_SIZE)
    else:
        with archive.open("rb") as stream:
            data = stream.read(ARCHIVE_SIZE + 1)
    if len(data) != ARCHIVE_SIZE:
        raise ValueError("Wrong PDFium archive size")
    with tarfile.open(fileobj=io.BytesIO(verified(data, ARCHIVE_SHA)), mode="r:gz") as package:
        def read(name: str, maximum: int) -> bytes:
            member = package.getmember(name)
            if not member.isfile() or not 0 < member.size <= maximum:
                raise ValueError(f"Unexpected PDFium archive member: {name}")
            with package.extractfile(member) as stream:
                return stream.read()

        args = read("args.gn", 4096).splitlines()
        if b"pdf_enable_v8 = false" not in args or b"pdf_enable_xfa = false" not in args:
            raise ValueError("The PDFium build must exclude V8 and XFA")
        licenses = ["LICENSE", *sorted(m.name for m in package.getmembers()
                                      if m.name.startswith("licenses/") and m.isfile())]
        notices = [(f"PDFium chromium/{PDFIUM}: {name}", read(name, 4 * 1024 * 1024)) for name in licenses]
        return read("lib/pdfium.wasm", 8 << 20), notices


def native_target() -> str:
    system = {"linux": "linux", "windows": "windows", "darwin": "macos"}.get(platform.system().lower(), "")
    arch = {"amd64": "x86_64", "x86_64": "x86_64", "aarch64": "arm64", "arm64": "arm64"}.get(platform.machine().lower(), "")
    return f"{system}.{arch}"


def build(output: Path, target: str, archive: Path | None = None) -> Path:
    module, notices = pdfium_files(archive)
    for path, digest in EMSCRIPTEN_NOTICES.items():
        notices.append((f"Emscripten 3.1.72: {path}", verified(fetch(EMSCRIPTEN_URL + path, 32768), digest)))
    notices.insert(0, ("Attribution", b"This software is based in part on the work of the Independent JPEG Group.\n"
                                    b"This product includes software from the FreeType Project (www.freetype.org)."))
    return build_worker(SOURCE, output, target, "pdf", {"pdfium.wasm": module}, notices, 12 << 20)


def build_worker(source_dir: Path, output: Path, target: str, kind: str,
                 payloads: dict[str, bytes], notices: list[tuple[str, bytes]], max_size: int) -> Path:
    """Compile a Go companion in isolation and include its guest and host notices."""
    output = output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    goos, goarch = TARGETS[target]
    env = {**os.environ, "GOWORK": "off", "CGO_ENABLED": "0", "GOTOOLCHAIN": "local",
           "GOFLAGS": "", "GOOS": goos, "GOARCH": goarch}
    name = f"{kind}_worker_{target}" + (".exe" if goos == "windows" else "")
    with tempfile.TemporaryDirectory(prefix="build-", dir=output) as temp:
        work = Path(temp)
        for source in [*source_dir.glob("*.go"), source_dir / "go.mod", source_dir / "go.sum"]:
            shutil.copyfile(source, work / source.name)
        subprocess.run(["go", "mod", "download"], cwd=work, env=env, check=True)
        goroot = Path(subprocess.check_output(["go", "env", "GOROOT"], cwd=work, env=env, text=True).strip())
        notices.append(("Go: LICENSE", (goroot / "LICENSE").read_bytes()))
        if (goroot / "PATENTS").is_file():
            notices.append(("Go: PATENTS", (goroot / "PATENTS").read_bytes()))
        for dependency in ["github.com/tetratelabs/wazero", "golang.org/x/sys"]:
            dep_path = Path(subprocess.check_output(
                ["go", "list", "-m", "-f", "{{.Dir}}", dependency], cwd=work, env=env, text=True).strip())
            notices.append((f"{dependency}: LICENSE", (dep_path / "LICENSE").read_bytes()))
            for license_name in ["NOTICE", "PATENTS"]:
                if (dep_path / license_name).is_file():
                    notices.append((f"{dependency}: {license_name}", (dep_path / license_name).read_bytes()))
        notice_bytes = b"\n".join(f"\n--- {label} ---\n\n".encode("utf-8") + data for label, data in notices)
        (work / "notices.txt").write_bytes(notice_bytes)
        guest = work
        if kind == "analysis":
            guest = work / "guest"
            guest.mkdir()
            shutil.copyfile(source_dir / "guest/probe.py", guest / "probe.py")
        for filename, data in {**payloads, "notices.txt": notice_bytes}.items():
            (guest / (filename + ".gz")).write_bytes(gzip.compress(data, mtime=0))
        subprocess.run(["go", "build", "-mod=readonly", "-trimpath", "-buildvcs=false",
                        "-ldflags=-s -w", "-o", name, "."], cwd=work, env=env, check=True)
        if goos == "darwin" and platform.system() == "Darwin":
            subprocess.run(["codesign", "--force", "--sign", "-", "--timestamp=none", name], cwd=work, check=True)
            subprocess.run(["codesign", "--verify", "--strict", name], cwd=work, check=True)
        worker = work / name
        if worker.stat().st_size > max_size:
            raise ValueError(f"{kind} worker exceeds the native helper asset limit")
        worker.chmod(0o755)
        worker.replace(output / name)
        (work / "notices.txt").replace(output / (kind.upper() + "-WORKER-NOTICES.txt"))
    print(f"Built {output / name} ({(output / name).stat().st_size:,} bytes)")
    return output / name


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / ".ci/pdf-worker")
    parser.add_argument("--target", choices=TARGETS, default=native_target())
    parser.add_argument("--archive", type=Path, help="Use a local copy of the pinned PDFium tarball")
    options = parser.parse_args()
    if options.target not in TARGETS:
        parser.error("unsupported PDF worker platform")
    build(options.output, options.target, options.archive)
