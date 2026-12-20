"""Disposable process used to verify configured-command execution."""
import json
from pathlib import Path
import subprocess
import sys
import time


def main() -> int:
    mode = sys.argv[1]
    if mode == "inspect":
        evidence = json.dumps({"cwd": Path.cwd().as_posix(), "argv": sys.argv[3:]})
        Path("ran.txt").write_text(evidence, encoding="utf-8")
        print(evidence, flush=True)
        print("private-fixture-stderr", file=sys.stderr, flush=True)
        return int(sys.argv[2])
    if mode == "flood":
        print("discard-this-start" + "x" * 60000 + "retain-this-end")
        return 0
    if mode == "records":
        sys.stdout.buffer.write("雪.txt".encode("utf-8") + b"\0end.txt\0")
        return 0
    if mode in ("sustained", "stream_until_stop"):
        Path("streaming.txt").touch()
        block = b"x" * 65536
        if mode == "stream_until_stop":
            while True:
                sys.stdout.buffer.write(block)
        for _ in range(512):
            sys.stdout.buffer.write(block)
        sys.stdout.buffer.write(b"end-of-sustained-output\n")
        return 0
    if mode == "wait":
        Path("started.txt").touch()
        time.sleep(30)
        Path("late.txt").touch()
        return 0
    if mode in ("spawn", "spawn_then_exit"):
        subprocess.Popen([sys.executable, "-u", __file__, "descendant"])
        if mode == "spawn_then_exit":
            deadline = time.monotonic() + 3
            while not Path("started.txt").exists():
                if time.monotonic() >= deadline:
                    return 125
                time.sleep(0.01)
            return 7
        time.sleep(30)
        return 0
    if mode == "descendant":
        Path("started.txt").touch()
        time.sleep(1.0)
        Path("late.txt").touch()
        return 0
    return 125


if __name__ == "__main__":
    raise SystemExit(main())
