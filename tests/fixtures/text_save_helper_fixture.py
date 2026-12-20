#!/usr/bin/env python3
"""Hold an external-save fixture after committing until the editor sends Stop."""

from pathlib import Path
import sys
import time


source = sys.stdin.buffer
target = Path(source.readline().decode().rstrip("\n"))
source.readline()
source.readline()
size = int(source.readline())
print("READY", flush=True)
chunks = []
for offset in range(0, size, 2048):
    chunks.append(source.read(min(2048, size - offset)))
    print("NEXT", flush=True)
if source.readline() == b"commit\n":
    with target.open("xb") as file:
        file.write(b"".join(chunks))
    release = target.with_suffix(".md.release")
    deadline = time.monotonic() + 7
    while not release.is_file() and time.monotonic() < deadline:
        time.sleep(0.01)
    if release.is_file() and target.name == "confirmed.md":
        print("OK", flush=True)
