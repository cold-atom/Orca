#!/usr/bin/env python3
"""Black-box tests for the shipped command supervisor on its native OS."""
from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import time
import unittest

from build_native_helper import ROOT, helper_name


class ConfiguredCommandTest(unittest.TestCase):
    def setUp(self) -> None:
        self.helper = ROOT / "addons" / "orca" / "native" / helper_name()
        self.assertTrue(self.helper.is_file(), "Build the matching native helper first")
        temporary = tempfile.TemporaryDirectory(prefix="orca-command-native-")
        self.addCleanup(temporary.cleanup)
        self.directory = pathlib.Path(temporary.name).resolve() / "build work"
        self.directory.mkdir()
        self.fixture = ROOT / "tests" / "fixtures" / "configured_command_fixture.py"
        self.executor = ThreadPoolExecutor(max_workers=1)
        self.addCleanup(self.executor.shutdown)

    def start(self, argv: list[str], timeout: int = 5, executable: pathlib.Path | None = None) -> subprocess.Popen[bytes]:
        args = ["-u", str(self.fixture), *argv] if executable is None else argv
        executable = executable or pathlib.Path(sys.executable).resolve()
        lines = [self.directory.as_posix(), executable.as_posix(), str(timeout), str(len(args)), *args]
        process = subprocess.Popen(
            [str(self.helper), "--configured-command-v1"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        )
        self.addCleanup(self.cleanup, process)
        assert process.stdin is not None
        process.stdin.write(("\n".join(lines) + "\n").encode())
        process.stdin.flush()
        return process

    @staticmethod
    def cleanup(process: subprocess.Popen[bytes]) -> None:
        if process.stdin and not process.stdin.closed:
            process.stdin.close()  # Stop via the same lifetime channel as the editor.
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=5)
        if process.stdout: process.stdout.close()
        if process.stderr: process.stderr.close()

    def finish(self, process: subprocess.Popen[bytes]) -> tuple[str, int, bytes, int]:
        assert process.stdout is not None and process.stderr is not None
        data = self.executor.submit(process.stdout.read).result(timeout=12)
        self.assertEqual(process.wait(timeout=2), 0)
        self.assertEqual(process.stderr.read(), b"")
        header, _, output = data.partition(b"\n")
        protocol, state, code, size, dropped = header.decode().split()
        self.assertEqual(protocol, "RESULT")
        self.assertEqual(len(output), int(size))
        return state, int(code), output, int(dropped)

    def test_exact_argv_working_directory_stderr_and_nonzero_exit(self) -> None:
        arguments = ["a b", r'quotes " and trailing \\', "", "$(not a command)", "木"]
        result = self.finish(self.start(["inspect", "7", *arguments]))
        self.assertEqual(result[:2], ("exited", 7))
        self.assertIn(b"private-fixture-stderr", result[2])
        evidence = json.loads((self.directory / "ran.txt").read_text(encoding="utf-8"))
        self.assertEqual(evidence, {"cwd": self.directory.as_posix(), "argv": arguments})

    def test_output_has_a_bounded_tail_and_success_status(self) -> None:
        state, code, output, dropped = self.finish(self.start(["flood"]))
        self.assertEqual((state, code), ("exited", 0))
        self.assertEqual(len(output), 48 * 1024)
        self.assertGreater(dropped, 0)
        self.assertNotIn(b"discard-this-start", output)
        self.assertIn(b"retain-this-end", output)

    def test_sustained_output_does_not_delay_an_ordinary_exit(self) -> None:
        state, code, output, dropped = self.finish(self.start(["sustained"]))
        self.assertEqual((state, code), ("exited", 0))
        self.assertEqual(len(output), 48 * 1024)
        marker = b"end-of-sustained-output\n"
        self.assertTrue(output.endswith(marker))
        self.assertEqual(dropped + len(output), 32 * 1024 * 1024 + len(marker))

    def test_stop_interrupts_sustained_output(self) -> None:
        process = self.start(["stream_until_stop"])
        deadline = time.monotonic() + 3
        while not (self.directory / "streaming.txt").exists() and time.monotonic() < deadline:
            time.sleep(0.01)
        self.assertTrue((self.directory / "streaming.txt").exists())
        assert process.stdin is not None
        process.stdin.write(b"stop\n")
        process.stdin.flush()
        self.assertEqual(self.finish(process)[0], "stopped")

    @unittest.skipIf(os.name == "nt", "POSIX colon-bearing directory fixture")
    def test_posix_working_directory_accepts_native_characters(self) -> None:
        self.directory = self.directory.with_name("Build workspace: v1")
        self.directory.mkdir()
        self.assertEqual(self.finish(self.start(["inspect", "0"]))[:2], ("exited", 0))
        evidence = json.loads((self.directory / "ran.txt").read_text(encoding="utf-8"))
        self.assertEqual(evidence["cwd"], self.directory.as_posix())

    def test_launch_failure_is_distinct_from_a_subprocess_exit(self) -> None:
        invalid = self.directory / "invalid.exe"
        invalid.write_bytes(b"not an executable")
        invalid.chmod(0o700)
        self.assertEqual(self.finish(self.start([], executable=invalid))[:2], ("failed", -1))
        self.assertEqual(self.finish(self.start(["inspect", "127"]))[:2], ("exited", 127))

    def test_timeout_cancels_owned_process(self) -> None:
        state, _, _, _ = self.finish(self.start(["wait"]))
        self.assertEqual(state, "timeout")
        self.assertTrue((self.directory / "started.txt").exists())
        self.assertFalse((self.directory / "late.txt").exists())

    def test_natural_exit_preserves_status_and_terminates_descendant(self) -> None:
        state, code, _, _ = self.finish(self.start(["spawn_then_exit"]))
        self.assertEqual((state, code), ("exited", 7))
        time.sleep(1.05)
        self.assertFalse((self.directory / "late.txt").exists())

    def test_stop_terminates_the_owned_tree(self) -> None:
        for disconnect in (False, True):
            marker = self.directory / "started.txt"
            marker.unlink(missing_ok=True)
            process = self.start(["spawn"])
            deadline = time.monotonic() + 4
            while not marker.exists() and time.monotonic() < deadline:
                time.sleep(0.01)
            self.assertTrue(marker.exists())
            assert process.stdin is not None
            if disconnect:
                process.stdin.close()
            else:
                process.stdin.write(b"stop\n")
                process.stdin.flush()
            self.assertEqual(self.finish(process)[0], "stopped")
            time.sleep(1.05)
            self.assertFalse((self.directory / "late.txt").exists())


if __name__ == "__main__":
    unittest.main()
