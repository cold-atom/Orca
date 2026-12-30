#!/usr/bin/env python3
"""Run selected editor cases in a normal editor with disposable project/XDG state."""

from __future__ import annotations

import argparse
import configparser
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import random
import re
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import time
import wave
import zipfile
import zlib

from fixtures.pdf_fixture import dense_handover_pages, sample_pdf, text_pdf
from fixtures.asset_attachment_fixture import build_fixtures as build_asset_fixtures
from media_worker_test import CLIP, generate_fixtures as generate_media_fixtures


ROOT = Path(__file__).resolve().parents[1]
CASES = {
    "configured_command_editor_test.gd": ["startup_verification_editor_test.gd", "fixtures/configured_command_fixture.py"],
    "disk_helper_editor_test.gd": ["startup_verification_editor_test.gd"],
    "project_files_editor_test.gd": ["startup_verification_editor_test.gd", "fixtures/project_file_uid_probe.gd"],
    "asset_cleanup_editor_test.gd": ["startup_verification_editor_test.gd"],
    "image_placement_editor_test.gd": ["startup_verification_editor_test.gd"],
    "local_asset_import_editor_test.gd": ["startup_verification_editor_test.gd"],
    "platformer_exit_editor_test.gd": ["platformer_exit_runtime_test.gd", "startup_verification_editor_test.gd", "fixtures/startup_check_game.gd", "fixtures/startup_check_game.tscn", "fixtures/startup_check_menu.tscn"],
    "cloud_context_editor_test.gd": ["scene_instance_editor_test.gd", "scene_instance_runtime_test.gd", "startup_verification_editor_test.gd", "fixtures/startup_check_game.gd", "fixtures/startup_check_game.tscn", "fixtures/startup_check_menu.tscn"],
    "analytics_editor_test.gd": ["auto_apply_test.gd"],
    "project_auto_apply_editor_test.gd": ["scene_instance_editor_test.gd", "scene_instance_runtime_test.gd", "startup_verification_editor_test.gd", "fixtures/startup_check_game.gd", "fixtures/startup_check_game.tscn", "fixtures/startup_check_menu.tscn"],
    "scene_instance_editor_test.gd": ["scene_instance_runtime_test.gd", "startup_verification_editor_test.gd", "fixtures/startup_check_game.gd", "fixtures/startup_check_game.tscn", "fixtures/startup_check_menu.tscn"],
    "practical_authoring_editor_test.gd": ["startup_verification_editor_test.gd"],
    "startup_verification_editor_test.gd": ["fixtures/startup_check_game.gd", "fixtures/startup_check_game.tscn", "fixtures/startup_check_menu.tscn"],
    "provider_settings_editor_test.gd": [],
    "provider_adapter_editor_test.gd": [],
    "mistral_provider_editor_test.gd": [],
    "zhipu_provider_editor_test.gd": [],
    "blender_session_editor_test.gd": ["auto_apply_test.gd", "blender_live_fixture.py", "blender_live_server.py", "fixtures/blender_workspace_scene.tscn"],
    "blender_workspace_editor_test.gd": ["auto_apply_test.gd", "blender_workspace_fixture.py", "fixtures/blender_workspace_scene.tscn"],
    "mcp_editor_test.gd": ["auto_apply_test.gd", "mcp_fixture.py"],
    "editor_transform_test.gd": ["auto_apply_test.gd", "fixtures/editor_transform_game.tscn", "fixtures/editor_transform_coin.tscn", "fixtures/editor_transform_coin.gd", "fixtures/editor_attach_script.gd"],
    "editor_scene_property_test.gd": ["auto_apply_test.gd", "fixtures/editor_property_scene.tscn", "fixtures/editor_attach_other.tscn"],
    "card_status_editor_test.gd": [],
    "task_resume_editor_test.gd": ["auto_apply_test.gd"],
    "editor_scene_script_test.gd": ["auto_apply_test.gd", "fixtures/editor_attach_scene.tscn", "fixtures/editor_attach_other.tscn", "fixtures/editor_attach_script.gd", "fixtures/editor_attach_tool.gd"],
    "auto_apply_editor_test.gd": ["auto_apply_test.gd", "fixtures/auto_apply_platforms.tscn", "fixtures/editor_transform_coin.tscn", "fixtures/editor_transform_coin.gd"],
    "editor_ui_scale_test.gd": ["startup_verification_editor_test.gd", "fixtures/gdscript_function_reader_fixture.gd"],
    "image_picker_editor_test.gd": [],
    "file_reference_editor_test.gd": [],
    "file_reference_stress_editor_test.gd": ["file_reference_editor_test.gd"],
    "isolated_python_editor_test.gd": ["file_reference_editor_test.gd"],
    "isolated_job_review_editor_test.gd": ["fixtures/isolated_recording_job.c"],
    "isolated_workflow_editor_test.gd": ["fixtures/isolated_runner_fixture.py", "fixtures/isolated_workflow_broker.py",
                                      "fixtures/isolated_resources.py"],
    "isolated_project_results_editor_test.gd": ["isolated_workflow_editor_test.gd", "fixtures/isolated_runner_fixture.py",
                                                "fixtures/isolated_workflow_broker.py", "fixtures/isolated_resources.py"],
    "pdf_attachment_editor_test.gd": [],
    "media_attachment_editor_test.gd": [],
    "native_audio_editor_test.gd": [],
    "asset_attachment_editor_test.gd": [],
    "remembered_edit_editor_test.gd": ["auto_apply_test.gd"],
    "update_editor_test.gd": [],
    "localization_editor_test.gd": [],
    "support_reminder_editor_test.gd": [],
    "project_inspection_editor_test.gd": ["fixtures/project_inspection_editor_scene.tscn", "fixtures/animation_inspector_fixture.tscn"],
    "editor_unsaved_state_test.gd": [],
    "editor_scene_inspector_editor_test.gd": ["editor_scene_inspector_test.gd", "fixtures/editor_scene_getter_fixture.gd"],
    "diagnostics_editor_integration_test.gd": [],
    "plugin_lifecycle_test.gd": [],
    "managed_settings_editor_test.gd": [],
    "onboarding_editor_test.gd": [],
    "native_helper_editor_test.gd": [],
}
HELPER_CASES = {
    "analytics_editor_test.gd",
    "asset_cleanup_editor_test.gd",
    "auto_apply_editor_test.gd",
    "blender_session_editor_test.gd",
    "blender_workspace_editor_test.gd",
    "cloud_context_editor_test.gd",
    "configured_command_editor_test.gd",
    "editor_scene_inspector_editor_test.gd",
    "editor_unsaved_state_test.gd",
    "isolated_job_review_editor_test.gd",
    "isolated_project_results_editor_test.gd",
    "localization_editor_test.gd",
    "platformer_exit_editor_test.gd",
    "practical_authoring_editor_test.gd",
    "project_auto_apply_editor_test.gd",
    "project_files_editor_test.gd",
    "remembered_edit_editor_test.gd",
    "scene_instance_editor_test.gd",
    "startup_verification_editor_test.gd",
}
ANSI_ESCAPE = re.compile(r"\x1b\[[0-9;]*m")
DIAGNOSTIC = re.compile(r"^(?:ERROR:|SCRIPT ERROR:|WARNING:|handle_crash:)")


def failure_reason(code: int, output: str, marker: str = "", *,
                   expected_diagnostics: tuple[re.Pattern[str], ...] = (),
                   exact_marker: bool = False) -> str:
    if code != 0:
        return f"Godot exited with code {code}"
    output = ANSI_ESCAPE.sub("", output)
    lines = output.splitlines()
    remaining = list(expected_diagnostics)
    completed = False
    for index, line in enumerate(lines):
        if exact_marker and line == marker:
            completed = True
        if not DIAGNOSTIC.match(line.lstrip()):
            continue
        location = lines[index + 1].strip() if index + 1 < len(lines) else ""
        diagnostic = line.lstrip() + "\n" + location
        for expected in remaining:
            if not completed and expected.fullmatch(diagnostic):
                remaining.remove(expected)
                break
        else:
            return "Godot emitted an unexpected error or warning: " + line.lstrip()
    if remaining:
        return "Godot did not emit the expected fixture diagnostics"
    if marker and not (completed if exact_marker else marker in output):
        return "The Godot case did not report successful completion"
    return ""


def execute(command: list[str], env: dict[str, str], marker: str = "", *,
            expected_diagnostics: tuple[re.Pattern[str], ...] = (),
            exact_marker: bool = False, label: str = "run_editor_test") -> bool:
    try:
        result = subprocess.run(
            command,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=120,
        )
    except subprocess.TimeoutExpired as error:
        if error.stdout:
            # TimeoutExpired returns captured bytes even with text=True.
            print(error.stdout.decode("utf-8", errors="replace")[-8192:], file=sys.stderr)
        print(f"{label}: FAIL: Godot exceeded the process deadline", file=sys.stderr)
        return False
    reason = failure_reason(result.returncode, result.stdout, marker,
                            expected_diagnostics=expected_diagnostics, exact_marker=exact_marker)
    if result.stdout.strip():
        print(result.stdout.rstrip())
    if reason:
        print(f"{label}: FAIL: {reason}", file=sys.stderr)
        return False
    return True


def import_ci_project(project: Path, binary: str, env: dict[str, str]) -> bool:
    """Import a disposable CI checkout with plugins disabled, then restore exact settings."""
    settings = project / "project.godot"
    original = settings.read_bytes()
    # Recovery mode still parses plugin preloads on Godot 4.7.2. Remove only the
    # editor-plugin section for this import, keeping LF/CRLF and all other bytes.
    disabled = re.sub(rb"(?ms)^\[editor_plugins\]\r?\n.*?(?=^\[|\Z)", b"", original)
    command = [binary, "--headless", "--editor", "--path", str(project), "--import", "--quiet"]
    try:
        settings.write_bytes(disabled)
        return execute(command, env)
    finally:
        settings.write_bytes(original)


def prepare_project(project: Path, case: str, addon_archive: Path | None = None) -> None:
    # Release-like source scope: load the actual addon and the selected case's
    # dependencies, not every unrelated suite in Godot's script-doc generator.
    if addon_archive is None:
        shutil.copytree(ROOT / "addons" / "orca", project / "addons" / "orca",
                        ignore=shutil.ignore_patterns("*.import", "__pycache__", "*.pyc", "native_helpers.json"))
    else:
        # This is a trusted archive freshly produced from the local source by
        # the release packager, not an arbitrary ZIP supplied to this runner.
        with zipfile.ZipFile(addon_archive) as archive:
            archive.extractall(project)
    tests = project / "tests"
    tests.mkdir()
    for relative in [case, "editor_test_case.gd", *CASES[case]]:
        destination = tests / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / "tests" / relative, destination)
    if case in {"cloud_context_editor_test.gd", "file_reference_stress_editor_test.gd"}:
        shutil.copy2(ROOT / "AGENTS.md", project / "AGENTS.md")
    bootstrap = project / "addons" / "editor_fixture"
    bootstrap.mkdir()
    shutil.copy2(ROOT / "tests" / "editor_test_bootstrap.gd", bootstrap / "bootstrap.gd")
    (bootstrap / "plugin.cfg").write_text(
        '[plugin]\nname="Orca editor test fixture"\n'
        'description="Disposable test entry point"\nauthor="Orca"\n'
        'version="1"\nscript="bootstrap.gd"\n',
        encoding="utf-8",
    )
    (project / "project.godot").write_text(
        'config_version=5\n[application]\nconfig/name="Orca isolated editor fixture"\n'
        'config/features=PackedStringArray("4.7")\n'
        '[rendering]\n'
        'renderer/rendering_method="gl_compatibility"\n',
        encoding="utf-8",
    )


def plugin_settings() -> str:
    return ('[editor_plugins]\nenabled=PackedStringArray("res://addons/orca/plugin.cfg", '
            '"res://addons/editor_fixture/plugin.cfg")\n')


def enable_plugins(project: Path) -> None:
    # Both clean Git checkouts and release ZIPs need their initial asset import
    # before plugin preloads can resolve SVG/PNG resources.
    settings = project / "project.godot"
    settings.write_text(settings.read_text(encoding="utf-8") + plugin_settings(), encoding="utf-8")


def prepare_cached_helper(project: Path, state: Path) -> bool:
    addon = project / "addons" / "orca"
    helper = addon / "native" / "credential_helper_linux.x86_64"
    if not helper.is_file():
        print("Build the Linux native helper before running this editor case.", file=sys.stderr)
        return False
    version = configparser.ConfigParser(interpolation=None)
    version.read(addon / "plugin.cfg", encoding="utf-8")
    data = helper.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    cache = state / "data" / "Orca" / "native" / digest / helper.name
    cache.parent.mkdir(parents=True, exist_ok=True)
    if cache.is_symlink() or (cache.exists() and (not cache.is_file() or cache.read_bytes() != data)):
        print("The native helper fixture cache contains an unexpected entry.", file=sys.stderr)
        return False
    if not cache.exists():
        shutil.copy2(helper, cache)
    manifest = {"format": "orca-native-helpers-v1", "version": version["plugin"]["version"].strip('"'),
                "helpers": [{"asset": helper.name, "platform": "linux", "architecture": "x86_64",
                             "size": cache.stat().st_size, "sha256": digest}]}
    (addon / "native_helpers.json").write_text(json.dumps(manifest), encoding="utf-8")
    return True


def cache_packaged_companion(project: Path, state: Path, companion: Path) -> None:
    """Stage a locally packaged asset without rewriting the installed catalog."""
    catalog = json.loads((project / "addons/orca/native_helpers.json").read_text(encoding="utf-8"))
    entry = next(item for item in catalog["helpers"] if item["asset"] == companion.name)
    digest = hashlib.sha256(companion.read_bytes()).hexdigest()
    if digest != entry["sha256"] or companion.stat().st_size != entry["size"]:
        raise RuntimeError("The packaged companion and catalog disagree")
    data = state / ("home/Library/Application Support" if sys.platform == "darwin" else "data")
    destination = data / "Orca/native" / digest / companion.name
    destination.parent.mkdir(parents=True)
    shutil.copy2(companion, destination)
    destination.chmod(0o700)


def prepare_pdf_attachment(project: Path, state: Path) -> Path:
    cache_packaged_companion(project, state, state / "pdf-assets/pdf_worker_linux.x86_64")
    fixtures = state / "Private fixtures"
    fixtures.mkdir()
    (fixtures / "Inventory Design.PDF").write_bytes(sample_pdf())
    (fixtures / "Long filename for the four-page platformer project handover.pdf").write_bytes(text_pdf(dense_handover_pages()))
    (fixtures / "Not a PDF.pdf").write_text("unsupported binary fixture", encoding="utf-8")
    (fixtures / "readme.md").write_text("Inventory begins here", encoding="utf-8")
    (project / "tests" / "Project layout.pdf").write_bytes(sample_pdf(9))
    return fixtures


def prepare_reference_fixtures(state: Path) -> Path:
    root = state / "private-reference-fixtures"
    root.mkdir(mode=0o700)
    for name, mib in [("events", 100), ("replacement", 100), ("fault", 100), ("drift", 100), ("heavy", 70), ("oversize", 129)]:
        with (root / f"{name}.orcarec").open("wb") as output:
            output.write(f"GA2_NO_UPLOAD_{name.upper()}".encode("ascii"))
            output.truncate(mib * 1024 * 1024)
    inventory = []
    for index in range(24):
        directory = root / str(index)
        directory.mkdir()
        name = "same.orcarec" if index < 2 else "長" * 35 + ".orcarec" if index < 6 else f"small-{index}.orcarec"
        path = directory / name
        path.write_bytes(b"GA2_NO_UPLOAD_SMALL")
        inventory.append(str(path))
    (root / "inventory.json").write_text(json.dumps(inventory), encoding="utf-8")
    (root / "linked-original.orcarec").write_bytes(b"GA2_NO_UPLOAD_LINKED")
    os.link(root / "linked-original.orcarec", root / "hard-link.orcarec")
    (root / "ready.orcarec").write_bytes(b"GA2_NO_UPLOAD_READY")
    (root / "broken.zip").write_bytes(b"not a valid ZIP")
    for index in range(4):
        (root / f"note-{index}.md").write_text(f"inline-fixture-{index}", encoding="utf-8")
    return root


def prepare_reference_stress(project: Path, state: Path) -> Path:
    fixtures = state / "stress-inputs"
    fixtures.mkdir(mode=0o700)
    (project / "stress_movement.gd").write_text(
        "extends Node2D\n\n# STRESS_SCRIPT_CONTEXT\nfunc distance() -> int:\n\treturn 17\n",
        encoding="ascii")

    def png_chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    for index in range(5):  # Four sends and a final unsent, independent draft.
        prefix = fixtures / f"run-{index}"
        for suffix, size in [("large", 128 << 20), ("part", (32 << 20) - 22 * 32)]:
            with prefix.with_name(prefix.name + f"-{suffix}.orcarec").open("wb") as output:
                output.write(b"GA7_PRIVATE_SNAPSHOT")
                output.truncate(size)
        for item in range(22):
            prefix.with_name(prefix.name + f"-small-{item:02d}.orcarec").write_bytes(b"GA7_PRIVATE_SNAPSHOT".ljust(32, b"."))
        (fixtures / f"run-{index}.log").write_bytes(b"".join(
            text.ljust(127, b".") + b"\n" for text in
            [b"GA7_UNREQUESTED_ROW"] + [b"frame tick"] * 5001 + [f"GA7_LOG_ROW_{index}".encode("ascii")]
            + [b"frame tick"] * (8192 - 5003)))
        (fixtures / f"run-{index}.md").write_text(f"GA7_INLINE_{index}\n" + "synthetic rule\n" * 24, encoding="ascii")
        (fixtures / f"run-{index}.csv").write_text("frame,state\n5003,transition\n", encoding="ascii")
        for image in range(4):
            generator = random.Random(index * 4 + image)
            pixels = b"".join(b"\0" + generator.randbytes(128 * 3) for _ in range(128))
            (fixtures / f"run-{index}-{image}.png").write_bytes(
                b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", struct.pack(">IIBBBBB", 128, 128, 8, 2, 0, 0, 0))
                + png_chunk(b"IDAT", zlib.compress(pixels)) + png_chunk(b"IEND", b""))
    return fixtures


def saved_project_hashes(project: Path) -> dict[Path, str]:
    return {path.relative_to(project): hashlib.sha256(path.read_bytes()).hexdigest()
            for path in project.rglob("*") if path.is_file() and ".godot" not in path.relative_to(project).parts}


def run_reference_editor(command: list[str], env: dict[str, str], fixtures: Path, project: Path) -> bool:
    marker = "file_reference_editor_test: PASS"
    source = project / "tests/local.orcarec"
    source.write_bytes(b"GA2_NO_UPLOAD_PROJECT")
    before = saved_project_hashes(project)
    if not execute(command, dict(env, ORCA_REFERENCE_PHASE="exercise"), marker, exact_marker=True):
        return False
    handshake = fixtures / "crash-ready"
    with (fixtures / "crash.log").open("w+", encoding="utf-8") as log:
        with subprocess.Popen(command, env=dict(env, ORCA_REFERENCE_PHASE="crash"), stdout=log,
                              stderr=subprocess.STDOUT, text=True) as editor:
            deadline = time.monotonic() + 25
            while editor.poll() is None and not handshake.is_file() and time.monotonic() < deadline:
                time.sleep(0.01)
            pid_text = handshake.read_text(encoding="ascii").strip() if handshake.is_file() else ""
            # The file can appear a few instructions before the write reaches it.
            while not pid_text and editor.poll() is None and time.monotonic() < deadline:
                time.sleep(0.01)
                if handshake.is_file():
                    pid_text = handshake.read_text(encoding="ascii").strip()
            if editor.poll() is None:
                editor.kill()
            code = editor.wait(timeout=5)
        log.seek(0)
        output = log.read()
        print(output.rstrip())
    reason = failure_reason(0, output)
    if code != -signal.SIGKILL or not pid_text.isdecimal() or reason:
        print(f"file reference crash fixture failed: {reason or 'editor never reached the active copy'}", file=sys.stderr)
        return False
    broker = Path("/proc") / pid_text
    deadline = time.monotonic() + 2
    while time.monotonic() < deadline:
        try:
            if not list((broker / "fd").iterdir()): break
        except FileNotFoundError:
            break
        time.sleep(0.01)
    else:
        print("Snapshot descriptors survived loss of the editor.", file=sys.stderr)
        return False
    print("file_reference_editor_test: broker descriptors reclaimed after editor SIGKILL")
    if not execute(command, dict(env, ORCA_REFERENCE_PHASE="restart"), marker, exact_marker=True):
        return False
    if saved_project_hashes(project) != before:
        print("file reference fixture changed project files outside the editor cache.", file=sys.stderr)
        return False
    return True


def prepare_asset_import(project: Path, state: Path) -> bool:
    ffmpeg = shutil.which("ffmpeg")
    if ffmpeg is None or not prepare_cached_helper(project, state):
        print("Build the Linux native helper and install ffmpeg before running the asset editor case.", file=sys.stderr)
        return False
    sources = state / "Downloads with spaces"
    sources.mkdir()
    helper_fixture = sources / ".text_save_helper_fixture"
    shutil.copyfile(ROOT / "tests" / "fixtures" / "text_save_helper_fixture.py", helper_fixture)
    helper_fixture.chmod(0o700)
    fonts = (
        ("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", "library.ttf"),
        ("/usr/share/fonts/opentype/urw-base35/NimbusSans-Regular.otf", "library.otf"),
    )
    for font, name in fonts:
        if not Path(font).is_file():
            print("Install fonts-dejavu-core and fonts-urw-base35 for the asset editor case.", file=sys.stderr)
            return False
        shutil.copyfile(font, sources / name)
    wav_path = sources / "fixture.wav"
    with wave.open(str(wav_path), "wb") as audio:
        audio.setparams((1, 2, 44100, 0, "NONE", "not compressed"))
        audio.writeframes(b"\x01\x00\xff\xff" * 524288)  # Multiple pipe reads in the editor.
    for extension, codec in (("ogg", "libvorbis"), ("mp3", "libmp3lame")):
        subprocess.run([ffmpeg, "-nostdin", "-loglevel", "error", "-i", str(wav_path),
                        "-c:a", codec, str(sources / ("fixture." + extension))], check=True, timeout=20)
    return True


def run_disk_helper_packages(state: Path, binary: str) -> bool:
    spec = importlib.util.spec_from_file_location("package_release", ROOT / "scripts/package_release.py")
    package_release = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(package_release)

    source = state / "source" / "addons" / "orca"
    shutil.copytree(ROOT / "addons" / "orca", source,
                    ignore=shutil.ignore_patterns("*.import", "__pycache__", "native_helpers.json"))
    asset_dir = state / "helper-assets"
    plain = state / "plain.zip"
    catalogued = state / "with-helper-catalog.zip"
    package_release.build(source, plain)
    package_release.build(source, catalogued, helper_assets=asset_dir)
    helper = asset_dir / "credential_helper_linux.x86_64"
    if not helper.is_file():
        print("Build the Linux native helper before running the disk helper package case.", file=sys.stderr)
        return False
    passed = True
    for phase, archive in (("plain", plain), ("uncached", catalogued), ("ready", catalogued)):
        isolated = state / phase
        project = isolated / "project"
        project.mkdir(parents=True)
        env = dict(os.environ, ORCA_DISABLE_ACCOUNT_RESTORE="1", ORCA_DISABLE_UPDATE_CHECKS="1",
                   ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS="1", ORCA_DISABLE_ANALYTICS="1",
                   XDG_CONFIG_HOME=str(isolated / "config"), XDG_DATA_HOME=str(isolated / "data"),
                   XDG_CACHE_HOME=str(isolated / "cache"), ORCA_TEST_DISK_HELPER=phase)
        prepare_project(project, "disk_helper_editor_test.gd", archive)
        if phase == "ready":
            cache_packaged_companion(project, isolated, helper)
        command = [binary, "--headless", "--editor", "--path", str(project), "--no-header"]
        if not execute([*command, "--import", "--quiet"], env):
            return False
        enable_plugins(project)
        env["ORCA_EDITOR_TEST_CASE"] = "disk_helper_editor_test.gd"
        passed = execute(command, env, "disk_helper_editor_test: 0 failures", exact_marker=True,
                         label="disk_helper_editor_test (" + phase + ")") and passed
    return passed


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("case", choices=CASES)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN"))
    parser.add_argument("--graphical", action="store_true", help="Use Linux/X11/OpenGL")
    parser.add_argument("--temp-parent", type=Path, default=os.environ.get("ORCA_TEST_TMPDIR"))
    parser.add_argument("--ui-only", action="store_true", help="Auto-apply layout subset")
    parser.add_argument("--post-update", action="store_true", help="Exercise the first editor restart after a packaged addon swap")
    parser.add_argument("--missing-runtime", action="store_true",
                        help="Remove one analysis component from a disposable install and verify the disabled dock")
    parser.add_argument("--analysis-worker", type=Path,
                        help="Exercise the packaged portable worker instead of the Linux system runtime")
    parser.add_argument("--live-resources", action="store_true",
                        help="Approve one public GET each for Kaitai Struct and the Python struct reference")
    parser.add_argument("--pdf-worker", type=Path, default=ROOT / ".ci/pdf-worker/pdf_worker_linux.x86_64",
                         help="Locally built PDF worker for the PDF attachment and isolated project-results tests")
    parser.add_argument("--media-worker", type=Path, default=ROOT / ".ci/media-worker/media_worker_linux.x86_64",
                        help="Locally built media worker for media_attachment_editor_test.gd")
    parser.add_argument("--platformer-source", type=Path, help="Opt-in local Platformer copy for the paid exit or linked logo case")
    parser.add_argument("--blender-lab-executable", type=Path, help="Opt-in MCP acceptance against an installed official server and an already open default Blender scene")
    parser.add_argument("--blender-workspace-executable", type=Path, help="Opt-in owned Blender workspace acceptance; starts only a disposable workspace")
    parser.add_argument("--blender-session-executable", type=Path, help="Opt-in live-authoring acceptance in an owned disposable interactive Blender")
    args = parser.parse_args()
    if not args.godot:
        parser.error("Set GODOT_BIN or pass --godot")
    if args.analysis_worker is not None and args.case != "isolated_python_editor_test.gd":
        parser.error("--analysis-worker requires isolated_python_editor_test.gd")
    if args.live_resources and (not args.analysis_worker or args.missing_runtime):
        parser.error("--live-resources requires a provisioned --analysis-worker")
    if sys.platform != "linux" and not (args.analysis_worker and os.environ.get("GITHUB_ACTIONS") == "true"
                                       and os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted"):
        parser.error("Use Linux XDG isolation or the disposable hosted native analysis matrix")
    if args.ui_only and args.case != "auto_apply_editor_test.gd":
        parser.error("--ui-only is supported only by auto_apply_editor_test.gd")
    if args.post_update and args.case != "plugin_lifecycle_test.gd":
        parser.error("--post-update requires plugin_lifecycle_test.gd")
    if args.missing_runtime and args.case != "isolated_python_editor_test.gd":
        parser.error("--missing-runtime requires isolated_python_editor_test.gd")
    if args.case == "platformer_exit_editor_test.gd" and args.platformer_source is None:
        parser.error("platformer_exit_editor_test.gd requires --platformer-source")
    if args.platformer_source is not None:
        required = {
            "platformer_exit_editor_test.gd": ("scenes/level2.tscn", "scenes/level1_paid_exit.tscn"),
            "asset_cleanup_editor_test.gd": ("scenes/blender_logo.tscn", "assets/sprites/blender_logo.png"),
            "image_placement_editor_test.gd": ("scenes/blender_logo.tscn", "assets/sprites/blender_logo.png"),
        }
        if args.case not in required:
            parser.error("This case does not support --platformer-source")
        for path in ("project.godot", "assets", "scripts", "scenes/game.tscn", *required[args.case]):
            if not (args.platformer_source / path).exists():
                parser.error(f"Platformer source is missing {path}")
    if args.blender_session_executable is not None:
        if args.case != "blender_session_editor_test.gd" or args.blender_lab_executable is None or not args.graphical:
            parser.error("Live authoring requires its editor case, --graphical and explicit Blender/MCP executables")
        if not args.blender_session_executable.is_absolute() or not args.blender_session_executable.is_file():
            parser.error("Choose an absolute installed Blender executable")
    if args.blender_lab_executable is not None:
        if args.case not in {"mcp_editor_test.gd", "blender_session_editor_test.gd"}:
            parser.error("--blender-lab-executable is supported only by mcp_editor_test.gd")
        if not args.blender_lab_executable.is_absolute() or not args.blender_lab_executable.is_file() or not os.access(args.blender_lab_executable, os.X_OK):
            parser.error("The Blender Lab executable must be an installed executable at an absolute path")
    if args.blender_workspace_executable is not None:
        if args.case != "blender_workspace_editor_test.gd" or not args.blender_workspace_executable.is_absolute() or not args.blender_workspace_executable.is_file():
            parser.error("--blender-workspace-executable requires the workspace case and an absolute installed Blender path")
    if args.temp_parent is not None and not args.temp_parent.is_dir():
        parser.error("--temp-parent must be an existing directory")
    binary = shutil.which(args.godot)
    if binary is None:
        parser.error("The Godot executable could not be found")
    offline_cases = {"isolated_workflow_editor_test.gd", "isolated_project_results_editor_test.gd"}
    reference_stress = args.case == "file_reference_stress_editor_test.gd"
    python_runtime = args.case == "isolated_python_editor_test.gd"
    if args.case in offline_cases and not (
            os.environ.get("ORCA_ISOLATED_WORKFLOW") and os.environ.get("ORCA_ISOLATED_PEER")):
        mode = "--workflow" if args.case == "isolated_workflow_editor_test.gd" else "--project-results"
        parser.error(f"Use tests/isolated_runner_test.py {mode} to supply the offline prerequisites and peer")
    temp_parent = args.temp_parent
    if sys.platform == "win32" and temp_parent is None:
        # Keep the full verified-cache and package paths well below MAX_PATH.
        temp_parent = Path(os.environ["RUNNER_TEMP"])
    with tempfile.TemporaryDirectory(prefix="orca-editor-", dir=temp_parent) as folder:
        state = Path(folder).resolve(strict=True)
        if args.case == "disk_helper_editor_test.gd":
            return 0 if run_disk_helper_packages(state, binary) else 1
        project = state / ("Game: Demo" if args.case == "local_asset_import_editor_test.gd" else "project")
        if args.case == "project_files_editor_test.gd":
            project = state / "project-parent" / "project"
        project.mkdir(parents=True)
        addon_archive = None
        if reference_stress or python_runtime or args.case in {"mcp_editor_test.gd", "pdf_attachment_editor_test.gd", "media_attachment_editor_test.gd", "file_reference_editor_test.gd",
                         "asset_attachment_editor_test.gd", "native_audio_editor_test.gd"} or args.post_update:
            spec = importlib.util.spec_from_file_location("package_release", ROOT / "scripts/package_release.py")
            packaging = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(packaging)
            addon_archive = state / "orca-test.zip"
            if args.case == "pdf_attachment_editor_test.gd":
                notices = args.pdf_worker.with_name("PDF-WORKER-NOTICES.txt")
                if not args.pdf_worker.is_file() or not notices.is_file():
                    parser.error("Build the PDF worker and notices first with scripts/build_pdf_worker.py")
                staged_addon = state / "pdf-addon"
                shutil.copytree(ROOT / "addons/orca", staged_addon, ignore=shutil.ignore_patterns(
                    "*.import", "__pycache__", "native_helpers.json", "credential_helper_*", "pdf_worker_*"))
                shutil.copy2(args.pdf_worker, staged_addon / "native/pdf_worker_linux.x86_64")
                shutil.copy2(notices, staged_addon / "native" / notices.name)
                packaging.build(staged_addon, addon_archive, helper_assets=state / "pdf-assets")
            elif args.analysis_worker:
                worker = args.analysis_worker
                notices = worker.with_name("ANALYSIS-WORKER-NOTICES.txt")
                if "native/" + worker.name not in packaging.ANALYSIS_WORKERS or not worker.is_file() or not notices.is_file():
                    parser.error("Supply a native analysis worker and its adjacent notices")
                helper_name = worker.name.replace("analysis_worker_", "credential_helper_", 1)
                source = state / "analysis-addon"
                shutil.copytree(ROOT / "addons/orca", source, ignore=shutil.ignore_patterns(
                    "*.import", "__pycache__", "native_helpers.json", "analysis_worker_*", "pdf_worker_*"))
                if not (source / "native" / helper_name).is_file():
                    parser.error("Build the matching credential helper for the PNG import check")
                for asset in (worker, notices):
                    shutil.copy2(asset, source / "native" / asset.name)
                package = packaging.build(source, addon_archive, helper_assets=state / "companions")
                print("Portable analysis test ZIP SHA-256:", package["sha256"])
            elif python_runtime and not args.missing_runtime:
                if not (ROOT / "addons/orca/native/credential_helper_linux.x86_64").is_file():
                    parser.error("Build the Linux native helper before running the isolated Python editor case")
                package = packaging.build(ROOT / "addons/orca", addon_archive, helper_assets=state / "companions")
                print("Isolated Python test ZIP SHA-256:", package["sha256"])
            else:
                packaging.build(ROOT / "addons/orca", addon_archive)
        prepare_project(project, args.case, addon_archive)
        if args.analysis_worker:
            cache_packaged_companion(project, state, state / "companions" / helper_name)
            if not args.missing_runtime:
                cache_packaged_companion(project, state, state / "companions" / worker.name)
        elif args.missing_runtime:
            (project / "addons/orca/native/isolated_runtime.py").unlink()
        elif python_runtime:
            cache_packaged_companion(project, state, state / "companions/credential_helper_linux.x86_64")
        if args.case == "local_asset_import_editor_test.gd" and not prepare_asset_import(project, state):
            return 1
        if args.case in HELPER_CASES and not args.ui_only:
            if not prepare_cached_helper(project, state):
                return 1
        if args.case == "isolated_project_results_editor_test.gd":
            proof = json.loads(os.environ["ORCA_ISOLATED_WORKFLOW"])
            if proof.get("previews") is not True or not args.pdf_worker.is_file():
                parser.error("Use tests/isolated_runner_test.py --project-results with the existing PDF worker")
            (project / "movement.gd").write_text(proof["movement"], encoding="ascii")
            (project / "unindexed").mkdir()
            (project / "unindexed/.gdignore").touch()
            # Add the downloader-free PDF worker to the same disposable cache.
            pdf_data = args.pdf_worker.read_bytes()
            pdf_hash = hashlib.sha256(pdf_data).hexdigest()
            pdf = state / "data" / "Orca" / "native" / pdf_hash / "pdf_worker_linux.x86_64"
            pdf.parent.mkdir()
            shutil.copy2(args.pdf_worker, pdf)
            catalog_path = project / "addons" / "orca" / "native_helpers.json"
            catalog = json.loads(catalog_path.read_text())
            catalog["helpers"].append({"asset": pdf.name, "platform": "linux", "architecture": "x86_64",
                                       "size": len(pdf_data), "sha256": pdf_hash})
            catalog_path.write_text(json.dumps(catalog))
        if args.platformer_source is not None:
            for directory in ("assets", "scripts", "scenes"):
                shutil.copytree(args.platformer_source / directory, project / directory,
                                ignore=shutil.ignore_patterns("*.glb", "*.gltf", "*.glb.import", "*.gltf.import"))
            if args.case == "asset_cleanup_editor_test.gd":
                game = project / "scenes" / "game.tscn"
                scene = game.read_text(encoding="utf-8")
                # The source may already have the saved removal. Seed only the
                # disposable copy so the test can reproduce both turns.
                if '"res://scenes/blender_logo.tscn"' not in scene and 'name="BlenderLogo"' not in scene:
                    header, _, body = scene.partition("\n")
                    end = re.search(r"(?m)^\[(?:connection|editable)\b", body)
                    insert = end.start() if end else len(body)
                    instance = '[node name="BlenderLogo" parent="." instance=ExtResource("orca_fixture_logo")]\n\n'
                    resource = '[ext_resource type="PackedScene" path="res://scenes/blender_logo.tscn" id="orca_fixture_logo"]\n'
                    game.write_text(header + "\n\n" + resource + body[:insert].rstrip() + "\n\n" + instance + body[insert:],
                                    encoding="utf-8")
            if (args.platformer_source / "icon.svg").is_file():
                shutil.copy2(args.platformer_source / "icon.svg", project / "icon.svg")
            # Some of the fixture's PCM WAV files omit the terminal padding byte
            # required by RIFF. Normalize the copy, preserving every audio sample.
            for wav in (project / "assets" / "sounds").glob("*.wav"):
                data = wav.read_bytes()
                if len(data) >= 44 and len(data) % 2 and data[:4] == b"RIFF" and data[8:16] == b"WAVEfmt " and data[36:40] == b"data" and struct.unpack_from("<I", data, 40)[0] == len(data) - 44:
                    wav.write_bytes(data[:4] + struct.pack("<I", len(data) - 7) + data[8:] + b"\0")
            settings = (args.platformer_source / "project.godot").read_text(encoding="utf-8")
            settings = re.sub(r"(?ms)^\[editor_plugins\]\n.*?(?=^\[|\Z)", "", settings)
            (project / "project.godot").write_text(settings.replace('rendering_method="mobile"', 'rendering_method="gl_compatibility"'), encoding="utf-8")
        env = dict(os.environ)
        env.update(
            ORCA_DISABLE_ACCOUNT_RESTORE="1",
            ORCA_DISABLE_UPDATE_CHECKS="1",
            ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS="1",
            ORCA_DISABLE_ANALYTICS="1",
            XDG_CONFIG_HOME=str(state / "config"),
            XDG_DATA_HOME=str(state / "data"),
            XDG_CACHE_HOME=str(state / "cache"),
        )
        env.pop("ORCA_EDITOR_TEST_CASE", None)
        if args.analysis_worker:
            (state / "home").mkdir(exist_ok=True)
            env.update(HOME=str(state / "home"), APPDATA=str(state / "data"),
                       LOCALAPPDATA=str(state / "cache"), USERPROFILE=str(state / "home"),
                       ORCA_TEST_ANALYSIS_WORKER=hashlib.sha256(args.analysis_worker.read_bytes()).hexdigest())
        else:
            env.pop("ORCA_TEST_ANALYSIS_WORKER", None)
        if args.case == "pdf_attachment_editor_test.gd":
            env["ORCA_TEST_PDF_FIXTURES"] = str(prepare_pdf_attachment(project, state))
        if args.case == "media_attachment_editor_test.gd":
            if not args.media_worker.is_file() or not shutil.which("ffmpeg"):
                parser.error("Build the media worker with scripts/build_media_worker.py and install fixture ffmpeg")
            spec = importlib.util.spec_from_file_location("build_media_worker", ROOT / "scripts/build_media_worker.py")
            worker_build = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(worker_build)
            worker_build.provision(project, state / "data", args.media_worker)
            fixtures = state / "Private fixtures"
            generate_media_fixtures(fixtures)
            (fixtures / "movement.gd").write_text(
                "extends CharacterBody2D\n\nfunc jump() -> void:\n\tvelocity.y = -247.0\n", encoding="utf-8")
            shutil.copyfile(fixtures / CLIP, project / "tests/arena.mp4")
            env["ORCA_TEST_MEDIA_FIXTURES"] = str(fixtures)
        if args.case == "asset_attachment_editor_test.gd":
            fixtures = state / "Private asset fixtures"
            build_asset_fixtures(fixtures)
            shutil.copyfile(fixtures / "Asset notes.zip", project / "tests/project.zip")
            for font in (Path("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"),
                         Path("/usr/share/fonts/opentype/urw-base35/NimbusSans-Regular.otf")):
                if font.is_file():
                    shutil.copyfile(font, fixtures / font.name)
            env["ORCA_TEST_ASSET_FIXTURES"] = str(fixtures)
        if args.case == "native_audio_editor_test.gd":
            fixtures = state / "Private audio fixtures"
            fixtures.mkdir()
            with wave.open(str(fixtures / "Arcade beep.wav"), "wb") as audio:
                audio.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
                audio.writeframes(struct.pack("<4h", 0, 12000, 0, -12000) * 4000)
            env["ORCA_TEST_NATIVE_AUDIO"] = str(fixtures)
        if reference_stress:
            env["ORCA_REFERENCE_FIXTURE"] = str(prepare_reference_stress(project, state))
        if python_runtime:
            fixtures = state / "isolated-inputs"
            fixtures.mkdir(mode=0o700)
            data = b"\x47\x00" if args.live_resources else struct.pack("<4s4H", b"SHIP", 908, 47, 683, 155)
            (fixtures / "events.orcarec").write_bytes(data)
            env["ORCA_REFERENCE_FIXTURE"] = fixtures.as_posix()
        if args.case == "configured_command_editor_test.gd":
            working_directory = state / "Build workspace"
            working_directory.mkdir()
            env["ORCA_COMMAND_TEST_CWD"] = str(working_directory)
            env["ORCA_COMMAND_TEST_EXE"] = str(Path(sys.executable).resolve())
        if args.case == "project_files_editor_test.gd":
            library = state / "project_file_faults.so"
            subprocess.run(["cc", "-shared", "-fPIC", str(ROOT / "tests/fixtures/project_file_syscall_fixture.c"),
                            "-o", str(library), "-ldl"], check=True, timeout=15)
            env["ORCA_TEST_FILE_SYSCALL_LIBRARY"] = str(library)
        env.pop("ORCA_BLENDER_LAB_LIVE_EXECUTABLE", None)
        env.pop("ORCA_BLENDER_WORKSPACE_LIVE_EXECUTABLE", None)
        env.pop("ORCA_BLENDER_SESSION_LIVE_EXECUTABLE", None)
        env.pop("ORCA_BLENDER_SESSION_MCP_EXECUTABLE", None)
        env.pop("ORCA_BLENDER_EDITOR_PHASE", None)
        if args.blender_workspace_executable is not None:
            env["ORCA_BLENDER_WORKSPACE_LIVE_EXECUTABLE"] = str(args.blender_workspace_executable)
        if args.blender_lab_executable is not None:
            env["ORCA_BLENDER_LAB_LIVE_EXECUTABLE"] = str(args.blender_lab_executable)
        if args.blender_session_executable is not None:
            env["ORCA_BLENDER_SESSION_LIVE_EXECUTABLE"] = str(args.blender_session_executable)
            env["ORCA_BLENDER_SESSION_MCP_EXECUTABLE"] = str(args.blender_lab_executable)
        common = [binary, "--editor", "--path", str(project), "--no-header", "--audio-driver", "Dummy"]
        if not execute([*common, "--headless", "--import", "--quiet"], env):
            return 1
        enable_plugins(project)
        env["ORCA_EDITOR_TEST_CASE"] = args.case
        display = ["--display-driver", "x11", "--rendering-method", "gl_compatibility"] if args.graphical else ["--headless"]
        if args.case in {"mistral_provider_editor_test.gd", "zhipu_provider_editor_test.gd"}:
            from dedicated_provider_transport_test import mistral_editor_fixture
            provider = "zhipu" if args.case == "zhipu_provider_editor_test.gd" else "mistral"
            with mistral_editor_fixture() as server:
                env["ORCA_PROVIDER_FIXTURE_URL"] = f"http://127.0.0.1:{server.server_port}"
                for phase in ["exercise", "restart"]:
                    env[f"ORCA_{provider.upper()}_EDITOR_PHASE"] = phase
                    if not execute([*common, *display], env, f"{provider}_provider_editor_test: PASS ({phase})"):
                        return 1
                if server.failures or len(server.requests) != 2:
                    print(f"run_editor_test: FAIL {provider} fixture contracts/count: {server.failures}; {len(server.requests)} requests", file=sys.stderr)
                    return 1
            print(f"run_editor_test: PASS {args.case} (real HTTP discovery/chat; two clean editor processes)")
            return 0
        if args.case == "analytics_editor_test.gd":
            other_project = state / "other-project"
            other_project.mkdir()
            prepare_project(other_project, args.case)
            import_env = dict(env)
            import_env.pop("ORCA_EDITOR_TEST_CASE", None)
            other_common = [binary, "--editor", "--path", str(other_project), "--no-header", "--audio-driver", "Dummy"]
            if not execute([*other_common, "--headless", "--import", "--quiet"], import_env):
                return 1
            enable_plugins(other_project)
            env["ORCA_ANALYTICS_OTHER_ROOT"] = str(other_project)
            for phase in ["exercise", "restart"]:
                env["ORCA_ANALYTICS_TEST_PHASE"] = phase
                if not execute([*common, *display], env, f"analytics_editor_test: PASS ({phase})"):
                    return 1
            print(f"run_editor_test: PASS {args.case} (restart and concurrent cross-project revocation; {'X11/OpenGL' if args.graphical else 'headless'})")
            return 0
        if args.case == "provider_adapter_editor_test.gd":
            for phase in ["exercise", "restart"]:
                env["ORCA_PROVIDER_EDITOR_PHASE"] = phase
                if not execute([*common, *display], env, "provider_adapter_editor_test: PASS"):
                    return 1
            print(f"run_editor_test: PASS {args.case} (two clean editor processes; {'X11/OpenGL' if args.graphical else 'headless'})")
            return 0
        if args.case == "blender_workspace_editor_test.gd":
            other_project = state / "other-project"
            other_project.mkdir()
            prepare_project(other_project, args.case)
            import_env = dict(env)
            import_env.pop("ORCA_EDITOR_TEST_CASE", None)
            other_common = [binary, "--editor", "--path", str(other_project), "--no-header", "--audio-driver", "Dummy"]
            if not execute([*other_common, "--headless", "--import", "--quiet"], import_env):
                return 1
            enable_plugins(other_project)
            env["ORCA_BLENDER_ORIGINAL_ROOT"] = str(project)
            for phase in ["exercise", "restart", "other_project", "revoke", "verify_revoked"]:
                env["ORCA_BLENDER_EDITOR_PHASE"] = phase
                command = other_common if phase == "other_project" else common
                if not execute([*command, *display], env, "blender_workspace_editor_test: PASS"):
                    return 1
            print(f"run_editor_test: PASS {args.case} (five clean editor processes, two projects; {'X11/OpenGL' if args.graphical else 'headless'})")
            return 0
        if args.case == "mcp_editor_test.gd":
            other_project = state / "other-project"
            other_project.mkdir()
            prepare_project(other_project, args.case, addon_archive)
            import_env = dict(env)
            import_env.pop("ORCA_EDITOR_TEST_CASE", None)
            other_common = [binary, "--editor", "--path", str(other_project), "--no-header", "--audio-driver", "Dummy"]
            if not execute([*other_common, "--headless", "--import", "--quiet"], import_env):
                return 1
            enable_plugins(other_project)
            env["ORCA_MCP_ORIGINAL_ROOT"] = str(project)
            for phase in ["migration", "exercise", "restart", "other_project", "other_restart", "original_verify", "after_remove"]:
                env["ORCA_MCP_EDITOR_PHASE"] = phase
                command = other_common if phase in {"other_project", "other_restart"} else common
                if not execute([*command, *display], env, "mcp_editor_test: PASS"):
                    return 1
            print(f"run_editor_test: PASS {args.case} (seven clean editor processes, two ZIP-installed project roots; {'X11/OpenGL' if args.graphical else 'headless'})")
            return 0
        if args.case == "remembered_edit_editor_test.gd":
            # Clean editor shutdown saves real EditorSettings; each later process
            # reopens the same configuration, including a distinct project root.
            other_project = state / "other-project"
            other_project.mkdir()
            prepare_project(other_project, args.case)
            if not prepare_cached_helper(other_project, state):
                return 1
            import_env = dict(env)
            import_env.pop("ORCA_EDITOR_TEST_CASE", None)
            other_common = [binary, "--editor", "--path", str(other_project), "--no-header", "--audio-driver", "Dummy"]
            if not execute([*other_common, "--headless", "--import", "--quiet"], import_env):
                return 1
            enable_plugins(other_project)
            env["ORCA_REMEMBERED_PROJECT_ROOT"] = str(project)
            for phase in ["enable", "verify", "other_project", "revoke", "verify_revoked"]:
                env["ORCA_REMEMBERED_EDIT_TEST_PHASE"] = phase
                command = [*(other_common if phase == "other_project" else common), *display]
                if not execute(command, env, f"remembered_edit_editor_test: 0 failures ({phase})"):
                    return 1
            print(f"run_editor_test: PASS {args.case} (five clean editor processes; {'X11/OpenGL' if args.graphical else 'headless'})")
            return 0
        if args.case == "localization_editor_test.gd":
            for phase in ["exercise", "restart", "restart_ko"]:
                env["ORCA_LOCALIZATION_TEST_PHASE"] = phase
                if not execute([*common, *display], env, f"localization_editor_test: 0 failures ({phase})"):
                    return 1
            print(f"run_editor_test: PASS {args.case} (three clean editor processes; {'X11/OpenGL' if args.graphical else 'headless'})")
            return 0
        if args.case == "support_reminder_editor_test.gd":
            for phase in ["exercise", "restart"]:
                env["ORCA_SUPPORT_TEST_PHASE"] = phase
                if not execute([*common, *display], env, f"support_reminder_editor_test: PASS ({phase})"):
                    return 1
            print(f"run_editor_test: PASS {args.case} (two clean editor processes; {'X11/OpenGL' if args.graphical else 'headless'})")
            return 0
        command = [*common, *display]
        if args.case == "file_reference_editor_test.gd":
            fixtures = prepare_reference_fixtures(state)
            env["ORCA_REFERENCE_FIXTURE"] = str(fixtures)
            env["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=" + str(state / "no-portal")
            if not run_reference_editor([*command, "--single-window"], env, fixtures, project):
                return 1
            print(f"run_editor_test: PASS {args.case} (exercise, editor SIGKILL, restart)")
            return 0
        if args.case == "image_picker_editor_test.gd":
            # Exercise the embedded fallback without opening the user's OS portal.
            env["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=" + str(state / "no-portal")
            fifo = state / "not-a-regular-file.orcarec"
            os.mkfifo(fifo)
            env["ORCA_PICKER_REFERENCE_FIFO"] = str(fifo)
            command.append("--single-window")
        if reference_stress or python_runtime or args.case in offline_cases | {"isolated_job_review_editor_test.gd", "pdf_attachment_editor_test.gd"}:
            env["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=" + str(state / "no-portal")
            command.append("--single-window")
        if args.ui_only:
            command += ["--", "--ui-only"]
        if args.missing_runtime:
            command += ["--", "--missing-runtime"]
        if args.live_resources:
            command += ["--", "--live-resources"]
        marker = {
            "configured_command_editor_test.gd": "configured_command_editor_test: PASS",
            "project_files_editor_test.gd": "project_files_editor_test: PASS",
            "asset_cleanup_editor_test.gd": "asset_cleanup_editor_test: PASS",
            "image_placement_editor_test.gd": "image_placement_editor_test: PASS",
            "local_asset_import_editor_test.gd": "local_asset_import_editor_test: PASS",
            "platformer_exit_editor_test.gd": "platformer_exit_editor_test: PASS",
            "cloud_context_editor_test.gd": "cloud_context_editor_test: 0 failures",
            "project_auto_apply_editor_test.gd": "project_auto_apply_editor_test: 0 failures",
            "scene_instance_editor_test.gd": "scene_instance_editor_test: 0 failures",
            "practical_authoring_editor_test.gd": "practical_authoring_editor_test: 0 failures",
            "startup_verification_editor_test.gd": "startup_verification_editor_test: 0 failures",
            "provider_settings_editor_test.gd": "provider_settings_editor_test: PASS",
            "provider_adapter_editor_test.gd": "provider_adapter_editor_test: PASS",
            "blender_session_editor_test.gd": "blender_session_editor_test: PASS",
            "blender_workspace_editor_test.gd": "blender_workspace_editor_test: PASS",
            "mcp_editor_test.gd": "mcp_editor_test: PASS",
            "editor_transform_test.gd": "editor_transform_test: PASS",
            "editor_scene_property_test.gd": "editor_scene_property_test: PASS",
            "card_status_editor_test.gd": "card_status_editor_test: PASS",
            "task_resume_editor_test.gd": "task_resume_editor_test: PASS",
            "editor_scene_script_test.gd": "editor_scene_script_test: PASS",
            "auto_apply_editor_test.gd": "auto_apply_editor_test: 0 failures",
            "editor_ui_scale_test.gd": "editor_ui_scale_test: PASS",
            "image_picker_editor_test.gd": "image_picker_editor_test: PASS",
            "file_reference_stress_editor_test.gd": "file_reference_stress_editor_test: PASS",
            "isolated_python_editor_test.gd": "isolated_python_editor_test: PASS",
            "isolated_job_review_editor_test.gd": "isolated_job_review_editor_test: PASS",
            "isolated_workflow_editor_test.gd": "isolated_workflow_editor_test: PASS",
            "isolated_project_results_editor_test.gd": "isolated_project_results_editor_test: PASS",
            "pdf_attachment_editor_test.gd": "pdf_attachment_editor_test: PASS",
            "media_attachment_editor_test.gd": "media_attachment_editor_test: PASS",
            "asset_attachment_editor_test.gd": "asset_attachment_editor_test: PASS",
            "native_audio_editor_test.gd": "native_audio_editor_test: PASS",
            "update_editor_test.gd": "Update editor: PASS",
            "project_inspection_editor_test.gd": "project_inspection_editor_test: PASS",
            "support_reminder_editor_test.gd": "support_reminder_editor_test: PASS",
            "editor_unsaved_state_test.gd": "editor_unsaved_state_test: PASS",
            "editor_scene_inspector_editor_test.gd": "editor_scene_inspector_editor_test: PASS",
            "diagnostics_editor_integration_test.gd": "diagnostics_editor_integration_test: PASS",
            "plugin_lifecycle_test.gd": "plugin_lifecycle_test: PASS",
            "managed_settings_editor_test.gd": "Managed settings editor: PASS",
            "onboarding_editor_test.gd": "Onboarding editor: PASS",
            "native_helper_editor_test.gd": "Native helper seamless startup UI tests: PASS",
        }[args.case]
        before = saved_project_hashes(project) if reference_stress or python_runtime or args.case in offline_cases else None
        if reference_stress or args.case == "isolated_project_results_editor_test.gd":
            command = ["/usr/bin/time", "-f", "%M", "-o", str(state / "editor-peak-kib"), *command]
        marker_options = {"exact_marker": True} if reference_stress or python_runtime else {}
        if not execute(command, env, marker, **marker_options):
            return 1
        if reference_stress:
            print("file_reference_stress_editor_test whole-editor peak RSS (KiB):",
                  (state / "editor-peak-kib").read_text().strip())
        if args.case == "isolated_project_results_editor_test.gd":
            measurements = Path(proof["metrics"])
            data = json.loads(measurements.read_text())
            data["editor_whole_peak_kib"] = int((state / "editor-peak-kib").read_text().strip())
            measurements.write_text(json.dumps(data))
        if before is not None and saved_project_hashes(project) != before:
            print(f"{args.case} changed project files outside the editor cache.", file=sys.stderr)
            return 1
        if args.post_update:
            # Reproduce the updater's directory swap. The two releases in #13
            # shipped identical image sources: reuse the ZIP to isolate ordering.
            # Keep the warm .godot cache and project/plugin settings throughout.
            installed = project / "addons/orca"
            if not (installed / "assets/orca.svg.import").is_file():
                raise RuntimeError("Expected a previously imported addon")
            installed.rename(state / "previous-addon")
            with zipfile.ZipFile(addon_archive) as archive:
                archive.extractall(project)
            if any(installed.rglob("*.import")):
                raise RuntimeError("Release package unexpectedly contained import sidecars")
            if not execute([*command, "--", "--post-update"], env, marker):
                return 1
            # Missing required art after an otherwise successful update. Let the
            # running editor observe its restoration and complete the same startup.
            (installed / "assets/orca.svg").rename(project / ".fixture-held-logo")
            if not execute([*command, "--", "--restore-fixture-logo"], env, marker):
                return 1
        print(f"run_editor_test: PASS {args.case} ({'X11/OpenGL' if args.graphical else 'headless'}; clean exit)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
