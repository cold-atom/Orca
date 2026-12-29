"""Real bounded ZIP/transaction and independent Godot restart acceptance."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import os
import shutil
import stat
import struct
import subprocess
import tempfile
import threading
import time
import unittest
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("package_release", ROOT / "scripts/package_release.py")
packaging = importlib.util.module_from_spec(spec)
spec.loader.exec_module(packaging)


def addon(path: Path, version: str, restart_marker: bool = False) -> None:
    path.mkdir(parents=True)
    (path / "plugin.cfg").write_text(f'[plugin]\nname="Orca"\nversion="{version}"\nscript="orca.gd"\n')
    script = "@tool\nextends EditorPlugin\n"
    if restart_marker:
        script += f'''\nfunc _enter_tree() -> void:
    var file := FileAccess.open("res://restart-marker.json", FileAccess.WRITE)
    file.store_string(JSON.stringify({{"version": "{version}", "pid": OS.get_process_id(), "display": DisplayServer.get_name()}}))
    file.close()
    call_deferred("_done")
func _done() -> void:
    get_tree().quit()
'''
    (path / "orca.gd").write_text(script)
    (path / "native").mkdir()
    (path / "native/credential_helper_linux.x86_64").write_bytes(b"synthetic-not-executed")


def install_archive(archive: Path, project: Path) -> None:
    with zipfile.ZipFile(archive) as reader:
        reader.extractall(project)


def finder_store(size: int = 32) -> bytes:
    # Synthetic Finder signature; the updater does not decode the directory DB.
    return struct.pack(">I4s", 1, b"Bud1") + bytes(size - 8)


def apple_double(entries: tuple[tuple[int, bytes], ...] = ((9, bytes(32)), (2, b""))) -> bytes:
    # Independently constructed RFC 1740 Appendix A/B header/entry records.
    offset = 26 + 12 * len(entries)
    descriptors, payload = bytearray(), bytearray()
    for entry_id, data in entries:
        descriptors.extend(struct.pack(">III", entry_id, offset, len(data)))
        payload.extend(data)
        offset += len(data)
    return struct.pack(">II16sH", 0x00051607, 0x00020000, b"Mac OS X        ", len(entries)) + descriptors + payload


class UpdateTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory(prefix="orca-update-test-", dir=os.environ.get("ORCA_TEST_TMPDIR"))
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)

    def windows_helper_catalog(self) -> str:
        # Use the tested executable from this source in a private APPDATA cache.
        name = "credential_helper_windows.x86_64.exe"
        binary = (ROOT / "addons/orca/native" / name).read_bytes()
        digest = hashlib.sha256(binary).hexdigest()
        cache = self.root / "config" / "Orca" / "native" / digest
        cache.mkdir(parents=True, exist_ok=True)
        (cache / name).write_bytes(binary)
        # Both worker rows precede/follow the credential row. Only the
        # credential binary is installed in the disposable cache.
        fixtures = {f"native/{prefix}_windows.x86_64.exe": binary
                    for prefix in ("analysis_worker", "credential_helper", "pdf_worker")}
        return json.dumps(packaging.helper_catalog(fixtures, "1.3.0", False))

    def archives(self, marker: bool = False, *, assets: bool = False, transport: bool = False) -> tuple[Path, Path, Path, dict]:
        old, new = self.root / "old", self.root / "new"
        addon(old, "1.3.0")
        addon(new, "1.4.0", marker)
        if transport and os.name == "nt":
            (old / "native_helpers.json").write_text(self.windows_helper_catalog(), encoding="utf-8")
        if assets:
            for source in (old, new):
                (source / "assets").mkdir()
                (source / "assets/reference.txt").write_bytes(b"release-owned asset\n")
        a, b = self.root / "old.zip", self.root / "new.zip"
        packaging.build(old, a)
        result = packaging.build(new, b)
        project = self.root / "project"
        project.mkdir()
        install_archive(a, project)
        (project / "project.godot").write_text('config_version=5\n[application]\nconfig/name="Updater fixture"\n[editor_plugins]\nenabled=PackedStringArray("res://addons/orca/plugin.cfg")\n')
        (project / "user-game.txt").write_bytes(b"unrelated project work")
        return project, a, b, result

    def godot(self, setup: dict) -> subprocess.CompletedProcess:
        binary = os.environ.get("GODOT_BIN")
        if not binary:
            self.skipTest("Set GODOT_BIN for actual Godot updater acceptance")
        env = {**os.environ, "ORCA_DISABLE_ACCOUNT_RESTORE": "1", "ORCA_DISABLE_UPDATE_CHECKS": "1", "ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS": "1",
               "XDG_CONFIG_HOME": str(self.root / "config"), "XDG_DATA_HOME": str(self.root / "data"), "XDG_CACHE_HOME": str(self.root / "cache")}
        if os.name == "nt":
            env.update(APPDATA=str(self.root / "config"), LOCALAPPDATA=str(self.root / "data"))
        # Match display-free CI even when these tests run on a developer desktop.
        # A mistakenly graphical relaunch must fail rather than masking the bug.
        env.pop("DISPLAY", None)
        env.pop("WAYLAND_DISPLAY", None)
        setup_path = self.root / "fixture-setup.json"
        setup = {**setup, "project": Path(setup["project"]).as_posix()}
        setup_path.write_text(json.dumps(setup), encoding="utf-8")
        result = subprocess.run(
            [binary, "--headless", "--path", str(ROOT), "--script", "res://tests/update_package_fixture.gd"],
            input=json.dumps({"setup_path": setup_path.as_posix()}) + "\n", text=True, capture_output=True, timeout=120, env=env,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotRegex(result.stdout + result.stderr, r"(?m)^(?:SCRIPT ERROR|ERROR|WARNING):")
        return result

    def inspect_trees(self, project: Path, cases: list[dict]) -> None:
        self.godot({"operation": "inspect-trees", "project": str(project), "cases": cases})

    def tree_case(self, tree: Path, label: str, success: bool, **extra) -> dict:
        return {"tree": str(tree), "label": label, "success": success,
                "hash": hashlib.sha256((tree / "update_manifest.json").read_bytes()).hexdigest(), **extra}

    def test_exact_ready_line_and_external_lock_ownership(self) -> None:
        project = self.root / "process-project"
        project.mkdir()
        if os.name == "nt":
            (project / "fixture-catalog.json").write_text(self.windows_helper_catalog(), encoding="utf-8")
        self.assertIn("Left fixture lock", self.godot({"operation": "leave-lock", "project": str(project)}).stdout)
        result = self.godot({"operation": "process-probe", "project": str(project), "live_pid": os.getpid()})
        self.assertIn("Update process verification: PASS", result.stdout)

    def test_finder_metadata_preserves_release_identity(self) -> None:
        project, _, _, _ = self.archives(assets=True)
        tree = project / "addons/orca"
        files = {
            ".DS_Store": finder_store(), ".localized": b"",
            "._orca.gd": apple_double(), "._assets": apple_double(((2, b""), (9, bytes(32)))),
            "._update_manifest.json": apple_double(),
            "assets/.DS_Store": finder_store(64), "assets/.localized": b"",
            "assets/._reference.txt": apple_double(((9, bytes(32)),)),
            "assets/reference.txt.import": b"generated Godot import metadata",
        }
        before_hash = hashlib.sha256((tree / "update_manifest.json").read_bytes()).hexdigest()
        for name, data in files.items():
            (tree / name).write_bytes(data)
        self.inspect_trees(project, [self.tree_case(tree, "root and nested Finder metadata with paired AppleDouble files/directories", True),
                                     self.tree_case(tree, "metadata cannot bypass a stale manifest hash", False, hash="0" * 64)])
        self.assertEqual(hashlib.sha256((tree / "update_manifest.json").read_bytes()).hexdigest(), before_hash)
        for name, data in files.items():
            self.assertEqual((tree / name).read_bytes(), data)

    def test_metadata_names_do_not_hide_local_additions(self) -> None:
        project, _, _, _ = self.archives(assets=True)
        source = project / "addons/orca"
        cases = []
        additions = {
            "owner-notes.txt": b"user work", ".hidden": b"user work",
            ".ds_store": finder_store(), ".DS_Store.gd": b"user work",
            ".localized.gd": b"user work", "._owner-notes.txt": apple_double(),
            "._native": apple_double(), "._.DS_Store": apple_double(),
            "assets/._missing.txt": apple_double(), "orca.gd.import.backup": b"user work",
            "missing.txt.import": b"unpaired import sidecar",
        }
        for name, data in additions.items():
            tree = self.root / f"addition-{len(cases)}"
            shutil.copytree(source, tree)
            (tree / name).write_bytes(data)
            cases.append(self.tree_case(tree, name, False))
        for name in ("local-folder", ".DS_Store", ".localized", "._assets"):
            tree = self.root / f"directory-{len(cases)}"
            shutil.copytree(source, tree)
            (tree / name).mkdir()
            (tree / name / ".DS_Store").write_bytes(finder_store())
            cases.append(self.tree_case(tree, "metadata cannot authorize directory " + name, False))
        self.inspect_trees(project, cases)
        for case, (name, data) in zip(cases, additions.items()):
            self.assertEqual((Path(case["tree"]) / name).read_bytes(), data)

    def test_apple_double_and_finder_content_is_validated(self) -> None:
        project, _, _, _ = self.archives(assets=True)
        source = project / "addons/orca"
        variants = {
            "arbitrary filename disguise": b"owner's source code",
            "truncated header": apple_double()[:25],
            "data fork": apple_double(((1, b"user data"), (9, bytes(32)))),
            "nonempty resource fork": apple_double(((9, bytes(32)), (2, b"user resource data"))),
            "unknown entry": apple_double(((9, bytes(32)), (42, b"user data"))),
            "duplicate entry": apple_double(((9, bytes(32)), (9, bytes(32)))),
            "missing Finder info": apple_double(((2, b""),)),
            "short Finder info": apple_double(((9, bytes(31)),)),
            "too many entries": apple_double(((9, bytes(32)), (2, b""), (3, b"name"))),
        }
        for label, offset, value in (("wrong magic", 0, 0x00051600), ("wrong version", 4, 0x00010000),
                                     ("entry overlaps header", 30, 0), ("entry outside file", 30, 0xFFFFFFFF),
                                     ("entry size outside file", 34, 0xFFFFFFFF)):
            data = bytearray(apple_double())
            struct.pack_into(">I", data, offset, value)
            variants[label] = bytes(data)
        cases = []
        for label, data in variants.items():
            tree = self.root / f"apple-{len(cases)}"
            shutil.copytree(source, tree)
            (tree / "._orca.gd").write_bytes(data)
            cases.append(self.tree_case(tree, label, False))
        for name, data in ((".DS_Store", b"local data"), (".DS_Store", finder_store()[:7]),
                           (".localized", b"local data")):
            tree = self.root / f"finder-{len(cases)}"
            shutil.copytree(source, tree)
            (tree / name).write_bytes(data)
            cases.append(self.tree_case(tree, "invalid " + name, False))
        self.inspect_trees(project, cases)

    def test_metadata_symlinks_remain_rejected(self) -> None:
        if os.name == "nt":
            self.skipTest("Symbolic-link fixture requires Unix link permissions")
        project, _, _, _ = self.archives(assets=True)
        source = project / "addons/orca"
        outside = self.root / "outside"
        outside.mkdir()
        (outside / "reference.txt").write_bytes(b"outside user work")
        cases = []
        for name in (".DS_Store", ".localized", "._orca.gd", "assets/._reference.txt"):
            tree = self.root / f"link-{len(cases)}"
            shutil.copytree(source, tree)
            (tree / name).symlink_to(outside / "reference.txt")
            cases.append(self.tree_case(tree, "metadata symlink " + name, False))
        tree = self.root / "linked-assets"
        shutil.copytree(source, tree)
        shutil.rmtree(tree / "assets")
        (tree / "assets").symlink_to(outside, target_is_directory=True)
        cases.append(self.tree_case(tree, "release directory symlink", False))
        self.inspect_trees(project, cases)
        self.assertEqual((outside / "reference.txt").read_bytes(), b"outside user work")

    def test_generated_metadata_shares_byte_limits(self) -> None:
        project, _, _, _ = self.archives(assets=True)
        source = project / "addons/orca"
        cases = []
        for name, data in ((".DS_Store", finder_store(128 * 1024 + 1)),
                           ("._orca.gd", apple_double(((9, bytes(128 * 1024)),))),
                           ("orca.gd.import", bytes(128 * 1024 + 1))):
            tree = self.root / f"oversized-{len(cases)}"
            shutil.copytree(source, tree)
            (tree / name).write_bytes(data)
            cases.append(self.tree_case(tree, "per-file cap " + name, False, error="metadata exceeds its limit"))
        folders = self.root / "aggregate-source"
        addon(folders, "1.3.0")
        for index in range(33):
            directory = folders / f"folder-{index}"
            directory.mkdir()
            (directory / "reference.txt").write_bytes(b"release-owned file")
        archive = self.root / "aggregate.zip"
        packaging.build(folders, archive)
        limit_project = self.root / "aggregate-project"
        limit_project.mkdir()
        install_archive(archive, limit_project)
        tree = limit_project / "addons/orca"
        for index in range(32):
            (tree / f"folder-{index}/.DS_Store").write_bytes(finder_store(128 * 1024))
            (tree / f"folder-{index}/reference.txt.import").write_bytes(bytes(128 * 1024))
        cases.append(self.tree_case(tree, "Finder and import metadata fit exactly 8 MiB together", True))
        overflow = self.root / "aggregate-overflow"
        shutil.copytree(tree, overflow)
        (overflow / "folder-32/.DS_Store").write_bytes(finder_store())
        cases.append(self.tree_case(overflow, "Finder and import metadata share the 8 MiB aggregate cap", False, error="aggregate limit"))
        self.inspect_trees(project, cases)

    def test_metadata_does_not_bypass_tree_entry_limit(self) -> None:
        source = self.root / "entry-source"
        addon(source, "1.3.0")
        for index in range(1100):
            directory = source / f"folder-{index}"
            directory.mkdir()
            (directory / "reference.txt").write_bytes(b"release-owned file")
        archive = self.root / "entries.zip"
        packaging.build(source, archive)
        project = self.root / "entry-project"
        project.mkdir()
        install_archive(archive, project)
        tree = project / "addons/orca"
        for index in range(1100):
            (tree / f"folder-{index}/.DS_Store").write_bytes(finder_store())
            (tree / f"folder-{index}/.localized").write_bytes(b"")
        self.inspect_trees(project, [self.tree_case(tree, "recognized metadata still counts toward 4096 tree entries", False, error="unrecognized")])

    def test_macos_metadata_install_and_rollback_preserve_bytes(self) -> None:
        project, _, archive, result = self.archives(assets=True)
        old_metadata = {".DS_Store": finder_store(), ".localized": b"", "._orca.gd": apple_double(),
                        "._assets": apple_double(), "assets/.DS_Store": finder_store(48),
                        "assets/._reference.txt": apple_double(), "assets/reference.txt.import": b"old Godot import"}
        stage_metadata = {".DS_Store": finder_store(40), "assets/.DS_Store": finder_store(56), ".localized": b""}
        post_metadata = {".DS_Store": finder_store(96), "._orca.gd": apple_double(), "assets/.DS_Store": finder_store(64)}
        for name, data in old_metadata.items():
            (project / "addons/orca" / name).write_bytes(data)
        self.godot({"operation": "metadata-roundtrip", "project": str(project), "archive": str(archive), "digest": result["sha256"],
                    "old_metadata": {name: data.hex() for name, data in old_metadata.items()},
                    "stage_metadata": {name: data.hex() for name, data in stage_metadata.items()},
                    "post_metadata": {name: data.hex() for name, data in post_metadata.items()},
                    "resource_fork": apple_double(((9, bytes(32)), (2, b"user-owned resource fork"))).hex()})
        for name, data in old_metadata.items():
            self.assertEqual((project / "addons/orca" / name).read_bytes(), data)
        for name, data in (stage_metadata | post_metadata).items():
            self.assertEqual((project / ".orca-update/staged" / name).read_bytes(), data)
        self.assertEqual((project / "user-game.txt").read_bytes(), b"unrelated project work")

    def test_deterministic_addon_manifest_and_permissions(self) -> None:
        source = self.root / "addon"
        addon(source, "1.4.0")
        (source / "asset.svg.import").write_text("generated")
        first, second = self.root / "first.zip", self.root / "second.zip"
        a = packaging.build(source, first)
        b = packaging.build(source, second)
        self.assertEqual(a, b)
        with zipfile.ZipFile(first) as archive:
            self.assertTrue(all(name.startswith("addons/orca/") for name in archive.namelist()))
            self.assertNotIn("addons/orca/asset.svg.import", archive.namelist())
            manifest = json.loads(archive.read("addons/orca/update_manifest.json"))
            self.assertEqual(manifest["version"], "1.4.0")
            for entry in manifest["files"]:
                data = archive.read("addons/orca/" + entry["path"])
                self.assertEqual(hashlib.sha256(data).hexdigest(), entry["sha256"])
            self.assertNotIn("addons/orca/native/credential_helper_linux.x86_64", archive.namelist())
            self.assertTrue(all(not entry["executable"] for entry in manifest["files"]))
        self.assertFalse((source / "update_manifest.json").exists())

    def test_packaging_refuses_bad_versions_symlinks_and_overwrite(self) -> None:
        source = self.root / "addon"
        addon(source, "1.4.0")
        with self.assertRaises(ValueError):
            packaging.build(source, self.root / "bad.zip", "1.5.0")
        (source / "linked.gd").symlink_to(source / "orca.gd")
        with self.assertRaises(ValueError):
            packaging.build(source, self.root / "link.zip")
        (source / "linked.gd").unlink()
        for name in (".DS_Store", ".localized", "._orca.gd"):
            (source / name).write_bytes(finder_store() if name == ".DS_Store" else apple_double())
            with self.assertRaises(ValueError):
                packaging.build(source, self.root / "metadata.zip")
            (source / name).unlink()
        packaging.build(source, self.root / "good.zip")
        with self.assertRaises(ValueError):
            packaging.build(source, self.root / "good.zip")

    def test_workspace_runtime_is_required_when_service_is_shipped(self) -> None:
        source = self.root / "addon"
        addon(source, "1.4.0")
        (source / "scripts").mkdir()
        (source / packaging.WORKSPACE_SERVICE).write_text("@tool\nextends Node\n")
        (source / "blender").mkdir()
        for index, present in enumerate((set(), {"blender/workspace_connector.py"}, {"blender/workspace_contract.py"})):
            with self.subTest(present=present):
                for name in packaging.WORKSPACE_RUNTIME:
                    path = source / name
                    if name in present:
                        path.write_text("# trusted synthetic fixture, never executed\n")
                    elif path.exists():
                        path.unlink()
                target = self.root / f"missing-{index}.zip"
                with self.assertRaisesRegex(ValueError, "Blender workspace runtime is incomplete"):
                    packaging.build(source, target, write_manifest=True)
                self.assertFalse(target.exists())
                self.assertFalse(target.with_suffix(".zip.sha256").exists())
                self.assertFalse((source / "update_manifest.json").exists())
        for name in packaging.WORKSPACE_RUNTIME:
            (source / name).write_text("# trusted synthetic fixture, never executed\n")
        archive = self.root / "complete.zip"
        packaging.build(source, archive)
        with zipfile.ZipFile(archive) as reader:
            manifest = json.loads(reader.read("addons/orca/update_manifest.json"))
            entries = {entry["path"]: entry for entry in manifest["files"]}
            for name in packaging.WORKSPACE_RUNTIME:
                self.assertIn(name, entries)
                self.assertFalse(entries[name]["executable"])
                self.assertEqual(reader.read("addons/orca/" + name), (source / name).read_bytes())

    def test_live_runtime_is_required_when_service_is_shipped(self) -> None:
        source = self.root / "addon"
        addon(source, "1.4.0")
        (source / "scripts").mkdir()
        (source / packaging.LIVE_SERVICE).write_text("@tool\nextends Node\n")
        (source / "blender").mkdir()
        for name in packaging.LIVE_RUNTIME:
            (source / name).write_text("# trusted synthetic fixture, never executed\n")
        for index, name in enumerate(sorted(packaging.LIVE_RUNTIME)):
            with self.subTest(missing=name):
                (source / name).unlink()
                target = self.root / f"missing-live-{index}.zip"
                with self.assertRaisesRegex(ValueError, "Blender live-authoring runtime is incomplete"):
                    packaging.build(source, target)
                self.assertFalse(target.exists())
                (source / name).write_text("# trusted synthetic fixture, never executed\n")

    def test_self_consistent_archive_cannot_omit_blender_dependencies(self) -> None:
        source = self.root / "addon"
        addon(source, "1.4.0")
        (source / "scripts").mkdir()
        (source / packaging.WORKSPACE_SERVICE).write_text("@tool\nextends Node\n")
        (source / packaging.LIVE_SERVICE).write_text("@tool\nextends Node\n")
        (source / "blender").mkdir()
        for name in packaging.LIVE_RUNTIME:
            (source / name).write_text("# trusted synthetic fixture, never executed\n")
        archive = self.root / "complete.zip"
        result = packaging.build(source, archive)
        with zipfile.ZipFile(archive) as reader:
            content = {name: reader.read(name) for name in reader.namelist()}
        bad = []
        for missing in ({name} for name in sorted(packaging.LIVE_RUNTIME)):
            manifest = json.loads(content["addons/orca/update_manifest.json"])
            manifest["files"] = [entry for entry in manifest["files"] if entry["path"] not in missing]
            destination = self.root / f"incomplete-{len(bad)}.zip"
            with zipfile.ZipFile(destination, "w", compression=zipfile.ZIP_DEFLATED) as writer:
                for name, data in content.items():
                    if name.removeprefix("addons/orca/") in missing:
                        continue
                    writer.writestr(name, json.dumps(manifest).encode() if name.endswith("/update_manifest.json") else data)
            bad.append(str(destination))
        project = self.root / "project"
        project.mkdir()
        self.godot({"operation": "workspace-validation", "project": str(project), "archive": str(archive), "digest": result["sha256"], "version": result["version"], "bad_archives": bad})

    def test_real_godot_archive_install_and_rollback(self) -> None:
        project, _, archive, result = self.archives()
        bad = []
        for name in ["addons/orca/../../user-game.txt", "addons/orca/NUL.gd", "other/file.gd",
                     "addons/orca/.DS_Store", "addons/orca/.localized", "addons/orca/._orca.gd", "__MACOSX/._orca.gd"]:
            path = self.root / f"bad-{len(bad)}.zip"
            with zipfile.ZipFile(path, "w") as writer:
                writer.writestr(name, b"bad")
            bad.append(str(path))
        duplicate = self.root / "duplicate.zip"
        with zipfile.ZipFile(duplicate, "w") as writer:
            writer.writestr("addons/orca/Orca.gd", b"a")
            writer.writestr("addons/orca/orca.gd", b"b")
        bad.append(str(duplicate))
        for kind in ["expanded", "encrypted", "symlink", "header"]:
            data = bytearray(archive.read_bytes())
            central = data.index(b"PK\x01\x02")
            if kind == "expanded":
                struct.pack_into("<I", data, central + 24, 129 * 1024 * 1024)
            elif kind == "encrypted":
                struct.pack_into("<H", data, central + 8, 1)
            elif kind == "symlink":
                struct.pack_into("<I", data, central + 38, (stat.S_IFLNK | 0o777) << 16)
            else:
                struct.pack_into("<I", data, 18, 100000)
            path = self.root / f"{kind}.zip"
            path.write_bytes(data)
            bad.append(str(path))
        self.godot({"project": str(project), "archive": str(archive), "digest": result["sha256"], "bad_archives": bad})
        self.assertEqual((project / "user-game.txt").read_bytes(), b"unrelated project work")

    def test_legacy_bundled_helper_survives_guarded_rollback(self) -> None:
        project, old, new, result = self.archives()
        legacy_name = "addons/orca/native/credential_helper_linux.x86_64"
        legacy_bytes = b"old-reviewed-helper-never-executed"
        with zipfile.ZipFile(old) as reader:
            files = {name: reader.read(name) for name in reader.namelist()}
        manifest = json.loads(files["addons/orca/update_manifest.json"])
        manifest["files"].append({"path": legacy_name.removeprefix("addons/orca/"), "size": len(legacy_bytes), "sha256": hashlib.sha256(legacy_bytes).hexdigest(), "executable": True})
        files["addons/orca/update_manifest.json"] = json.dumps(manifest).encode()
        files[legacy_name] = legacy_bytes
        with zipfile.ZipFile(old, "w", compression=zipfile.ZIP_DEFLATED) as writer:
            for name, data in files.items():
                info = zipfile.ZipInfo(name)
                info.compress_type = zipfile.ZIP_DEFLATED
                info.create_system = 3
                info.external_attr = (stat.S_IFREG | (0o755 if name == legacy_name else 0o644)) << 16
                writer.writestr(info, data)
        install_archive(old, project)
        (project / legacy_name).chmod(0o755)
        self.godot({"project": str(project), "archive": str(new), "digest": result["sha256"], "bad_archives": []})
        self.assertEqual((project / legacy_name).read_bytes(), legacy_bytes)

    def test_actual_repository_release_package(self) -> None:
        archive = self.root / "repository.zip"
        result = packaging.build(ROOT / "addons/orca", archive)
        with zipfile.ZipFile(archive) as reader:
            for name in packaging.WORKSPACE_RUNTIME:
                self.assertEqual(reader.read("addons/orca/" + name), (ROOT / "addons/orca" / name).read_bytes())
        project = self.root / "validation-project"
        project.mkdir()
        self.godot({"operation": "validate", "project": str(project), "archive": str(archive), "digest": result["sha256"], "version": result["version"]})

    def test_failed_and_cancelled_downloads_preserve_installation(self) -> None:
        base = self.root
        for kind in ("checksum", "redirect", "disconnect", "cancel", "handoff"):
            with self.subTest(kind=kind):
                self.root = base / kind
                self.root.mkdir()
                project, _, archive, package = self.archives(transport=True)
                release = {
                    "draft": False, "prerelease": False, "tag_name": "v1.4.0",
                    "assets": [{"name": "orca-v1.4.0.zip", "size": package["size"], "digest": "sha256:" + ("0" * 64 if kind == "checksum" else package["sha256"]),
                                "browser_download_url": "https://github.com/cold-atom/Orca/releases/download/v1.4.0/orca-v1.4.0.zip"}],
                }

                class Handler(BaseHTTPRequestHandler):
                    def log_message(self, *_args): pass
                    def do_GET(self):
                        if self.path == "/download" and kind == "redirect":
                            self.send_response(302)
                            self.send_header("Location", "https://attacker.example/package.zip")
                            self.send_header("Content-Length", "0")
                            self.end_headers()
                            return
                        data = json.dumps(release).encode() if self.path == "/latest" else archive.read_bytes()
                        self.send_response(200)
                        self.send_header("Content-Length", str(len(data)))
                        self.end_headers()
                        if self.path != "/latest" and kind == "disconnect":
                            self.wfile.write(data[:10])
                            self.close_connection = True
                        else:
                            if self.path != "/latest" and kind == "cancel":
                                time.sleep(0.5)
                            try: self.wfile.write(data)
                            except (BrokenPipeError, ConnectionResetError): pass

                server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
                thread = threading.Thread(target=server.serve_forever, daemon=True)
                thread.start()
                try:
                    operation = {"cancel": "cancel-download", "handoff": "abandon-handoff"}.get(kind, "download-failure")
                    self.godot({"project": str(project), "origin": f"http://127.0.0.1:{server.server_port}", "operation": operation})
                    self.assertEqual((project / "user-game.txt").read_bytes(), b"unrelated project work")
                finally:
                    server.shutdown()
                    server.server_close()
                    thread.join()
        self.root = base

    def test_real_download_handoff_wait_exit_replace_restart(self) -> None:
        project, _, archive, package = self.archives(marker=True, transport=True)
        if os.name == "nt":
            entries = json.loads((project / "addons/orca/native_helpers.json").read_text(encoding="utf-8"))["helpers"]
            pin = next(entry for entry in entries if entry["asset"] == "credential_helper_windows.x86_64.exe")
            cached = self.root / "config" / "Orca" / "native" / pin["sha256"] / pin["asset"]
            original = cached.read_bytes()
            cached.write_bytes(original[:-1] + bytes([original[-1] ^ 1]))
            stopped = self.godot({"project": str(project), "operation": "unavailable-windows-helper"})
            self.assertIn("Unavailable Windows helper: PASS", stopped.stdout)
            cached.write_bytes(original)
        metadata = {".DS_Store": finder_store(), ".localized": b"", "._orca.gd": apple_double()}
        for name, data in metadata.items():
            (project / "addons/orca" / name).write_bytes(data)
        events = []
        release = {
            "draft": False, "prerelease": False, "tag_name": "v1.4.0",
            "assets": [{"name": "orca-v1.4.0.zip", "size": package["size"], "digest": "sha256:" + package["sha256"],
                        "browser_download_url": "https://github.com/cold-atom/Orca/releases/download/v1.4.0/orca-v1.4.0.zip"}],
        }

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_args): pass
            def do_GET(self):
                events.append((self.path, dict(self.headers)))
                if self.path == "/download":
                    self.send_response(302)
                    self.send_header("Location", "https://release-assets.githubusercontent.com/fixture/package.zip?sig=synthetic")
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                    return
                data = json.dumps(release).encode() if self.path == "/latest" else archive.read_bytes()
                self.send_response(200)
                self.send_header("Content-Length", str(len(data)))
                self.send_header("Content-Type", "application/json" if self.path == "/latest" else "application/octet-stream")
                self.end_headers()
                self.wfile.write(data)

        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            self.godot({"project": str(project), "origin": f"http://127.0.0.1:{server.server_port}", "operation": "roundtrip"})
            marker = project / "restart-marker.json"
            deadline = time.monotonic() + 90
            while not marker.exists() and time.monotonic() < deadline:
                time.sleep(0.1)
            diagnostics = {name: (project / ".orca-update" / name).read_text() if (project / ".orca-update" / name).exists() else "missing" for name in ("worker.json", "result.json", "transaction.json")}
            self.assertTrue(marker.exists(), "Independent updater did not reopen the new addon: " + str(diagnostics))
            receipt = json.loads(marker.read_text())
            self.assertEqual(receipt["version"], "1.4.0")
            self.assertEqual(receipt["display"], "headless")
            self.assertGreater(receipt["pid"], 0)
            # Wait for the fixture's newly opened editor to finish teardown.
            time.sleep(2)
            manifest = json.loads((project / "addons/orca/update_manifest.json").read_text())
            backup = json.loads((project / ".orca-update/backup/update_manifest.json").read_text())
            self.assertEqual(manifest["version"], "1.4.0")
            self.assertEqual(backup["version"], "1.3.0")
            self.assertFalse((project / ".orca-update/lock").exists(), "Independent updater left its owned lock behind")
            self.assertEqual((project / "user-game.txt").read_bytes(), b"unrelated project work")
            for name, data in metadata.items():
                self.assertEqual((project / ".orca-update/backup" / name).read_bytes(), data)
                self.assertFalse((project / "addons/orca" / name).exists())
            self.assertFalse((project / "addons/orca/native/credential_helper_linux.x86_64").exists())
            self.assertEqual([path for path, _ in events], ["/latest", "/download", "/cdn"])
            self.assertTrue(all("Authorization" not in headers for _, headers in events))
        finally:
            server.shutdown()
            server.server_close()
            thread.join()


if __name__ == "__main__":
    unittest.main()
