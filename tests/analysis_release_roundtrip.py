#!/usr/bin/env python3
"""Upgrade and roll back trusted Orca release ZIPs in an isolated, offline editor."""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import zipfile

from run_editor_test import ROOT, cache_packaged_companion, failure_reason, import_ci_project
from update_package_test import packaging


ADDON = "addons/orca"
MANIFEST = f"{ADDON}/{packaging.MANIFEST}"
MAX_MANIFEST = 512 * 1024  # Same header bound as update_package.gd.
CDN_URL = "https://release-assets.githubusercontent.com/fixture/orca-update"
PROJECT_CONTENT = b"Unrelated project data for analysis release acceptance.\n"
STAGES = ["baseline", "install-handoff", "upgraded", "rollback-handoff", "restored"]


@dataclass(frozen=True)
class Release:
    path: Path
    version: str
    sha256: str
    manifest_hash: str


def bounded_bytes(path: Path, maximum: int) -> bytes:
    if not path.is_file():
        raise ValueError(f"Expected a local regular file: {path}")
    with path.open("rb") as stream:
        data = stream.read(maximum + 1)
    if not 0 < len(data) <= maximum:
        raise ValueError(f"Input exceeds its size limit or is empty: {path}")
    return data


def snapshot_release(source: Path, destination: Path) -> Release:
    data = bounded_bytes(source, packaging.MAX_ARCHIVE)
    destination.write_bytes(data)
    with zipfile.ZipFile(destination) as archive:
        entry = archive.getinfo(MANIFEST)
        if entry.file_size > MAX_MANIFEST:
            raise ValueError(f"Oversized release manifest in {source}")
        raw_manifest = archive.read(entry)
    manifest = json.loads(raw_manifest)
    version = manifest.get("version") if isinstance(manifest, dict) else None
    if not isinstance(version, str) or not packaging.stable_version(version):
        raise ValueError(f"Expected a stable updater-format release ZIP: {source}")
    return Release(destination, version, hashlib.sha256(data).hexdigest(),
                   hashlib.sha256(raw_manifest).hexdigest())


def validator_project(state: Path) -> Path:
    # Use the existing production archive-validation fixture in a disposable
    # non-editor process. No script from either approved ZIP has run yet.
    project = state / "validator"
    for relative in ("tests/update_package_fixture.gd", f"{ADDON}/scripts/update_package.gd",
                     f"{ADDON}/scripts/update_service.gd", f"{ADDON}/scripts/windows_update_guard.gd",
                     f"{ADDON}/scripts/native_helper_service.gd"):
        target = project / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / relative, target)
    (project / "project.godot").write_text("config_version=5\n", encoding="ascii")
    return project


def extract_verified(release: Release, project: Path, validator: Path, godot: str,
                     env: dict[str, str]) -> None:
    project.mkdir()
    setup = {"operation": "validate", "project": project.as_posix(), "archive": release.path.as_posix(),
             "digest": release.sha256, "version": release.version}
    result = subprocess.run([godot, "--headless", "--path", str(validator),
                             "--script", "res://tests/update_package_fixture.gd"],
                            input=json.dumps(setup) + "\n", text=True, capture_output=True,
                            encoding="utf-8", errors="replace", env=env, timeout=120)
    output = result.stdout + result.stderr
    reason = failure_reason(result.returncode, output, "Repository update package: PASS", exact_marker=True)
    if reason:
        raise RuntimeError(f"Release {release.version} did not validate: {reason}\n{output}")
    target = project / ADDON
    target.parent.mkdir()
    (project / ".orca-update/staged").rename(target)
    shutil.rmtree(project / ".orca-update")


def isolated_env(state: Path) -> dict[str, str]:
    env = {key: value for key, value in os.environ.items()
           if key.upper() in {"PATH", "SYSTEMROOT", "WINDIR", "COMSPEC", "SYSTEMDRIVE"}}
    for name in ("home", "config", "data", "cache", "tmp", "run"):
        (state / name).mkdir(mode=0o700)
    env.update(HOME=str(state / "home"), USERPROFILE=str(state / "home"),
               APPDATA=str(state / "data"), LOCALAPPDATA=str(state / "cache"),
               XDG_CONFIG_HOME=str(state / "config"), XDG_DATA_HOME=str(state / "data"),
               XDG_CACHE_HOME=str(state / "cache"), XDG_RUNTIME_DIR=str(state / "run"),
               TMPDIR=str(state / "tmp"), TMP=str(state / "tmp"), TEMP=str(state / "tmp"),
               ORCA_DISABLE_ACCOUNT_RESTORE="1", ORCA_DISABLE_UPDATE_CHECKS="1",
               ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS="1", ORCA_DISABLE_ANALYTICS="1",
               ORCA_ANALYSIS_ROUNDTRIP=state.as_posix())
    return env


def tracked_editor_path(godot: Path) -> Path:
    # The Windows console executable launches a separate editor process.
    # Only the main executable can supply the PID required by the receipts.
    suffix = "_console.exe"
    if sys.platform != "win32" or not godot.name.lower().endswith(suffix):
        return godot
    editor = godot.with_name(godot.name[:-len(suffix)] + ".exe")
    if not editor.is_file():
        raise ValueError(f"Missing the main Godot executable next to the console launcher: {editor}")
    return editor


def loopback_server(release: Release, requests: list[tuple[str, bool]]) -> ThreadingHTTPServer:
    payload = release.path.read_bytes()
    if hashlib.sha256(payload).hexdigest() != release.sha256:
        raise RuntimeError("The approved candidate changed before the loopback update")
    name = f"orca-v{release.version}.zip"
    metadata = json.dumps({
        "draft": False, "prerelease": False, "tag_name": f"v{release.version}",
        "assets": [{"name": name, "size": len(payload), "digest": "sha256:" + release.sha256,
                    "browser_download_url": f"https://github.com/cold-atom/Orca/releases/download/v{release.version}/{name}"}],
    }).encode()

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            credentials = any(key.lower() in {"authorization", "cookie", "api-key", "x-api-key"} for key in self.headers)
            requests.append((self.path, credentials))
            if self.path == "/download":
                self.send_response(302)
                self.send_header("Location", CDN_URL)
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            if self.path not in ("/latest", "/cdn"):
                self.send_error(404)
                return
            data = metadata if self.path == "/latest" else payload
            self.send_response(200)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def log_message(self, *_args) -> None:
            pass

    return ThreadingHTTPServer(("127.0.0.1", 0), Handler)


def editor_exited(pid: int) -> bool:
    if sys.platform == "win32":
        # Windows os.kill(pid, 0) terminates a process; use a wait-only handle.
        import ctypes
        from ctypes import wintypes
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
        kernel.OpenProcess.restype = wintypes.HANDLE
        kernel.WaitForSingleObject.argtypes = (wintypes.HANDLE, wintypes.DWORD)
        kernel.WaitForSingleObject.restype = wintypes.DWORD
        kernel.CloseHandle.argtypes = (wintypes.HANDLE,)
        handle = kernel.OpenProcess(0x00100000, False, pid)  # SYNCHRONIZE
        if not handle:
            if ctypes.get_last_error() == 87:  # ERROR_INVALID_PARAMETER: no such process
                return True
            raise ctypes.WinError(ctypes.get_last_error())
        try:
            status = kernel.WaitForSingleObject(handle, 0)
            if status not in (0, 258):  # WAIT_OBJECT_0 / WAIT_TIMEOUT
                raise ctypes.WinError(ctypes.get_last_error())
            return status == 0
        finally:
            kernel.CloseHandle(handle)
    try:
        if sys.platform == "linux":
            # A container's init might leave an exited, reparented editor zombie.
            return Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[0] == "Z"
        os.kill(pid, 0)
        return False
    except (FileNotFoundError, ProcessLookupError):
        return True


def await_restored(state: Path, first_pid: int) -> list[dict]:
    deadline = time.monotonic() + 180
    while time.monotonic() < deadline:
        failed = state / "failure.txt"
        if failed.is_file():
            raise RuntimeError(failed.read_text(encoding="utf-8"))
        if (state / "restored.json").is_file():
            events = [json.loads((state / f"{stage}.json").read_text(encoding="utf-8")) for stage in STAGES]
            pids = [int(event["pid"]) for event in events]
            if ([event["stage"] for event in events] != STAGES or len(set(pids)) != 3
                    or pids[:2] != [first_pid, first_pid] or pids[2] != pids[3]):
                raise RuntimeError(f"Expected three independent editor processes: {events}")
            if all(editor_exited(pid) for pid in set(pids)):
                if any(not (state / f"closed-{pid}.json").is_file() for pid in pids):
                    raise RuntimeError("An editor exited without its fixture shutdown receipt")
                return events
        time.sleep(0.1)
    raise RuntimeError("Timed out waiting for the independent upgrade and rollback relaunches")


def candidate_config(state: Path, candidate: Release, worker_hash: str) -> dict[str, str]:
    data = "home/Library/Application Support" if sys.platform == "darwin" else "data"
    return {"candidate": candidate.version, "candidate_manifest": candidate.manifest_hash,
            "worker_hash": worker_hash, "data_directory": (state / data).as_posix()}


def launch_editor(project: Path, state: Path, godot: str, env: dict[str, str]) -> int:
    console_log = state / "editor-console.log"
    engine_log = state / "editor.log"
    with console_log.open("w", encoding="utf-8") as log:
        process = subprocess.Popen([godot, "--headless", "--editor", "--path", str(project),
                                    "--log-file", str(engine_log)],
                                   env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            code = process.wait(timeout=120)
        finally:
            # Detached editors and installers have their own deadlines.
            # Never turn a receipt PID or an old process group into a kill target.
            if process.poll() is None:
                process.kill()
                process.wait(timeout=10)
    output = "\n".join(path.read_text(encoding="utf-8", errors="replace")
                       for path in (console_log, engine_log) if path.is_file())
    reason = failure_reason(code, output)
    if reason:
        raise RuntimeError(f"Editor: {reason}\n{output[-8000:]}")
    if not engine_log.is_file():
        raise RuntimeError("The editor did not create its requested Godot log")
    return process.pid


def check_editor_diagnostics(state: Path) -> None:
    diagnostics = [entry.read_text(encoding="utf-8") for entry in state.glob("diagnostics-*.log")]
    if diagnostics:
        raise RuntimeError("Editor emitted an unexpected diagnostic:\n" + "\n".join(diagnostics))


def run_standalone(project: Path, state: Path, godot: str, env: dict[str, str],
                   installed: Release, worker_hash: str, stage: str) -> dict:
    config = dict(candidate_config(state, installed, worker_hash), standalone=stage)
    (state / "fixture.json").write_text(json.dumps(config), encoding="utf-8")
    pid = launch_editor(project, state, godot, env)
    check_editor_diagnostics(state)
    result = state / f"{stage}.json"
    if not result.is_file() or not (state / f"closed-{pid}.json").is_file():
        raise RuntimeError(f"The {stage} editor did not report startup and shutdown")
    receipt = json.loads(result.read_text(encoding="utf-8"))
    if receipt["pid"] != pid or receipt["stage"] != stage or receipt["detail"].get("version") != installed.version:
        raise RuntimeError(f"The {stage} editor did not verify the exact installed release: {receipt}")
    if stage in ("fresh", "manual-upgraded") and receipt["detail"].get("worker_sha256") != worker_hash:
        raise RuntimeError(f"The {stage} editor did not verify the matching portable worker")
    if stage in ("manual-upgraded", "manual-restored") and receipt["detail"].get("history_preserved") is not True:
        raise RuntimeError(f"The {stage} editor did not restore the saved History")
    return receipt


def run_manual_migration(project: Path, state: Path, godot: str, env: dict[str, str],
                         prior: Release, candidate: Release, worker_hash: str, staged_addon: Path) -> list[dict]:
    events = [run_standalone(project, state, godot, env, prior, worker_hash, "manual-prior")]
    target = project / ADDON
    backup = state / "manual-backup"
    # Each launch is directly owned and fully exited before any replacement.
    target.rename(backup)
    staged_addon.rename(target)
    events.append(run_standalone(project, state, godot, env, candidate, worker_hash, "manual-upgraded"))
    target.rename(staged_addon)
    backup.rename(target)
    events.append(run_standalone(project, state, godot, env, prior, worker_hash, "manual-restored"))
    return events


def run_roundtrip(project: Path, state: Path, godot: str, env: dict[str, str],
                  prior: Release, candidate: Release, worker_hash: str) -> list[dict]:
    requests: list[tuple[str, bool]] = []
    with loopback_server(candidate, requests) as server:
        config = dict(candidate_config(state, candidate, worker_hash),
                      origin=f"http://127.0.0.1:{server.server_port}", cdn=CDN_URL,
                      prior=prior.version, prior_manifest=prior.manifest_hash)
        (state / "fixture.json").write_text(json.dumps(config), encoding="utf-8")
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            pid = launch_editor(project, state, godot, env)
            events = await_restored(state, pid)
        finally:
            server.shutdown()
            thread.join(timeout=5)
    check_editor_diagnostics(state)
    if requests != [("/latest", False), ("/download", False), ("/cdn", False)]:
        raise RuntimeError(f"Unexpected or credentialed loopback requests: {requests}")
    return events


def prepare_editor_project(project: Path, godot: str, env: dict[str, str]) -> None:
    fixture = project / "addons/roundtrip_fixture"
    fixture.mkdir()
    shutil.copyfile(ROOT / "tests/fixtures/analysis_release_roundtrip.gd", fixture / "fixture.gd")
    (fixture / "plugin.cfg").write_text('[plugin]\nname="Analysis release fixture"\nscript="fixture.gd"\n', encoding="ascii")
    (project / "user-game.txt").write_bytes(PROJECT_CONTENT)
    (project / "project.godot").write_text(
        'config_version=5\n[application]\nconfig/name="Orca analysis release fixture"\n'
        '[rendering]\nrenderer/rendering_method="gl_compatibility"\n'
        '[editor_plugins]\nenabled=PackedStringArray("res://addons/roundtrip_fixture/plugin.cfg", '
        '"res://addons/orca/plugin.cfg")\n', encoding="ascii")
    if not import_ci_project(project, godot, env):
        raise RuntimeError("The verified addon could not be imported in the disposable editor")


def derive_test_update(state: Path, candidate: Release, validated_addon: Path) -> Release:
    """Build a strictly newer, local-only updater control from the verified candidate."""
    major, minor, patch = map(int, candidate.version.split("."))
    version = f"{major}.{minor}.{patch + 1}"
    source = state / "update-control-addon"
    shutil.copytree(validated_addon, source)
    cfg = source / "plugin.cfg"
    original = f'version="{candidate.version}"'.encode("ascii")
    data = cfg.read_bytes()
    if data.count(original) != 1:
        raise ValueError("Cannot derive the control ZIP from ambiguous plugin version metadata")
    cfg.write_bytes(data.replace(original, f'version="{version}"'.encode("ascii")))
    catalog = source / packaging.HELPER_CATALOG
    pins = json.loads(catalog.read_bytes())
    pins["version"] = version
    catalog.write_text(json.dumps(pins, separators=(",", ":")), encoding="utf-8")
    minimum = json.loads((source / packaging.MANIFEST).read_bytes())["min_godot"]
    result = state / "local-update-control.zip"
    packaging.build(source, result, version=version, min_godot=minimum)
    return snapshot_release(result, state / "update-target.zip")


def verify_companions(project: Path, release: Release, companions: list[Path]) -> None:
    data = bounded_bytes(project / ADDON / packaging.HELPER_CATALOG, packaging.MAX_HELPER_CATALOG)
    packaging.check_source_helper_catalog(data, release.version)
    entries = {row["asset"]: row for row in json.loads(data)["helpers"]}
    for companion in companions:
        entry = entries.get(companion.name, {})
        if entry.get("sha256") != hashlib.sha256(companion.read_bytes()).hexdigest() or entry.get("size") != companion.stat().st_size:
            raise ValueError(f"The {release.version} ZIP does not pin the exact companion: {companion.name}")


def exercise(state: Path, godot: str, prior_path: Path, candidate_path: Path, companion: Path, *,
             manual_prior: bool = False, update_target: Path | None = None) -> None:
    editor = tracked_editor_path(Path(godot))
    env = isolated_env(state)
    fresh_state = state / "fresh"
    fresh_state.mkdir()
    fresh_env = isolated_env(fresh_state)
    prior = snapshot_release(prior_path, state / "prior.zip")
    candidate = snapshot_release(candidate_path, state / "candidate.zip")
    if tuple(map(int, prior.version.split("."))) >= tuple(map(int, candidate.version.split("."))):
        raise ValueError("Candidate must be newer than the prior release")
    if sys.platform == "win32" and tuple(map(int, prior.version.split("."))) < (1, 14, 0) and not manual_prior:
        raise ValueError("Published Windows versions before 1.14 cannot safely self-update; use --manual-prior")
    validator = validator_project(state)
    game = state / "project"
    fresh_project = fresh_state / "project"
    extract_verified(prior, game, validator, godot, env)
    extract_verified(candidate, fresh_project, validator, godot, fresh_env)
    worker_data = bounded_bytes(companion, packaging.MAX_ANALYSIS_WORKER)
    if f"native/{companion.name}" not in packaging.ANALYSIS_WORKERS:
        raise ValueError("Supply a platform analysis_worker executable with its release filename")
    packaging.validate_platform_helpers({f"native/{companion.name}": worker_data}, require_all=False)
    worker = state / companion.name
    worker.write_bytes(worker_data)
    worker_hash = hashlib.sha256(worker_data).hexdigest()
    companions = [worker]
    if sys.platform == "win32":
        name = "credential_helper_windows.x86_64.exe"
        data = bounded_bytes(candidate_path.parent / name, packaging.MAX_FILE)
        packaging.validate_platform_helpers({f"native/{name}": data}, require_all=False)
        helper = state / name
        helper.write_bytes(data)
        companions.append(helper)
    verify_companions(fresh_project, candidate, companions)
    for asset in companions:
        cache_packaged_companion(fresh_project, fresh_state, asset)
        cache_packaged_companion(fresh_project, state, asset)

    if manual_prior:
        staged_addon = state / "manual-addon"
        shutil.copytree(fresh_project / ADDON, staged_addon)
        newer = snapshot_release(update_target, state / "update-target.zip") if update_target else derive_test_update(state, candidate, staged_addon)
        if tuple(map(int, newer.version.split("."))) <= tuple(map(int, candidate.version.split("."))):
            raise ValueError("The updater control ZIP must be strictly newer than the candidate")
        control = state / "updater"
        control.mkdir()
        control_env = isolated_env(control)
        auto_game = control / "project"
        extract_verified(candidate, auto_game, validator, godot, control_env)
        next_project = control / "validation"
        extract_verified(newer, next_project, validator, godot, control_env)
        verify_companions(next_project, newer, companions)
        for asset in companions:
            cache_packaged_companion(auto_game, control, asset)

    prepare_editor_project(fresh_project, godot, fresh_env)
    fresh = run_standalone(fresh_project, fresh_state, str(editor), fresh_env, candidate, worker_hash, "fresh")
    prepare_editor_project(game, godot, env)
    report = {"prior": {"version": prior.version, "sha256": prior.sha256},
              "candidate": {"version": candidate.version, "sha256": candidate.sha256}, "fresh": fresh}
    if manual_prior:
        manual = run_manual_migration(game, state, str(editor), env, prior, candidate, worker_hash, staged_addon)
        prepare_editor_project(auto_game, godot, control_env)
        report["manual_migration"] = manual
        report["updater_control"] = {"version": newer.version, "sha256": newer.sha256, "derived": update_target is None}
        report["events"] = run_roundtrip(auto_game, control, str(editor), control_env, candidate, newer, worker_hash)
    else:
        report["events"] = run_roundtrip(game, state, str(editor), env, prior, candidate, worker_hash)
    print(json.dumps(report, indent=2))
    print("analysis_release_roundtrip: PASS")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prior", type=Path, required=True, help="Trusted prior updater-format release or source-test ZIP")
    parser.add_argument("--candidate", type=Path, required=True, help="Trusted exact newer updater-format ZIP")
    parser.add_argument("--analysis-worker", type=Path, required=True, help="Matching local candidate release companion")
    parser.add_argument("--manual-prior", action="store_true",
                        help="Qualify prior migration manually, then run the candidate's real updater against a newer test-only ZIP")
    parser.add_argument("--update-target", type=Path,
                        help="Newer locally packaged updater-control ZIP for --manual-prior (otherwise derive one in the fixture)")
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN"))
    parser.add_argument("--temp-parent", type=Path, default=os.environ.get("ORCA_TEST_TMPDIR"))
    args = parser.parse_args()
    if args.update_target and not args.manual_prior:
        parser.error("--update-target requires --manual-prior")
    if sys.platform != "linux" and not (
        sys.platform in ("darwin", "win32") and os.environ.get("GITHUB_ACTIONS") == "true"
        and os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted"
    ):
        parser.error("Use Linux isolation or a disposable GitHub-hosted Windows/macOS runner")
    godot = shutil.which(args.godot) if args.godot else None
    if not godot:
        parser.error("Set GODOT_BIN or pass --godot to an executable")
    parent = args.temp_parent
    if parent is None and sys.platform == "win32":
        parent = Path(os.environ["RUNNER_TEMP"])
    if parent is not None and not parent.is_dir():
        parser.error("--temp-parent must be an existing directory")
    with tempfile.TemporaryDirectory(prefix="orca-rt-", dir=parent, ignore_cleanup_errors=sys.platform == "win32") as temp:
        state = Path(temp).resolve()
        try:
            exercise(state, str(Path(godot).resolve()), args.prior, args.candidate, args.analysis_worker,
                     manual_prior=args.manual_prior, update_target=args.update_target)
        except (OSError, ValueError, KeyError, RuntimeError, subprocess.TimeoutExpired, zipfile.BadZipFile) as error:
            print(f"analysis_release_roundtrip: FAIL: {error}", file=sys.stderr)
            for directory in (state, state / "fresh", state / "updater"):
                for name in (*(f"{stage}.json" for stage in [*STAGES, "fresh", "manual-prior", "manual-upgraded", "manual-restored"]),
                             "project/.orca-update/result.json", "project/.orca-update/worker.json"):
                    record = directory / name
                    if record.is_file():
                        print(f"{record.relative_to(state)}: {record.read_text(encoding='utf-8')}", file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
