#!/usr/bin/env python3
"""Build the optional Linux x86_64 Phase 4 media worker and provision a checkout."""
import argparse
import hashlib
import json
import os
import platform
import shutil
import subprocess
import tarfile
import tempfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VERSION = "8.1.2"
ARCHIVE = f"ffmpeg-{VERSION}.tar.xz"
SHA256 = "464beb5e7bf0c311e68b45ae2f04e9cc2af88851abb4082231742a74d97b524c"
ASSET = "media_worker_linux.x86_64"
MAX_WORKER_BYTES = 12 * 1024 * 1024
FORMATS = "mov,matroska,ogg,wav,mp3,flac"
DECODERS = ("h264,mpeg4,vp8,vp9,theora,aac,opus,vorbis,mp3,flac,"
            "pcm_u8,pcm_s16le,pcm_s24le,pcm_s32le,pcm_f32le,pcm_f64le")


def build(output, archive):
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        raise ValueError("The media worker requires Linux x86_64")
    output.mkdir(parents=True, exist_ok=True)
    if archive is None:
        archive = output / ARCHIVE
        if not archive.exists():
            with urllib.request.urlopen(f"https://ffmpeg.org/releases/{ARCHIVE}", timeout=30) as reply:
                archive.write_bytes(reply.read(12_000_001))
    with archive.open("rb") as stream:
        if hashlib.sha256(stream.read(12_000_001)).hexdigest() != SHA256:
            raise ValueError("FFmpeg archive does not match its pinned SHA-256")
    with tempfile.TemporaryDirectory(prefix="build-", dir=output) as folder:
        work = Path(folder)
        with tarfile.open(archive, "r:xz") as package:
            package.extractall(work, filter="data")
        worker = compile_worker(work / f"ffmpeg-{VERSION}", work)
        worker.replace(output / ASSET)
        (work / "MEDIA-WORKER-NOTICES.txt").replace(output / "MEDIA-WORKER-NOTICES.txt")
    return output / ASSET


def compile_worker(source, output):
    flags = [
        "--disable-autodetect", "--disable-everything", "--disable-programs",
        "--disable-doc", "--disable-network", "--disable-pthreads", "--disable-x86asm",
        "--disable-avdevice", "--disable-avfilter",
        "--disable-shared", "--enable-static", "--enable-zlib",
        f"--enable-demuxer={FORMATS}", f"--enable-decoder={DECODERS}",
        "--enable-parser=aac,h264,mpeg4video,mpegaudio,flac,vp8,vp9",
        "--enable-encoder=png", "--enable-swscale", "--enable-swresample",
        "--extra-cflags=-fstack-protector-strong -D_FORTIFY_SOURCE=2",
    ]
    subprocess.run(["./configure", *flags], cwd=source, check=True)
    subprocess.run(["make", f"-j{min(os.cpu_count() or 1, 8)}"], cwd=source, check=True)
    worker = output / ASSET
    subprocess.run([
        "cc", "-O2", "-Wall", "-Wextra", "-Werror", "-fPIE", "-fstack-protector-strong",
        "-D_FORTIFY_SOURCE=2", "-I", str(source), "-pie", "-Wl,-z,relro,-z,now",
        str(ROOT / "addons/orca/native/media/worker.c"), "-o", str(worker),
        *[str(source / name / f"{name}.a") for name in
          ("libavformat", "libavcodec", "libswscale", "libswresample", "libavutil")],
        "-lz", "-lm",
    ], check=True)
    subprocess.run(["strip", worker], check=True)
    if worker.stat().st_size > MAX_WORKER_BYTES:
        raise ValueError("Media worker exceeds its catalog bounds")
    (output / "MEDIA-WORKER-NOTICES.txt").write_text(
        f"Orca media worker uses FFmpeg {VERSION} (LGPL 2.1 or later), "
        f"https://ffmpeg.org/releases/{ARCHIVE}\n"
        f"FFmpeg configure flags: {' '.join(flags)}\n"
        "The worker also uses system zlib and libc.\n\n" +
        (source / "COPYING.LGPLv2.1").read_text(), encoding="utf-8")
    return worker


def provision(project, data_home, worker):
    addon = project / "addons/orca"
    catalog = addon / "native_helpers.json"
    if any(path.is_symlink() for path in (catalog, addon, addon.parent)):
        raise ValueError("Media worker catalog path must be link-free")
    version = next(line.split('"')[1] for line in (addon / "plugin.cfg").read_text().splitlines()
                   if line.startswith("version="))
    entries = json.loads(catalog.read_text()) if catalog.exists() else {
        "format": "orca-native-helpers-v1", "version": version, "helpers": [],
    }
    if entries["version"] != version:
        raise ValueError("Existing catalog belongs to another plugin version")
    size = worker.stat().st_size
    if not 64 <= size <= MAX_WORKER_BYTES:
        raise ValueError("Media worker exceeds its catalog bounds")
    digest = hashlib.sha256(worker.read_bytes()).hexdigest()
    dest = data_home / "Orca/native" / digest / ASSET
    if any(path.is_symlink() for path in (dest, *dest.parents)):
        raise ValueError("Media worker cache path must be link-free")
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="provision-", dir=dest.parent) as folder:
        tmp_worker = Path(folder) / ASSET
        shutil.copyfile(worker, tmp_worker)
        tmp_worker.chmod(0o700)
        if hashlib.sha256(tmp_worker.read_bytes()).hexdigest() != digest:
            raise ValueError("Worker changed during provisioning")
        try:
            os.link(tmp_worker, dest)
        except FileExistsError:
            if dest.is_symlink() or not dest.is_file() or dest.stat().st_size != size or \
                    hashlib.sha256(dest.read_bytes()).hexdigest() != digest or not os.access(dest, os.X_OK):
                raise ValueError("Existing cached worker is invalid") from None
    entries["helpers"] = [entry for entry in entries["helpers"] if entry["asset"] != ASSET]
    entries["helpers"].append(dict(platform="linux", architecture="x86_64", asset=ASSET, size=size, sha256=digest))
    with tempfile.TemporaryDirectory(prefix="catalog-", dir=addon) as folder:
        tmp_catalog = Path(folder) / catalog.name
        tmp_catalog.write_text(json.dumps(entries) + "\n", encoding="utf-8")
        tmp_catalog.replace(catalog)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / ".ci/media-worker")
    parser.add_argument("--archive", type=Path, help="Local copy of the pinned FFmpeg source archive")
    parser.add_argument("--provision", type=Path, metavar="PROJECT", help="Add the worker to a local project catalog")
    args = parser.parse_args()
    executable = build(args.output.resolve(), args.archive)
    if args.provision:
        home = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
        provision(args.provision.resolve(), home, executable)
    print(f"Built {executable} ({executable.stat().st_size:,} bytes)")
