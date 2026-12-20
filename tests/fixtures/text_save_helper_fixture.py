#!/usr/bin/env python3
"""Hold disposable helper operations at known transfer and receipt boundaries."""

import os
from pathlib import Path
import sys
import time


source = sys.stdin.buffer
marker = os.environ.get("ORCA_TEST_HELPER_UNLOAD_MARKER")
asset_cleanup = os.environ.get("ORCA_TEST_ASSET_CLEANUP")


def signal_unload_ready(path: str) -> None:
    # Publish the complete PID before the editor can disable the plugin.
    pending = Path(path + ".tmp")
    pending.write_text(str(os.getpid()))
    pending.replace(path)


def finish_committed_unload(path: str) -> None:
    signal_unload_ready(path)
    release = Path(path + ".release")
    deadline = time.monotonic() + 5
    while not release.is_file():
        if time.monotonic() >= deadline:
            raise SystemExit(1)
        time.sleep(0.01)
    print("OK", flush=True)
    # Stay alive past the editor's final reply read and prove it closed stdin.
    source.read()
    Path(path + ".eof").touch()


if marker and sys.argv[1] == "--asset-reference-v1":
    source.readline()
    source.readline()
    signal_unload_ready(marker)
    source.read()
    raise SystemExit(0)
if (marker or asset_cleanup) and sys.argv[1] == "--asset-import-v1":
    data = Path(source.readline().decode().rstrip("\n")).read_bytes()
    target = Path(source.readline().decode().rstrip("\n"))
    source.readline()
    print(f"DATA {len(data)}", flush=True)
    if target.name == "unload_wave.wav":
        sys.stdout.buffer.write(data[:2048])
        sys.stdout.buffer.flush()
        signal_unload_ready(marker)
        source.read()
    else:
        sys.stdout.buffer.write(data)
        sys.stdout.buffer.flush()
        if source.readline() == b"commit\n":
            with target.open("xb") as file:
                file.write(data)
            if asset_cleanup:
                print("OK_CLEANUP", flush=True)
                raise SystemExit(0)
            finish_committed_unload(marker)
    raise SystemExit(0)

target = Path(source.readline().decode().rstrip("\n"))
source.readline()
source.readline()
size = int(source.readline())
print("READY", flush=True)
chunks = []
for offset in range(0, size, 2048):
    chunks.append(source.read(min(2048, size - offset)))
    if marker and target.name == "unload_text.md":
        signal_unload_ready(marker)
        source.read()
        raise SystemExit(0)
    print("NEXT", flush=True)
if source.readline() == b"commit\n":
    with target.open("xb") as file:
        file.write(b"".join(chunks))
    if marker:
        finish_committed_unload(marker)
        raise SystemExit(0)
    release = target.with_suffix(".md.release")
    deadline = time.monotonic() + 7
    while not release.is_file() and time.monotonic() < deadline:
        time.sleep(0.01)
    if release.is_file() and target.name == "confirmed.md":
        print("OK", flush=True)
