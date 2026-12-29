"""Release assembly checks; synthetic headers do not stand in for native execution."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import os
import re
import stat
import struct
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("package_release", ROOT / "scripts/package_release.py")
packaging = importlib.util.module_from_spec(spec)
spec.loader.exec_module(packaging)

ISOLATED_SCRIPTS = (
    "file_references",
    "file_reference_snapshots",
    "isolated_job_preview",
    "isolated_job_proposal",
    "isolated_job_review_card",
    "isolated_resource_catalog",
    "isolated_resource_proposal",
    "isolated_tools_panel",
)
ISOLATED_EDITOR_FILES = tuple(f"scripts/{name}.gd{suffix}" for name in ISOLATED_SCRIPTS for suffix in ("", ".uid"))
ISOLATED_PYTHON_FILES = ("native/file_reference_snapshots.py",) + tuple(
    f"native/isolated_{name}.py" for name in ("bridge", "results", "runtime", "resources")
)


def headers(prefix: str = "credential_helper") -> dict[str, bytes]:
    linux = bytearray(64)
    linux[:6] = b"\x7fELF\x02\x01"
    struct.pack_into("<HH", linux, 16, 3, 62)
    windows = bytearray(128)
    windows[:2] = b"MZ"
    struct.pack_into("<I", windows, 60, 64)
    windows[64:68] = b"PE\0\0"
    struct.pack_into("<H", windows, 68, 0x8664)
    result = {f"native/{prefix}_linux.x86_64": bytes(linux), f"native/{prefix}_windows.x86_64.exe": bytes(windows)}
    for architecture, cpu in (("arm64", 0x100000C), ("x86_64", 0x1000007)):
        macos = bytearray(64)
        macos[:4] = b"\xcf\xfa\xed\xfe"
        struct.pack_into("<I", macos, 4, cpu)
        struct.pack_into("<I", macos, 12, 2)
        result[f"native/{prefix}_macos.{architecture}"] = bytes(macos)
    return result


class NativePackagingTests(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory(prefix="orca-native-package-", dir=os.environ.get("ORCA_TEST_TMPDIR"))
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.source = self.root / "addon"
        (self.source / "native").mkdir(parents=True)
        (self.source / "plugin.cfg").write_text('[plugin]\nname="Orca"\nversion="1.4.0"\nscript="orca.gd"\n')
        (self.source / "orca.gd").write_text("@tool\nextends EditorPlugin\n")
        self.helpers = {**headers(), **headers("analysis_worker")}
        for name, data in self.helpers.items():
            (self.source / name).write_bytes(data)
        self.analysis_notices = b"Fixture notices for separate analysis worker distribution."
        (self.source / packaging.ANALYSIS_NOTICES).write_bytes(self.analysis_notices)

    def test_binary_free_zip_pins_separately_published_assets(self) -> None:
        archive = self.root / "complete.zip"
        assets = self.root / "assets"
        analysis_sources = {
            "native/analysis/main.go": b"package main\n",
            "native/analysis/go.mod": b"module fixture\n",
            "native/analysis/go.sum": b"fixture example\n",
            "native/analysis/guest/probe.py": b'print("WASI fixture")\n',
        }
        for name, data in analysis_sources.items():
            path = self.source / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        packaging.build(self.source, archive, require_platform_helpers=True, write_manifest=True, helper_assets=assets)
        with zipfile.ZipFile(archive) as reader:
            manifest = reader.read("addons/orca/update_manifest.json")
            self.assertEqual(manifest, (self.source / packaging.MANIFEST).read_bytes())
            entries = {entry["path"]: entry for entry in json.loads(manifest)["files"]}
            catalog_bytes = reader.read("addons/orca/native_helpers.json")
            self.assertEqual(catalog_bytes, (self.source / packaging.HELPER_CATALOG).read_bytes())
            catalog = json.loads(catalog_bytes)
            self.assertEqual(catalog["format"], "orca-native-helpers-v1")
            self.assertEqual(catalog["version"], "1.4.0")
            descriptors = {item["asset"]: item for item in catalog["helpers"]}
            self.assertEqual(len(descriptors), 8)
            for name, data in self.helpers.items():
                self.assertNotIn("addons/orca/" + name, reader.namelist())
                self.assertNotIn(name, entries)
                descriptor = descriptors[Path(name).name]
                platform, architecture = Path(name).name.split("_", 2)[2].removesuffix(".exe").split(".")
                self.assertEqual((descriptor["platform"], descriptor["architecture"]), (platform, architecture))
                self.assertEqual((assets / descriptor["asset"]).read_bytes(), data)
                self.assertEqual(descriptor["sha256"], hashlib.sha256(data).hexdigest())
                self.assertEqual(descriptor["size"], len(data))
            for name, data in analysis_sources.items():
                self.assertEqual(reader.read("addons/orca/" + name), data)
                self.assertEqual(entries[name]["sha256"], hashlib.sha256(data).hexdigest())
            self.assertEqual(reader.read("addons/orca/" + packaging.ANALYSIS_NOTICES), self.analysis_notices)
            self.assertEqual((assets / Path(packaging.ANALYSIS_NOTICES).name).read_bytes(), self.analysis_notices)
            for item in reader.infolist():
                self.assertEqual(stat.S_IMODE(item.external_attr >> 16), 0o644)
                self.assertFalse(packaging.native_binary(reader.read(item)))
            self.assertTrue(all(not item["executable"] for item in entries.values()))
            self.assertNotIn(packaging.MANIFEST, entries)
        # Regenerate a previously committed manifest after bytes change, explicitly.
        (self.source / "orca.gd").write_text("@tool\nextends EditorPlugin\n# revised release\n")
        packaging.build(self.source, self.root / "revised.zip", require_platform_helpers=True, write_manifest=True, helper_assets=self.root / "revised-assets")
        self.assertNotEqual(manifest, (self.source / packaging.MANIFEST).read_bytes())

    def test_every_missing_platform_blocks_release_without_writing_manifest(self) -> None:
        for missing, data in self.helpers.items():
            with self.subTest(missing=missing):
                (self.source / missing).unlink()
                archive = self.root / "missing.zip"
                error = "Incomplete analysis worker platform set" if missing in packaging.ANALYSIS_WORKERS else "Missing required platform helpers"
                with self.assertRaisesRegex(ValueError, error):
                    packaging.build(self.source, archive, require_platform_helpers=True, write_manifest=True, helper_assets=self.root / "assets")
                self.assertFalse(archive.exists())
                self.assertFalse((self.source / packaging.MANIFEST).exists())
                (self.source / missing).write_bytes(data)
        for name in packaging.ANALYSIS_WORKERS:
            (self.source / name).unlink()
        with self.assertRaisesRegex(ValueError, "Incomplete analysis worker platform set"):
            packaging.build(self.source, self.root / "no-analysis.zip", require_platform_helpers=True, helper_assets=self.root / "no-analysis")

    def copy_isolated_components(self) -> None:
        for name in ISOLATED_EDITOR_FILES + ISOLATED_PYTHON_FILES:
            destination = self.source / name
            destination.parent.mkdir(exist_ok=True)
            destination.write_bytes((ROOT / "addons/orca" / name).read_bytes())

    def assert_isolated_build_rejected(self, error: str) -> None:
        archive = self.root / "rejected.zip"
        assets = self.root / "rejected-assets"
        with self.assertRaisesRegex(ValueError, error):
            packaging.build(self.source, archive, require_platform_helpers=True,
                            write_manifest=True, helper_assets=assets)
        self.assertFalse(archive.exists())
        self.assertFalse(archive.with_suffix(".zip.sha256").exists())
        self.assertFalse(assets.exists())
        self.assertFalse((self.source / packaging.MANIFEST).exists())
        self.assertFalse((self.source / packaging.HELPER_CATALOG).exists())

    def test_isolated_runtime_package_records_every_component_as_source(self) -> None:
        self.copy_isolated_components()
        archive = self.root / "complete.zip"
        result = packaging.build(self.source, archive, version="1.4.0")
        with zipfile.ZipFile(archive) as reader:
            manifest = json.loads(reader.read("addons/orca/" + packaging.MANIFEST))
            self.assertEqual((manifest["version"], manifest["min_godot"]), ("1.4.0", "4.7.2"))
            entries = {entry["path"]: entry for entry in manifest["files"]}
            self.assertEqual(len(entries), result["files"])
            self.assertEqual(set(reader.namelist()), {"addons/orca/" + name for name in (*entries, packaging.MANIFEST)})
            for name in ISOLATED_EDITOR_FILES + ISOLATED_PYTHON_FILES:
                with self.subTest(name=name):
                    data = (self.source / name).read_bytes()
                    info = reader.getinfo("addons/orca/" + name)
                    self.assertEqual(reader.read(info), data)
                    self.assertEqual(stat.S_IMODE(info.external_attr >> 16), 0o644)
                    self.assertEqual(entries[name], {
                        "path": name, "size": len(data), "sha256": hashlib.sha256(data).hexdigest(),
                        "executable": False,
                    })
        self.assertEqual(result["sha256"], hashlib.sha256(archive.read_bytes()).hexdigest())
        self.assertEqual(archive.with_suffix(".zip.sha256").read_text(), f'{result["sha256"]}  {archive.name}\n')

    def test_each_missing_isolated_component_stops_packaging(self) -> None:
        self.copy_isolated_components()
        for name in ISOLATED_EDITOR_FILES + ISOLATED_PYTHON_FILES:
            with self.subTest(name=name):
                path = self.source / name
                original = path.read_bytes()
                path.unlink()
                try:
                    self.assert_isolated_build_rejected("Isolated runtime is incomplete: .*" + re.escape(name))
                finally:
                    path.write_bytes(original)

    def test_legacy_package_works_but_a_stripped_referenced_runtime_does_not(self) -> None:
        packaging.build(self.source, self.root / "legacy.zip")
        consumer = self.source / "scripts/agent_controller.gd"
        consumer.parent.mkdir()
        for name in ISOLATED_SCRIPTS:
            with self.subTest(name=name):
                consumer.write_text(f'const Component = preload("res://addons/orca/scripts/{name}.gd")\n')
                self.assert_isolated_build_rejected("Isolated runtime is incomplete")

    def test_isolated_runtime_package_requires_the_exact_pinned_sources(self) -> None:
        self.copy_isolated_components()
        for name in ISOLATED_PYTHON_FILES:
            with self.subTest(name=name):
                path = self.source / name
                original = path.read_bytes()
                path.write_bytes(original + b"\n")
                self.assert_isolated_build_rejected("Missing or mismatched")
                path.write_bytes(original)

    def test_isolated_pin_must_be_a_unique_source_declaration(self) -> None:
        self.copy_isolated_components()
        client = self.source / packaging.SNAPSHOT_CLIENT
        broker = self.source / packaging.SNAPSHOT_BROKER
        client_source, broker_source = client.read_bytes(), broker.read_bytes()
        digest = hashlib.sha256(broker_source).hexdigest().encode()
        with self.subTest("second client pin"):
            client.write_bytes(client_source + b'\nconst BROKER_SHA256 := "' + b"0" * 64 + b'"\n')
            self.assert_isolated_build_rejected("Missing or mismatched file reference broker")
        with self.subTest("wrong broker path"):
            client.write_bytes(client_source.replace(b"native/file_reference_snapshots.py", b"native/other.py"))
            self.assert_isolated_build_rejected("Missing or mismatched file reference broker")
        with self.subTest("second module pin"):
            modified = broker_source + b'\nRUNTIME_PIN: str = "' + b"0" * 64 + b'"\n'
            broker.write_bytes(modified)
            client.write_bytes(client_source.replace(digest, hashlib.sha256(modified).hexdigest().encode()))
            self.assert_isolated_build_rejected("RUNTIME_PIN")

    def test_isolated_runtime_and_dependency_catalog_must_agree_on_version(self) -> None:
        self.copy_isolated_components()
        catalog = self.source / "scripts/isolated_resource_catalog.gd"
        changed, count = re.subn(rb'("requires_version": )"[^"]+"', rb'\1"0.0.0"', catalog.read_bytes())
        self.assertGreater(count, 0)
        catalog.write_bytes(changed)
        self.assert_isolated_build_rejected("Isolated Python runtime version")

    def test_wrong_native_format_architecture_and_truncated_pe_are_rejected(self) -> None:
        good = self.helpers
        for name in good:
            bad = {**good, name: b"not a native executable"}
            with self.subTest(name=name), self.assertRaises(ValueError):
                packaging.validate_platform_helpers(bad)
        bad = {**good, "native/analysis_worker_macos.arm64": good["native/analysis_worker_macos.x86_64"]}
        with self.assertRaises(ValueError):
            packaging.validate_platform_helpers(bad)
        for offset in (0, 127, 0xFFFFFFFF):
            broken = bytearray(good["native/credential_helper_windows.x86_64.exe"])
            struct.pack_into("<I", broken, 60, offset)
            with self.assertRaises(ValueError):
                packaging.validate_platform_helpers({**good, "native/credential_helper_windows.x86_64.exe": bytes(broken)})

    def test_unknown_helper_names_and_in_addon_output_are_rejected(self) -> None:
        for component, name in (("credential helper", "credential_helper_macos.aarch64"),
                                ("analysis worker", "analysis_worker_linux.arm64")):
            path = self.source / "native" / name
            path.write_bytes(b"wrong filename")
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "Unknown " + component + " filename"):
                packaging.build(self.source, self.root / "wrong.zip")
            path.unlink()
        with self.assertRaisesRegex(ValueError, "outside the source addon"):
            packaging.build(self.source, self.source / "release.zip", write_manifest=True)
        self.assertFalse((self.source / "release.zip").exists())

    def test_extensionless_and_disguised_native_files_are_rejected(self) -> None:
        for name, data in [
            ("hidden-tool", headers()["native/credential_helper_linux.x86_64"]),
            ("asset.png", b"MZ" + bytes(64)),
            ("extra.dll", b"not text source"),
            ("native/isolated_runtime.pyc", b"Python bytecode is not source"),
            ("native/runtime.dat", b"\0asm\x01\0\0\0"),
            ("native/analysis/guest/python.wasm", b"\0asm\x01\0\0\0"),
        ]:
            path = self.source / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "Compiled files"):
                packaging.build(self.source, self.root / "bad.zip")
            path.unlink()

    def test_plain_packaging_excludes_helpers_and_official_packaging_requires_assets(self) -> None:
        archive = self.root / "plain.zip"
        packaging.build(self.source, archive)
        with zipfile.ZipFile(archive) as reader:
            for name in self.helpers:
                self.assertNotIn("addons/orca/" + name, reader.namelist())
        with self.assertRaisesRegex(ValueError, "separate --helper-assets"):
            packaging.build(self.source, self.root / "official.zip", require_platform_helpers=True)
        with self.assertRaisesRegex(ValueError, "outside the addon"):
            packaging.build(self.source, self.root / "inside.zip", helper_assets=self.source / "assets")

    def test_partial_developer_catalog_and_no_overwrite(self) -> None:
        for name in self.helpers:
            if name != "native/analysis_worker_linux.x86_64":
                (self.source / name).unlink()
        assets = self.root / "assets"
        packaging.build(self.source, self.root / "local.zip", helper_assets=assets)
        with zipfile.ZipFile(self.root / "local.zip") as reader:
            catalog = json.loads(reader.read("addons/orca/native_helpers.json"))
            self.assertEqual([item["asset"] for item in catalog["helpers"]], ["analysis_worker_linux.x86_64"])
        with self.assertRaisesRegex(ValueError, "overwrite an existing helper"):
            packaging.build(self.source, self.root / "again.zip", helper_assets=assets)

    def test_pinned_source_catalog_cannot_silently_change(self) -> None:
        packaging.build(self.source, self.root / "first.zip", helper_assets=self.root / "assets", require_platform_helpers=True, write_manifest=True)
        helper = self.source / "native/credential_helper_linux.x86_64"
        helper.write_bytes(helper.read_bytes() + b"rebuild")
        with self.assertRaisesRegex(ValueError, "Source helper catalog differs"):
            packaging.build(self.source, self.root / "changed.zip", helper_assets=self.root / "changed-assets", require_platform_helpers=True)
        self.assertFalse((self.root / "changed.zip").exists())

    def test_plain_packaging_preserves_only_a_version_matched_source_catalog(self) -> None:
        for name in packaging.ANALYSIS_WORKERS:
            (self.source / name).unlink()
        packaging.build(self.source, self.root / "first.zip", helper_assets=self.root / "assets", write_manifest=True)
        path = self.source / packaging.HELPER_CATALOG
        original = path.read_bytes()
        archive = self.root / "plain.zip"
        packaging.build(self.source, archive)
        with zipfile.ZipFile(archive) as reader:
            self.assertEqual(reader.read("addons/orca/" + packaging.HELPER_CATALOG), original)
        path.write_bytes(original.replace(b'"1.4.0"', b'"1.3.0"'))
        with self.assertRaisesRegex(ValueError, "Source helper catalog.*version"):
            packaging.build(self.source, self.root / "wrong-catalog.zip")
        self.assertFalse((self.root / "wrong-catalog.zip").exists())

    def test_manifest_version_must_match_quoted_plugin_metadata(self) -> None:
        config = self.source / "plugin.cfg"
        config.write_bytes(config.read_bytes().replace(b'"1.4.0"', b'1.4.0'))
        archive = self.root / "invalid-version.zip"
        with self.assertRaisesRegex(ValueError, "Stable release version must match plugin.cfg"):
            packaging.build(self.source, archive, version="1.4.0")
        self.assertFalse(archive.exists())

    def test_pdf_worker_assets_and_required_notices(self) -> None:
        fixtures = headers("pdf_worker")
        linux = "native/pdf_worker_linux.x86_64"
        scripts = self.source / "scripts"
        scripts.mkdir()
        (scripts / "pdf_attachment_worker.gd").write_text("extends RefCounted\n")
        with self.assertRaisesRegex(ValueError, "Incomplete PDF worker platform set"):
            packaging.build(self.source, self.root / "no-pdf.zip", require_platform_helpers=True, helper_assets=self.root / "no-pdf")
        # The optional PDF component has its own transfer limit; addon files'
        # and the credential bridge's individual caps are unchanged.
        fixtures[linux] += bytes(packaging.MAX_FILE)
        for name, data in fixtures.items():
            (self.source / name).write_bytes(data)
        with self.assertRaisesRegex(ValueError, "third-party notices"):
            packaging.build(self.source, self.root / "missing.zip", require_platform_helpers=True, helper_assets=self.root / "missing")
        notices = b"Fixture notices for the separate PDF worker distribution."
        (self.source / packaging.PDF_NOTICES).write_bytes(notices)
        asset = self.source / linux
        asset.unlink()
        with self.assertRaisesRegex(ValueError, "Incomplete PDF worker platform set"):
            packaging.build(self.source, self.root / "partial.zip", require_platform_helpers=True, helper_assets=self.root / "partial")
        asset.write_bytes(fixtures[linux])
        archive = self.root / "pdf.zip"
        published = self.root / "assets"
        packaging.build(self.source, archive, require_platform_helpers=True, helper_assets=published)
        with zipfile.ZipFile(archive) as reader:
            self.assertEqual(reader.read("addons/orca/" + packaging.PDF_NOTICES), notices)
            catalog = json.loads(reader.read("addons/orca/" + packaging.HELPER_CATALOG))
            self.assertEqual(len(catalog["helpers"]), 12)
            descriptors = {item["asset"]: item for item in catalog["helpers"]}
            for name, data in fixtures.items():
                self.assertNotIn("addons/orca/" + name, reader.namelist())
                descriptor = descriptors[Path(name).name]
                platform, architecture = Path(name).name.removeprefix("pdf_worker_").removesuffix(".exe").split(".")
                self.assertEqual((descriptor["platform"], descriptor["architecture"]), (platform, architecture))
                self.assertEqual(descriptor["sha256"], hashlib.sha256(data).hexdigest())
                self.assertEqual((published / Path(name).name).read_bytes(), data)
            self.assertEqual((published / Path(packaging.PDF_NOTICES).name).read_bytes(), notices)

    def test_analysis_worker_has_its_own_size_cap_and_requires_notices(self) -> None:
        name = "native/analysis_worker_linux.x86_64"
        worker = self.source / name
        archive = self.root / "analysis.zip"
        assets = self.root / "analysis-assets"
        notices = self.source / packaging.ANALYSIS_NOTICES
        for missing in (None, b"", b" \n"):
            if missing is None:
                notices.unlink()
            else:
                notices.write_bytes(missing)
            with self.subTest(notices=missing), self.assertRaisesRegex(ValueError, "Analysis worker redistribution requires its third-party notices"):
                packaging.build(self.source, archive, require_platform_helpers=True, helper_assets=assets)
            self.assertFalse(archive.exists())
            self.assertFalse(assets.exists())
        notices.write_bytes(self.analysis_notices)
        with worker.open("r+b") as stream:
            stream.truncate(packaging.MAX_ANALYSIS_WORKER + 1)
        with self.assertRaisesRegex(ValueError, "bounded file/count/size contract"):
            packaging.build(self.source, archive, require_platform_helpers=True, helper_assets=assets)
        with worker.open("r+b") as stream:
            stream.truncate(packaging.MAX_ANALYSIS_WORKER)
        packaging.build(self.source, archive, require_platform_helpers=True, helper_assets=assets)
        self.assertEqual((assets / worker.name).stat().st_size, 32 * 1024 * 1024)


if __name__ == "__main__":
    unittest.main()
