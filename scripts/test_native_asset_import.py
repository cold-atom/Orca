#!/usr/bin/env python3
"""Exercise reviewed asset and text publication with real files on each helper target."""
from __future__ import annotations

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import uuid

from build_native_helper import ROOT, helper_name


class NativeAssetImportTest(unittest.TestCase):
    def setUp(self) -> None:
        helper = ROOT / "addons" / "orca" / "native" / helper_name()
        self.assertTrue(helper.is_file(), "Build the platform helper before testing")
        self.helper = helper
        temporary = tempfile.TemporaryDirectory(prefix="orca-asset-native-")
        self.addCleanup(temporary.cleanup)
        path = Path(temporary.name).resolve()
        sources = path / "外部 assets"
        sources.mkdir()
        self.source = sources / "test.wav"
        self.parent = path / "project"
        self.parent.mkdir()
        self.target = self.parent / "asset.wav"
        self.data = bytes(range(256)) * 4096
        self.source.write_bytes(self.data)

    def start(self, source: Path, target: Path) -> subprocess.Popen[bytes]:
        process = subprocess.Popen(
            [str(self.helper), "--asset-import-v1"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        self.addCleanup(self.finish_process, process)
        assert process.stdin is not None
        process.stdin.write(f"{source.as_posix()}\n{target.as_posix()}\n{uuid.uuid4().hex}\n".encode())
        process.stdin.flush()
        return process

    @staticmethod
    def finish_process(process: subprocess.Popen[bytes]) -> None:
        if process.poll() is None:
            process.kill()
        process.communicate(timeout=5)

    def read_snapshot(self, process: subprocess.Popen[bytes]) -> None:
        assert process.stdout is not None
        self.assertEqual(process.stdout.readline(), f"DATA {len(self.data)}\n".encode())
        self.assertEqual(process.stdout.read(len(self.data)), self.data)
        self.assertEqual(list(self.parent.glob(".orca_tmp_*")), [])

    def commit(self, process: subprocess.Popen[bytes], expected: bytes) -> None:
        output, errors = process.communicate(b"commit\n", timeout=20)
        self.assertEqual(errors, b"")
        self.assertEqual(process.returncode, 0)
        self.assertEqual(output, expected)
        self.assertEqual(list(self.parent.glob(".orca_tmp_*")), [])

    def test_copy_after_commit_uses_the_reviewed_snapshot(self) -> None:
        process = self.start(self.source, self.target)
        self.read_snapshot(process)
        # Later changes to the source path cannot swap the validated bytes.
        self.source.write_bytes(b"new source")
        self.assertFalse(self.target.exists())
        self.commit(process, b"OK\n")
        self.assertEqual(self.target.read_bytes(), self.data)
        self.assertEqual(self.source.read_bytes(), b"new source")

    def test_concurrent_creation_is_never_overwritten(self) -> None:
        process = self.start(self.source, self.target)
        self.read_snapshot(process)
        self.target.write_bytes(b"other process")
        self.commit(process, b"COLLISION\n")
        self.assertEqual(self.target.read_bytes(), b"other process")

    def test_concurrent_sidecar_blocks_copy(self) -> None:
        process = self.start(self.source, self.target)
        self.read_snapshot(process)
        sidecar = self.parent / "asset.wav.import"
        sidecar.write_bytes(b"existing settings")
        self.commit(process, b"COLLISION\n")
        self.assertFalse(self.target.exists())
        self.assertEqual(sidecar.read_bytes(), b"existing settings")

    def test_project_publication_keeps_a_competing_destination(self) -> None:
        for operation, filename, prefix, data in (
            ("publish", "木 notes.txt", ".orca_tmp_", b""),
            ("restore", ".木 notes", ".orca_backup_", b"captured original\r\n"),
        ):
            with self.subTest(operation=operation):
                target = self.parent / filename
                encoded = target.as_posix().encode().hex()
                token = uuid.uuid4().hex
                stage = self.parent / (prefix + token)
                stage.write_bytes(data)
                command = [str(self.helper), f"--{operation}-project-file-v1", encoded, token]
                target.write_bytes(b"other save")
                self.assertEqual(subprocess.run(command, check=False, timeout=5).returncode, 2)
                self.assertEqual(target.read_bytes(), b"other save")
                self.assertEqual(stage.read_bytes(), data)
                target.unlink()
                subprocess.run(command, check=True, timeout=5)
                self.assertEqual(target.read_bytes(), data)
                self.assertFalse(stage.exists())

    def test_project_capture_preserves_an_existing_recovery_name(self) -> None:
        target = self.parent / "notes.txt"
        target.write_bytes(b"saved bytes")
        token = uuid.uuid4().hex
        recovery = self.parent / (".orca_backup_" + token)
        recovery.write_bytes(b"other bytes")
        command = [str(self.helper), "--capture-project-file-v1", target.as_posix().encode().hex(), token]
        self.assertEqual(subprocess.run(command, check=False, timeout=5).returncode, 2)
        self.assertEqual(target.read_bytes(), b"saved bytes")
        self.assertEqual(recovery.read_bytes(), b"other bytes")
        recovery.unlink()
        subprocess.run(command, check=True, timeout=5)
        self.assertFalse(target.exists())
        self.assertEqual(recovery.read_bytes(), b"saved bytes")

    @unittest.skipUnless(sys.platform == "linux", "Linux search-only directory handles")
    def test_project_write_through_search_only_ancestor(self) -> None:
        ancestor = self.parent.parent / "search-only"
        writable = ancestor / "project"
        writable.mkdir(parents=True)
        linked = self.parent.parent / "linked"
        linked.symlink_to(ancestor, target_is_directory=True)
        target = writable / "notes.txt"
        target.write_bytes(b"original")
        token = uuid.uuid4().hex
        stage = writable / (".orca_tmp_" + token)
        backup = writable / (".orca_backup_" + token)
        stage.write_bytes(b"replacement")
        self.addCleanup(ancestor.chmod, 0o700)
        ancestor.chmod(0o111)
        if os.access(ancestor, os.R_OK):
            self.skipTest("This user can read the search-only ancestor")

        def step(operation: str, path: Path = target) -> int:
            return subprocess.run(
                [str(self.helper), f"--{operation}-project-file-v1", path.as_posix().encode().hex(), token],
                check=False, timeout=5,
            ).returncode

        self.assertEqual(step("capture", linked / "project" / target.name), 1)
        self.assertEqual(target.read_bytes(), b"original")
        self.assertEqual(step("capture"), 0)
        self.assertEqual(backup.read_bytes(), b"original")
        self.assertEqual(step("publish"), 0)
        self.assertEqual(target.read_bytes(), b"replacement")
        self.assertFalse(stage.exists())
        target.unlink()
        self.assertEqual(step("restore"), 0)
        self.assertFalse(backup.exists())
        ancestor.chmod(0)
        self.assertEqual(step("capture"), 1)
        ancestor.chmod(0o111)
        self.assertEqual(target.read_bytes(), b"original")
        self.assertFalse(backup.exists())

    @unittest.skipUnless(sys.platform == "linux", "Linux syscall fault fixture")
    def test_project_replacement_preserves_original_without_hard_links(self) -> None:
        library = self.parent.parent / "project_file_faults.so"
        subprocess.run(
            ["cc", "-shared", "-fPIC", str(ROOT / "tests/fixtures/project_file_syscall_fixture.c"),
             "-o", str(library), "-ldl"], check=True, timeout=15,
        )
        env = {**os.environ, "LD_PRELOAD": str(library)}
        target = self.parent / "project.godot"
        target.write_bytes(b"original settings\r\n")
        token = uuid.uuid4().hex
        stage = self.parent / (".orca_tmp_" + token)
        backup = self.parent / (".orca_backup_" + token)
        stage.write_bytes(b"proposed settings\n")

        def step(operation: str, environment: dict[str, str] = env) -> int:
            return subprocess.run(
                [str(self.helper), f"--{operation}-project-file-v1", target.as_posix().encode().hex(), token],
                env=environment, check=False, timeout=5,
            ).returncode

        self.assertEqual(step("capture"), 0)
        self.assertEqual(step("publish"), 1)
        self.assertEqual(step("restore"), 0)
        self.assertEqual(target.read_bytes(), b"original settings\r\n")
        self.assertFalse(backup.exists())
        self.assertEqual(stage.read_bytes(), b"proposed settings\n")

        self.assertEqual(step("capture", {**env, "ORCA_TEST_NO_EXCLUSIVE_RENAME": "1"}), 1)
        self.assertEqual(target.read_bytes(), b"original settings\r\n")
        self.assertFalse(backup.exists())

        # Verify the native outcome separately from the editor's synchronization.
        self.assertEqual(step("capture"), 0)
        self.assertEqual(step("publish", {**env, "ORCA_TEST_STAGING_UNLINK_FAIL": "1"}), 4)
        self.assertEqual(target.read_bytes(), b"proposed settings\n")
        self.assertEqual(stage.read_bytes(), target.read_bytes())
        self.assertEqual(backup.read_bytes(), b"original settings\r\n")

    def test_no_commit_on_cancel(self) -> None:
        process = self.start(self.source, self.target)
        self.read_snapshot(process)
        self.assertEqual(process.communicate(timeout=20), (b"", b""))
        self.assertFalse(self.target.exists())
        self.assertEqual(list(self.parent.iterdir()), [])

    def test_distinct_transfers_to_the_same_target(self) -> None:
        first = self.start(self.source, self.target)
        second = self.start(self.source, self.target)
        self.read_snapshot(first)
        self.read_snapshot(second)
        self.commit(first, b"OK\n")
        self.commit(second, b"COLLISION\n")
        self.assertEqual(self.target.read_bytes(), self.data)

    def test_files_over_the_bound_and_directories_are_refused(self) -> None:
        with self.source.open("wb") as file:
            file.truncate(32 * 1024 * 1024 + 1)
        for invalid in (self.source, self.source.parent):
            process = self.start(invalid, self.target)
            self.assertEqual(process.communicate(timeout=5), (b"SOURCE\n", b""))
        self.assertFalse(self.target.exists())

    def start_text(self, target: Path, size: int) -> subprocess.Popen[bytes]:
        process = subprocess.Popen(
            [str(self.helper), "--save-text-v1"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        self.addCleanup(self.finish_process, process)
        assert process.stdin is not None
        process.stdin.write(f"{target.as_posix()}\n{self.parent.as_posix()}\n{uuid.uuid4().hex}\n{size}\n".encode())
        process.stdin.flush()
        return process

    def upload_text(self, process: subprocess.Popen[bytes], data: bytes) -> None:
        assert process.stdout is not None and process.stdin is not None
        self.assertEqual(process.stdout.readline(), b"READY\n")
        for offset in range(0, len(data), 2048):
            process.stdin.write(data[offset:offset + 2048])
            process.stdin.flush()
            self.assertEqual(process.stdout.readline(), b"NEXT\n")

    def test_exact_external_text_publication_does_not_replace_a_competing_file(self) -> None:
        target = self.source.parent / ".handover"
        line = "# Handover\r\nCafé 木\n".encode()
        data = line * (32768 // len(line)) + b" " * (32768 % len(line))
        first = self.start_text(target, len(data))
        second = self.start_text(target, 0)
        self.upload_text(first, data)
        self.upload_text(second, b"")
        self.assertFalse(target.exists())
        self.commit(first, b"OK\n")
        self.commit(second, b"COLLISION\n")
        self.assertEqual(target.read_bytes(), data)
        self.assertEqual(list(target.parent.glob(".orca_tmp_*")), [])

    def test_project_and_missing_folders_unsupported_names_and_oversized_text_are_refused(self) -> None:
        outside = self.source.parent
        for target, size, expected in (
            (self.parent / "note.md", 0, b"DESTINATION\n"),
            (outside / "missing" / "note.md", 0, b"DESTINATION\n"),
            (outside / "note.gd", 0, b""),
            (outside / "note.md", 32769, b""),
        ):
            with self.subTest(target=target, size=size):
                process = self.start_text(target, size)
                self.assertEqual(process.communicate(timeout=5), (expected, b""))
                self.assertFalse(target.exists())

    def test_external_text_without_commit_remains_unwritten(self) -> None:
        target = self.source.parent / "README"
        data = b"no write until commit"
        process = self.start_text(target, len(data))
        self.upload_text(process, data)
        self.assertEqual(process.communicate(timeout=5), (b"", b""))
        self.assertFalse(target.exists())
        self.assertEqual(list(target.parent.glob(".orca_tmp_*")), [])

    @unittest.skipIf(os.name == "nt", "Windows holds the approved directory chain against rename")
    def test_external_text_refuses_replaced_project_or_destination_at_commit(self) -> None:
        outside = self.source.parent
        target = outside / "handover.md"
        for directory, expected in ((self.parent, b"PROJECT\n"), (outside, b"DESTINATION\n")):
            with self.subTest(directory=directory):
                process = self.start_text(target, 0)
                self.upload_text(process, b"")
                moved = directory.with_name(directory.name + " moved")
                directory.rename(moved)
                try:
                    directory.mkdir()
                    self.commit(process, expected)
                    self.assertFalse(target.exists())
                    self.assertFalse((moved / target.name).exists())
                    self.assertEqual(list(moved.glob(".orca_tmp_*")), [])
                finally:
                    directory.rmdir()
                    moved.rename(directory)

    def references(self, query: str) -> list[str]:
        result = subprocess.run(
            [str(self.helper), "--asset-reference-v1"],
            input=f"{self.source.parent.as_posix()}\n{query}\n".encode(),
            capture_output=True,
            check=True,
            timeout=10,
        )
        self.assertEqual(result.stderr, b"")
        return result.stdout.decode().splitlines()

    def test_reference_search_returns_relative_supported_names_only(self) -> None:
        directory = self.source.parent / "models"
        directory.mkdir()
        (directory / "木.glb").touch()
        (directory / "notes.txt").touch()
        (directory / ".hidden.glb").touch()
        self.assertEqual(self.references(".GLB"), ["FILE models/木.glb", "OK"])
        self.assertEqual(self.references("test.wav"), ["FILE test.wav", "OK"])
        self.assertEqual(self.references("../"), ["OK"])

    @unittest.skipUnless(os.name == "nt", "Windows Hidden attribute fixture")
    def test_reference_search_skips_hidden_attributes(self) -> None:
        import ctypes
        import stat

        visible = self.source.parent / "visible.png"
        hidden = self.source.parent / "concealed.png"
        folder = self.source.parent / "concealed folder"
        visible.touch()
        hidden.touch()
        folder.mkdir()
        (folder / "nested.png").touch()
        set_attributes = ctypes.WinDLL("kernel32", use_last_error=True).SetFileAttributesW
        set_attributes.argtypes = [ctypes.c_wchar_p, ctypes.c_uint32]
        set_attributes.restype = ctypes.c_int
        for path in (hidden, folder):
            self.assertTrue(set_attributes(str(path), path.stat().st_file_attributes | stat.FILE_ATTRIBUTE_HIDDEN))
        self.assertEqual(self.references(".png"), ["FILE visible.png", "OK"])

    def test_reference_search_reports_incomplete_coverage_at_result_limit(self) -> None:
        for index in range(50):
            (self.source.parent / f"{index}.png").touch()
        lines = self.references(".png")
        self.assertEqual(len(lines), 41)
        self.assertEqual(lines[-1], "PARTIAL")

    @unittest.skipIf(os.name == "nt", "POSIX colon-bearing directory fixture")
    def test_existing_posix_directories_use_native_names(self) -> None:
        project = self.parent.parent / "Game: Demo"
        library = self.parent.parent / "Music: 2025"
        project.mkdir()
        library.mkdir()
        target = project / "song.wav"
        with self.subTest("asset destination ancestors"):
            process = self.start(self.source, target)
            self.read_snapshot(process)
            self.commit(process, b"OK\n")
            self.assertEqual(target.read_bytes(), self.data)
        self.parent = project
        with self.subTest("text project identity and external ancestors"):
            note = library / "note.md"
            process = self.start_text(note, 0)
            self.upload_text(process, b"")
            self.commit(process, b"OK\n")
            self.assertEqual(note.read_bytes(), b"")
        with self.subTest("confirmed reference root"):
            self.source = library / "test.wav"
            self.source.write_bytes(self.data)
            self.assertEqual(self.references(".wav"), ["FILE test.wav", "OK"])
        with self.subTest("portable project destination"):
            process = self.start(self.source, project / "nonportable: file.wav")
            self.assertEqual(process.communicate(timeout=5), (b"DESTINATION\n", b""))

    @unittest.skipIf(os.name == "nt", "POSIX FIFO and unprivileged symlink fixtures")
    def test_symlinks_fifos_and_renamed_destination_parents(self) -> None:
        linked_source = self.source.parent / "link.wav"
        linked_source.symlink_to(self.source)
        fifo = self.source.parent / "pipe.wav"
        os.mkfifo(fifo)
        linked_parent = self.parent.parent / "linked"
        linked_parent.symlink_to(self.source.parent, target_is_directory=True)
        (self.source.parent / "other").symlink_to(self.parent, target_is_directory=True)
        (self.parent / "outside.png").touch()
        self.assertEqual(self.references(".png"), ["OK"])
        self.assertEqual(self.references("link.wav"), ["OK"])
        for source, target, result in (
            (linked_source, self.target, b"SOURCE\n"),
            (fifo, self.target, b"SOURCE\n"),
            (linked_parent / self.source.name, self.target, b"SOURCE\n"),
            (self.source, linked_parent / self.target.name, b"DESTINATION\n"),
        ):
            process = self.start(source, target)
            self.assertEqual(process.communicate(timeout=5), (result, b""))
        process = self.start_text(linked_parent / "note.md", 0)
        self.assertEqual(process.communicate(timeout=5), (b"DESTINATION\n", b""))
        process = self.start(self.source, self.target)
        self.read_snapshot(process)
        other_directory = self.parent.with_name("moved")
        self.parent.rename(other_directory)
        self.parent.mkdir()
        self.commit(process, b"DESTINATION\n")
        self.assertEqual(list(other_directory.iterdir()), [other_directory / "outside.png"])
        self.assertFalse(self.target.exists())


if __name__ == "__main__":
    unittest.main()
