#!/usr/bin/env python3
"""Build Orca's static CPython WASI preview1 guest on Linux x86_64.

Run with CPython 3.12 and GNU make (Ubuntu 24.04). The resulting ZIP is
mounted read-only at /runtime/python.zip; no PYTHONHOME or PYTHONPATH is
needed. Pass -I -S -B and the absolute guest script path to python.wasm.
"""
from __future__ import annotations

import argparse
import hashlib
import os
import platform
import py_compile
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.request
import zipfile
from pathlib import Path

SUPPORT = Path(__file__).resolve().with_name("analysis_guest")
PYTHON = "3.12.16"
SQLITE = "3.55.0"
SQLITE_PACKAGE = "sqlite-amalgamation-3550000"
ZLIB = "1.4"
WASI_SDK = "21.0"
WASI_LIBC = "https://raw.githubusercontent.com/WebAssembly/wasi-libc/c5264e2bbe532994d06b039005f2af91bedcc1a6/"
COMPILER_RT = "https://raw.githubusercontent.com/llvm/llvm-project/6009708b4367171ccdbf4b5905cb6a803753fe18/compiler-rt/"
EPOCH = "1792886400"  # CPython 3.12.16 release date, UTC

# Official release archives, followed by notices from the SDK's exact submodules.
# SQLite publishes SHA3-256 d1ae05ff834bde94ce8d795034d3727ea12fae09711b96703539ba580b824214.
PINS = {
    f"Python-{PYTHON}.tar.xz": (
        f"https://www.python.org/ftp/python/{PYTHON}/Python-{PYTHON}.tar.xz",
        20_839_652, "b5796915dc45ff745cfb4e990a7e7c93d6f546328a102ce31448d69ebc37575c",
    ),
    f"{SQLITE_PACKAGE}.zip": (
        f"https://www.sqlite.org/2026/{SQLITE_PACKAGE}.zip",
        3_076_745, "c3408626159420e3096ff78825648787eb92e3e1250ecbae1ea096cfeb1fd782",
    ),
    f"zlib-{ZLIB}.tar.xz": (
        f"https://github.com/madler/zlib/releases/download/v{ZLIB}/zlib-{ZLIB}.tar.xz",
        1_320_316, "4f11c512053d7bab8d9e9b89bde3575add3e4c50a383b42ef6cb837035fc5a7c",
    ),
    f"wasi-sdk-{WASI_SDK}-linux.tar.gz": (
        f"https://github.com/WebAssembly/wasi-sdk/releases/download/wasi-sdk-21/wasi-sdk-{WASI_SDK}-linux.tar.gz",
        78_571_017, "f2fe0723b337c484556b19d64c0f6c6044827014bfcd403d00951c65a86cfa26",
    ),
    "wasi-libc-license": (
        WASI_LIBC + "LICENSE",
        831, "673f577e363e80e0058bd78214683f045d1d0c63930969a87f01a1d87d7cf1d6",
    ),
    "wasi-libc-LICENSE-APACHE-LLVM": (
        WASI_LIBC + "LICENSE-APACHE-LLVM",
        12_243, "268872b9816f90fd8e85db5a28d33f8150ebb8dd016653fb39ef1f94f2686bc5",
    ),
    "wasi-libc-LICENSE-APACHE": (
        WASI_LIBC + "LICENSE-APACHE",
        10_847, "a60eea817514531668d7e00765731449fe14d059d3249e0bc93b36de45f759f2",
    ),
    "wasi-libc-LICENSE-MIT": (
        WASI_LIBC + "LICENSE-MIT",
        1_023, "23f18e03dc49df91622fe2a76176497404e46ced8a715d9d2b67a7446571cca3",
    ),
    "wasi-libc-musl-copyright": (
        WASI_LIBC + "libc-top-half/musl/COPYRIGHT",
        6_204, "f9bc4423732350eb0b3f7ed7e91d530298476f8fec0c6c427a1c04ade22655af",
    ),
    "wasi-libc-cloudlibc-license": (
        WASI_LIBC + "libc-bottom-half/cloudlibc/LICENSE",
        1_292, "c8b789cf5a746611e6300a0cc7750dbf92b61912a709d04e639245f7290656d0",
    ),
    "compiler-rt-license": (
        COMPILER_RT + "LICENSE.TXT",
        16_708, "1a8f1058753f1ba890de984e48f0242a3a5c29a6a8f2ed9fd813f36985387e8d",
    ),
}
NATIVE_MODULES = {
    "_blake2", "_csv", "_datetime", "_elementtree", "_json", "_md5", "_sha1",
    "_sha2", "_sha3", "_sqlite3", "_struct", "array", "binascii", "math", "pyexpat", "zlib",
}
# Retain support for WAL-format database headers when opening an immutable base file.
SQLITE_FLAGS = (
    "-DSQLITE_THREADSAFE=0", "-DSQLITE_OMIT_LOAD_EXTENSION",
    "-DSQLITE_TEMP_STORE=3", "-DSQLITE_DQS=0", "-DSQLITE_DEFAULT_TRUSTED_SCHEMA=0",
)
ZLIB_FILES = (
    "adler32", "compress", "crc32", "deflate", "gzclose", "gzlib", "gzread", "gzwrite",
    "infback", "inffast", "inflate", "inftrees", "trees", "uncompr", "zutil",
)
ARTIFACTS = {"python.wasm": 8 << 20, "python.zip": 2 << 20, "PYTHON-NOTICES.txt": 256 << 10}


def stage_pins(destination: Path, local: Path | None) -> None:
    destination.mkdir()
    for name, (url, size, digest) in PINS.items():
        print(f"Verifying {name}", flush=True)
        deadline = time.monotonic() + 300
        source = urllib.request.urlopen(url, timeout=45) if local is None else (local / name).open("rb")
        remaining = size
        sha256 = hashlib.sha256()
        with source, (destination / name).open("xb") as staged:
            while block := source.read1(min(remaining + 1, 1 << 20)):
                if time.monotonic() >= deadline:
                    raise TimeoutError(f"Timed out staging guest input: {name}")
                if len(block) > remaining:
                    raise ValueError(f"Download exceeds pinned size: {name}")
                sha256.update(block)
                staged.write(block)
                remaining -= len(block)
        if remaining or sha256.hexdigest() != digest:
            raise ValueError(f"Pin mismatch: {name}")


def extract_tar(archive: Path, directory: Path, max_files: int, max_bytes: int) -> None:
    with tarfile.open(archive) as package:
        members = package.getmembers()
        if (len(members) > max_files or sum(member.size for member in members) > max_bytes
                or any(member.name.split("/")[0] != directory.name for member in members)):
            raise ValueError(f"Unexpected archive layout: {archive.name}")
        package.extractall(directory.parent, members, filter="data")


def extract_sqlite(archive: Path, directory: Path) -> None:
    directory.mkdir()
    with zipfile.ZipFile(archive) as package:
        for name, size in (("sqlite3.c", 9_796_105), ("sqlite3.h", 699_967)):
            member = package.getinfo(f"{SQLITE_PACKAGE}/{name}")
            if member.file_size != size:
                raise ValueError(f"Unexpected SQLite source size: {name}")
            (directory / name).write_bytes(package.read(member))


def make_stdlib_zip(source: Path, destination: Path) -> None:
    names = (SUPPORT / "stdlib.txt").read_text(encoding="ascii").splitlines()
    bytecode = destination.parent / "stdlib.pyc"
    # Parse library sources on the host so wazero need not compile them on every
    # invocation. The source hash and guest path avoid local mtimes and paths.
    with zipfile.ZipFile(destination, "w", allowZip64=False) as archive:
        for name in sorted(line for line in names if line and not line.startswith("#")):
            py_compile.compile(
                str(source / "Lib" / name), cfile=str(bytecode),
                dfile=f"/runtime/python.zip/{name}", doraise=True, optimize=0,
                invalidation_mode=py_compile.PycInvalidationMode.UNCHECKED_HASH,
            )
            entry = zipfile.ZipInfo(name + "c")
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            entry.compress_type = zipfile.ZIP_STORED
            archive.writestr(entry, bytecode.read_bytes())
    bytecode.unlink()


def write_notices(python: Path, sqlite: Path, zlib: Path, pins: Path, destination: Path) -> None:
    def source_header(path: Path) -> bytes:
        return path.read_bytes().split(b"*/", 1)[0] + b"*/"

    with (sqlite / "sqlite3.c").open("rb") as source:
        sqlite_notice = source.read(4096).split(b"** 2001 September 15", 1)[1]
    sqlite_notice = b"** 2001 September 15" + sqlite_notice.split(b"\n********", 1)[0]
    notices = [
        ("CPython license", (python / "LICENSE").read_bytes()),
        ("CPython third-party notices, including bundled Expat", (python / "Doc/license.rst").read_bytes()),
        ("CPython hashlib: HACL*", source_header(python / "Modules/_hacl/Hacl_Hash_SHA2.c")),
        ("CPython hashlib: F* headers (Apache 2.0 text below)",
         source_header(python / "Modules/_hacl/include/krml/FStar_UInt_8_16_32_64.h")),
        ("CPython hashlib: BLAKE2", source_header(python / "Modules/_blake2/blake2b_impl.c")),
        ("CPython hashlib: BLAKE2 reference code", source_header(python / "Modules/_blake2/impl/blake2b-ref.c")),
        ("SQLite (public domain: https://sqlite.org/copyright.html)", sqlite_notice),
        ("zlib", (zlib / "LICENSE").read_bytes()),
    ]
    notices.extend(
        (name, (pins / name).read_bytes())
        for name in PINS if name.startswith("wasi-libc-") or name == "compiler-rt-license"
    )
    intro = (
        f"Orca analysis guest: CPython {PYTHON}, SQLite {SQLITE}, zlib {ZLIB}, WASI SDK {WASI_SDK}.\n"
        "Orca replaces the CPython launcher with isolated initialization and one fixed\n"
        "ZIP import path, packages a subset of the standard library, and links static\n"
        "extensions with WASI build settings. WASI libc includes dlmalloc, written by\n"
        "Doug Lea and dedicated to the public domain (https://creativecommons.org/publicdomain/zero/1.0/).\n"
        "\nUpstream build inputs (SHA-256):\n"
    )
    sources = "".join(f"{digest}  {url}\n" for url, _, digest in PINS.values())
    destination.write_bytes((intro + sources).encode("utf-8") + b"".join(
        f"\n--- {label} ---\n\n".encode("utf-8") + notice.rstrip() + b"\n" for label, notice in notices
    ))


def build_guest(work: Path, local: Path | None) -> Path:
    pins = work / "downloads"
    stage_pins(pins, local)
    python = work / f"Python-{PYTHON}"
    zlib = work / f"zlib-{ZLIB}"
    sqlite = work / SQLITE_PACKAGE
    sdk = work / f"wasi-sdk-{WASI_SDK}"
    extract_tar(pins / f"{python.name}.tar.xz", python, 6_000, 128 << 20)
    extract_tar(pins / f"{zlib.name}.tar.xz", zlib, 400, 8 << 20)
    extract_tar(pins / f"{sdk.name}-linux.tar.gz", sdk, 2_000, 320 << 20)
    extract_sqlite(pins / f"{sqlite.name}.zip", sqlite)

    sdk_bin = sdk / "bin"
    sysroot = f"--sysroot={sdk / 'share/wasi-sysroot'}"
    cc = [str(sdk_bin / "clang"), sysroot]
    ar = str(sdk_bin / "llvm-ar")
    cflags = ["-Os", "-g0", f"-ffile-prefix-map={work}=/usr/src/orca-analysis-guest"]
    env = {
        "PATH": f"{sdk_bin}:/usr/bin:/bin",
        "HOME": str(work), "LANG": "C", "LC_ALL": "C", "TZ": "UTC", "SOURCE_DATE_EPOCH": EPOCH,
        "PYTHONHASHSEED": "0", "PYTHONNOUSERSITE": "1", "PYTHONDONTWRITEBYTECODE": "1",
    }
    libraries = work / "libraries"
    libraries.mkdir()
    print("Building static SQLite and zlib", flush=True)
    subprocess.run([*cc, *cflags, *SQLITE_FLAGS, "-c", str(sqlite / "sqlite3.c")],
                   cwd=libraries, env=env, check=True, timeout=180)
    subprocess.run([ar, "crs", "libsqlite3.a", "sqlite3.o"],
                   cwd=libraries, env=env, check=True, timeout=30)
    subprocess.run([*cc, *cflags, "-DHAVE_UNISTD_H", "-c",
                    *(str(zlib / f"{name}.c") for name in ZLIB_FILES)],
                   cwd=libraries, env=env, check=True, timeout=90)
    subprocess.run([ar, "crs", "libz.a", *(f"{name}.o" for name in ZLIB_FILES)],
                   cwd=libraries, env=env, check=True, timeout=30)

    build = work / "build"
    (build / "Modules").mkdir(parents=True)
    shutil.copyfile(SUPPORT / "python_main.c", python / "Programs/python.c")
    setup = (python / "Modules/Setup.stdlib.in").read_text(encoding="ascii")
    modules = set(re.findall(r"^@MODULE_\w+_TRUE@(\w+)", setup, re.M))
    if not NATIVE_MODULES <= modules:
        raise ValueError(f"Unrecognized CPython extensions: {sorted(NATIVE_MODULES - modules)}")
    (build / "Modules/Setup.local").write_text(
        "*disabled*\n" + "\n".join(sorted(modules - NATIVE_MODULES)) + "\n", encoding="ascii")

    env.update({
        "CONFIG_SITE": str(python / "Tools/wasm/config.site-wasm32-wasi"),
        "CC": " ".join(cc), "CPP": f"{sdk_bin / 'clang-cpp'} {sysroot}",
        "CXX": f"{sdk_bin / 'clang++'} {sysroot}",
        "AR": ar, "RANLIB": str(sdk_bin / "llvm-ranlib"), "PKG_CONFIG": "false",
        "CFLAGS": " ".join(cflags), "LDFLAGS": f"-L{libraries} -Wl,--strip-all",
        "ac_cv_lib_dl_dlopen": "no", "ac_cv_func_dlopen": "no",
        "LIBSQLITE3_CFLAGS": f"-I{sqlite}", "LIBSQLITE3_LIBS": "-lsqlite3",
        "ZLIB_CFLAGS": f"-I{zlib}", "ZLIB_LIBS": "-lz",
    })
    print(f"Cross-compiling CPython {PYTHON} to WASI preview1", flush=True)
    subprocess.run([os.path.relpath(python / "configure", build),
                   "--build=x86_64-pc-linux-gnu", "--host=wasm32-unknown-wasi",
                   f"--with-build-python={sys.executable}", "--prefix=/runtime",
                   "--disable-test-modules", "--disable-wasm-pthreads", "--without-ensurepip", "--quiet"],
                   cwd=build, env=env, check=True, timeout=240)
    configured = (build / "Modules/Setup.stdlib").read_text(encoding="ascii").splitlines()
    available = {line.split()[0] for line in configured if line and line[0] not in ("#", "*")}
    if not NATIVE_MODULES <= available:
        raise ValueError(f"Missing configured extensions: {sorted(NATIVE_MODULES - available)}")
    jobs = min(os.cpu_count() or 1, 8)
    subprocess.run(["make", "-s", f"-j{jobs}", "python.wasm"], cwd=build, env=env, check=True, timeout=600)
    with (build / "python.wasm").open("rb") as module:
        if module.read(8) != b"\0asm\x01\0\0\0":
            raise ValueError("Expected a plain WebAssembly module")
    make_stdlib_zip(python, build / "python.zip")
    write_notices(python, sqlite, zlib, pins, build / "PYTHON-NOTICES.txt")
    return build


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--downloads", type=Path, help="Use a directory containing all pinned input files")
    args = parser.parse_args()
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        parser.error("the guest build host must be Linux x86_64")
    if sys.implementation.name != "cpython" or sys.version_info[:2] != (3, 12):
        parser.error("run this build with CPython 3.12")

    with tempfile.TemporaryDirectory(prefix="orca-analysis-guest-") as temp:
        build = build_guest(Path(temp), args.downloads)
        args.output.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix=".guest-publish-", dir=args.output) as publish:
            staged = Path(publish)
            for name, maximum in ARTIFACTS.items():
                artifact = build / name
                if not 0 < artifact.stat().st_size <= maximum:
                    raise ValueError(f"Unexpected guest artifact size: {name}")
                shutil.copyfile(artifact, staged / name)
            for name in ARTIFACTS:
                artifact = args.output / name
                (staged / name).replace(artifact)
                digest = hashlib.sha256(artifact.read_bytes()).hexdigest()
                print(f"{digest}  {artifact} ({artifact.stat().st_size:,} bytes)")


if __name__ == "__main__":
    main()
