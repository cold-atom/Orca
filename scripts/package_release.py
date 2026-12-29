#!/usr/bin/env python3
"""Build a binary-free Orca ZIP and separately published native helper assets."""

from __future__ import annotations

import argparse
import ast
import configparser
import hashlib
import json
import re
import stat
import struct
import zipfile
from pathlib import Path

FORMAT = "orca-update-v1"
HELPER_FORMAT = "orca-native-helpers-v1"
MAX_ARCHIVE = 32 * 1024 * 1024
MAX_TOTAL = 128 * 1024 * 1024
MAX_FILE = 8 * 1024 * 1024
MAX_PDF_WORKER = 12 * 1024 * 1024
MAX_ANALYSIS_WORKER = 32 * 1024 * 1024
MAX_FILES = 2048
MAX_HELPER_CATALOG = 8192
MANIFEST = "update_manifest.json"
HELPER_CATALOG = "native_helpers.json"
EXECUTABLES = {
    f"native/credential_helper_{platform}.{arch}{suffix}"
    for platform, suffix in [("linux", ""), ("macos", ""), ("windows", ".exe")]
    for arch in ("x86_64", "arm64")
}
REQUIRED_HELPERS = {
    "native/credential_helper_linux.x86_64",
    "native/credential_helper_windows.x86_64.exe",
    "native/credential_helper_macos.arm64",
    "native/credential_helper_macos.x86_64",
}
PDF_WORKERS = {name.replace("credential_helper_", "pdf_worker_", 1) for name in REQUIRED_HELPERS}
PDF_NOTICES = "native/PDF-WORKER-NOTICES.txt"
ANALYSIS_WORKERS = {name.replace("credential_helper_", "analysis_worker_", 1) for name in REQUIRED_HELPERS}
ANALYSIS_NOTICES = "native/ANALYSIS-WORKER-NOTICES.txt"
WORKER_LIMITS = {
    **dict.fromkeys(PDF_WORKERS, MAX_PDF_WORKER),
    **dict.fromkeys(ANALYSIS_WORKERS, MAX_ANALYSIS_WORKER),
}
WORKSPACE_SERVICE = "scripts/blender_workspace_service.gd"
WORKSPACE_RUNTIME = {"blender/workspace_connector.py", "blender/workspace_contract.py"}
LIVE_SERVICE = "scripts/blender_session_service.gd"
LIVE_RUNTIME = WORKSPACE_RUNTIME | {"blender/live_session.py", "blender/live_export.py"}
SNAPSHOT_CLIENT = "scripts/file_reference_snapshots.gd"
SNAPSHOT_BROKER = "native/file_reference_snapshots.py"
ISOLATED_RUNTIME = "native/isolated_runtime.py"
ISOLATED_CATALOG = "scripts/isolated_resource_catalog.gd"
ISOLATED_MODULE_PINS = {
    ISOLATED_RUNTIME: "RUNTIME_PIN",
    "native/isolated_results.py": "RESULTS_PIN",
    "native/isolated_resources.py": "RESOURCES_PIN",
    "native/isolated_bridge.py": "BRIDGE_PIN",
}
ISOLATED_SCRIPTS = {
    SNAPSHOT_CLIENT,
    ISOLATED_CATALOG,
    "scripts/file_references.gd",
    "scripts/isolated_job_preview.gd",
    "scripts/isolated_job_proposal.gd",
    "scripts/isolated_job_review_card.gd",
    "scripts/isolated_resource_proposal.gd",
    "scripts/isolated_tools_panel.gd",
}
# Missing .uid sidecars would be generated on import and invalidate the installed manifest.
ISOLATED_COMPONENTS = (
    ISOLATED_SCRIPTS | {path + ".uid" for path in ISOLATED_SCRIPTS}
    | {SNAPSHOT_BROKER} | ISOLATED_MODULE_PINS.keys()
)
ISOLATED_SCRIPT_REFERENCE = re.compile(
    rb'"res://addons/orca/(?:' + b"|".join(re.escape(path.encode()) for path in sorted(ISOLATED_SCRIPTS)) + rb')"'
)
COMPILED_SUFFIXES = {".a", ".dll", ".dylib", ".exe", ".lib", ".o", ".obj", ".pyc", ".pyd", ".pyo", ".so", ".wasm"}
RESERVED = {"CON", "PRN", "AUX", "NUL"} | {
    f"{prefix}{number}" for prefix in ("COM", "LPT") for number in range(1, 10)
}


def stable_version(value: str) -> bool:
    return bool(re.fullmatch(r"(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})", value))


def safe_path(path: str) -> bool:
    return (
        0 < len(path) <= 240
        and bool(re.fullmatch(r"[A-Za-z0-9_\-. /]+", path))
        and all(
            part and not part.startswith(".") and not part.endswith((".", " "))
            and part.split(".", 1)[0].upper() not in RESERVED
            for part in path.split("/")
        )
    )


def validate_platform_helpers(files: dict[str, bytes], *, require_all: bool = True) -> None:
    """Catch missing/misnamed CI artifacts; native execution tests remain required."""
    missing = REQUIRED_HELPERS - files.keys()
    if require_all and missing:
        raise ValueError("Missing required platform helpers: " + ", ".join(sorted(missing)))
    pdf = files.keys() & PDF_WORKERS
    if require_all and pdf and pdf != PDF_WORKERS:
        raise ValueError("Incomplete PDF worker platform set")
    missing = ANALYSIS_WORKERS - files.keys()
    if require_all and missing:
        raise ValueError("Incomplete analysis worker platform set: " + ", ".join(sorted(missing)))
    if not files or files.keys() - REQUIRED_HELPERS - WORKER_LIMITS.keys():
        raise ValueError("Only supported tested native helper assets may be published")
    for name, data in files.items():
        if len(data) > WORKER_LIMITS.get(name, MAX_FILE):
            raise ValueError("Native helper exceeds its asset limit: " + name)
        valid = False
        if "linux" in name:
            valid = len(data) >= 64 and data[:6] == b"\x7fELF\x02\x01" and struct.unpack_from("<H", data, 18)[0] == 62 and struct.unpack_from("<H", data, 16)[0] in (2, 3)
        elif "windows" in name:
            if len(data) >= 64 and data[:2] == b"MZ":
                offset = struct.unpack_from("<I", data, 60)[0]
                valid = 64 <= offset <= len(data) - 24 and data[offset:offset + 4] == b"PE\0\0" and struct.unpack_from("<H", data, offset + 4)[0] == 0x8664
        else:
            cpu = 0x100000C if name.endswith("arm64") else 0x1000007
            valid = len(data) >= 64 and data[:4] == b"\xcf\xfa\xed\xfe" and struct.unpack_from("<I", data, 4)[0] == cpu and struct.unpack_from("<I", data, 12)[0] == 2
        if not valid:
            raise ValueError("Helper has the wrong native format/architecture: " + name)


def native_binary(data: bytes) -> bool:
    return data.startswith((
        b"\x7fELF", b"MZ", b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xcf", b"\xce\xfa\xed\xfe",
        b"\xfe\xed\xfa\xce", b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca", b"\xca\xfe\xba\xbf",
        b"\xbf\xba\xfe\xca", b"\0asm", b"!<arch>\n", b"!<thin>\n",
    ))


def helper_catalog(files: dict[str, bytes], version: str, require_all: bool) -> dict:
    validate_platform_helpers(files, require_all=require_all)
    return {"format": HELPER_FORMAT, "version": version, "helpers": [
        {"platform": Path(name).name.split(".", 1)[0].rsplit("_", 1)[1],
         "architecture": name.removesuffix(".exe").split(".")[-1], "asset": Path(name).name,
         "size": len(data), "sha256": hashlib.sha256(data).hexdigest()}
        for name, data in sorted(files.items())
    ]}


def python_string_constants(source: bytes, path: str, names: set[str]) -> dict[str, str]:
    """Read literal top-level declarations without importing an addon module."""
    try:
        statements = ast.parse(source, filename=path).body
    except (SyntaxError, RecursionError) as error:
        raise ValueError("Invalid isolated Python source: " + path) from error
    constants = {}
    for statement in statements:
        if isinstance(statement, ast.Assign):
            targets = statement.targets
        elif isinstance(statement, (ast.AnnAssign, ast.AugAssign)):
            targets = [statement.target]
        else:
            continue
        for target in targets:
            if not isinstance(target, ast.Name) or target.id not in names:
                continue
            value = statement.value
            if (target.id in constants or isinstance(statement, ast.AugAssign)
                    or not isinstance(value, ast.Constant) or not isinstance(value.value, str)):
                raise ValueError(f"Invalid or duplicate {target.id} declaration in {path}")
            constants[target.id] = value.value
    return constants


def check_isolated_runtime(files: dict[str, bytes]) -> None:
    """Validate the complete isolated feature and pins against the packaged bytes."""
    # A pre-feature package legitimately has none of these paths or references.
    if ISOLATED_COMPONENTS.isdisjoint(path.lower() for path in files) and not any(
        ISOLATED_SCRIPT_REFERENCE.search(data) for name, data in files.items() if name.endswith((".gd", ".tscn"))
    ):
        return
    missing = sorted(path for path in ISOLATED_COMPONENTS if not files.get(path))
    if missing:
        raise ValueError("Isolated runtime is incomplete: " + ", ".join(missing))

    broker = files[SNAPSHOT_BROKER]
    if len(broker) > 24 * 1024:
        raise ValueError("File reference broker exceeds its size limit: " + SNAPSHOT_BROKER)
    broker_identity = {
        "BROKER": f"res://addons/orca/{SNAPSHOT_BROKER}",
        "BROKER_SHA256": hashlib.sha256(broker).hexdigest(),
    }
    for name, value in broker_identity.items():
        declarations = re.findall(rb"(?m)^const[ \t]+" + name.encode() + rb"\b[^\r\n]*", files[SNAPSHOT_CLIENT])
        if declarations != [f'const {name} := "{value}"'.encode()]:
            raise ValueError("Missing or mismatched file reference broker: " + name)

    pins = python_string_constants(broker, SNAPSHOT_BROKER, set(ISOLATED_MODULE_PINS.values()))
    for path, name in ISOLATED_MODULE_PINS.items():
        data = files[path]
        if len(data) > 128 * 1024:
            raise ValueError("Isolated module exceeds its size limit: " + path)
        if pins.get(name) != hashlib.sha256(data).hexdigest():
            raise ValueError("Missing or mismatched isolated module: " + path)

    runtime_version = python_string_constants(files[ISOLATED_RUNTIME], ISOLATED_RUNTIME, {"VERSION"}).get("VERSION", "")
    requirements = re.findall(rb'(?m)^[ \t]*"requires_version":[ \t]*"([^"\r\n]+)",?[ \t]*\r?$', files[ISOLATED_CATALOG])
    if not stable_version(runtime_version) or set(requirements) != {runtime_version.encode()}:
        raise ValueError("Isolated Python runtime version does not match the dependency catalog")


def check_source_helper_catalog(data: bytes, version: str) -> None:
    """Keep version-matched pre-pinned catalogs usable without local binaries."""
    try:
        catalog = json.loads(data.decode("utf-8"))
    except (ValueError, RecursionError) as error:
        raise ValueError("Invalid source helper catalog") from error
    if (not isinstance(catalog, dict) or catalog.keys() != {"format", "version", "helpers"}
            or catalog["format"] != HELPER_FORMAT or catalog["version"] != version
            or not isinstance(catalog["helpers"], list) or not catalog["helpers"]):
        raise ValueError("Source helper catalog is invalid or does not match the plugin version")


def build(addon: Path, output: Path, version: str | None = None, min_godot: str = "4.7.2", *, require_platform_helpers: bool = False, write_manifest: bool = False, helper_assets: Path | None = None) -> dict:
    if addon.is_symlink() or any(parent.is_symlink() for parent in addon.parents):
        raise ValueError("Addon paths must not traverse symlinks")
    if output.resolve().is_relative_to(addon.resolve()):
        raise ValueError("Release output must be outside the source addon")
    if helper_assets is not None and (helper_assets.resolve().is_relative_to(addon.resolve()) or helper_assets.is_symlink() or any(parent.is_symlink() for parent in helper_assets.parents)):
        raise ValueError("Helper assets must be outside the addon and must not traverse symlinks")
    if require_platform_helpers and helper_assets is None:
        raise ValueError("Official packaging requires a separate --helper-assets directory")
    files, seen, total, helpers = [], set(), 0, {}
    for source in sorted(addon.rglob("*")):
        if source.is_symlink():
            raise ValueError("Release symlinks are forbidden")
        relative = source.relative_to(addon).as_posix()
        if source.is_dir():
            if not safe_path(relative):
                raise ValueError(f"Unsupported release directory: {relative}")
            continue
        if not source.is_file():
            raise ValueError("Only regular release files are supported")
        if source.suffix == ".import" or relative == MANIFEST:
            continue
        if relative == HELPER_CATALOG and helper_assets is not None:
            if source.stat().st_size > MAX_HELPER_CATALOG:
                raise ValueError("Source helper catalog exceeds its limit")
            continue
        if not safe_path(relative) or relative.lower() in seen:
            raise ValueError(f"Unsupported/duplicate release path: {relative}")
        if relative.startswith("native/credential_helper_") and relative not in EXECUTABLES:
            raise ValueError("Unknown credential helper filename: " + relative)
        if relative.startswith("native/pdf_worker_") and relative not in PDF_WORKERS:
            raise ValueError("Unknown PDF worker filename: " + relative)
        if relative.startswith("native/analysis_worker_") and relative not in ANALYSIS_WORKERS:
            raise ValueError("Unknown analysis worker filename: " + relative)
        size = source.stat().st_size
        external = relative in EXECUTABLES or relative in WORKER_LIMITS
        if not external:
            total += size
        limit = WORKER_LIMITS.get(relative, MAX_FILE)
        if relative == HELPER_CATALOG:
            limit = MAX_HELPER_CATALOG
        if size > limit or total > MAX_TOTAL or len(files) >= MAX_FILES:
            raise ValueError("Release exceeds its bounded file/count/size contract")
        if external and helper_assets is None:
            continue
        with source.open("rb") as stream:
            data = stream.read(limit + 1)
        if len(data) != size:
            raise ValueError("A release source changed while packaging")
        if external:
            helpers[relative] = data
            continue
        if native_binary(data) or source.suffix.lower() in COMPILED_SUFFIXES:
            raise ValueError("Compiled files are forbidden in the plugin ZIP: " + relative)
        files.append((relative, data))
        seen.add(relative.lower())
    packaged = dict(files)
    if not {"plugin.cfg", "orca.gd"}.issubset(packaged):
        raise ValueError("Required addon files are missing")
    config = configparser.ConfigParser(interpolation=None)
    try:
        config.read_string(packaged["plugin.cfg"].decode("utf-8"), source="plugin.cfg")
    except (UnicodeError, configparser.Error) as error:
        raise ValueError("Invalid packaged plugin.cfg") from error
    plugin = config["plugin"] if config.has_section("plugin") else {}
    actual = plugin.get("version", "").strip('"')
    version = actual if version is None else version
    if plugin.get("version") != f'"{version}"' or not stable_version(version) or not stable_version(min_godot):
        raise ValueError("Stable release version must match plugin.cfg")
    if plugin.get("name") != '"Orca"' or plugin.get("script") != '"orca.gd"':
        raise ValueError("Unexpected plugin identity")
    if WORKSPACE_SERVICE in seen and (missing := WORKSPACE_RUNTIME - seen):
        raise ValueError("Blender workspace runtime is incomplete: " + ", ".join(sorted(missing)))
    if LIVE_SERVICE in seen and (missing := LIVE_RUNTIME - seen):
        raise ValueError("Blender live-authoring runtime is incomplete: " + ", ".join(sorted(missing)))
    check_isolated_runtime(packaged)
    if HELPER_CATALOG in packaged:
        check_source_helper_catalog(packaged[HELPER_CATALOG], version)
    catalog_payload = None
    release_notices = {}
    if helper_assets is not None:
        pdf = helpers.keys() & PDF_WORKERS
        if require_platform_helpers and (PDF_NOTICES.lower() in seen or "scripts/pdf_attachment_worker.gd" in seen) and not pdf:
            raise ValueError("Incomplete PDF worker platform set")
        catalog = helper_catalog(helpers, version, require_platform_helpers)
        worker_notices = (("PDF", PDF_WORKERS, PDF_NOTICES), ("Analysis", ANALYSIS_WORKERS, ANALYSIS_NOTICES))
        for component, workers, notice in worker_notices:
            if helpers.keys() & workers:
                data = packaged.get(notice, b"")
                if not data.strip():
                    raise ValueError(f"{component} worker redistribution requires its third-party notices")
                release_notices[notice] = data
        catalog_payload = json.dumps(catalog, separators=(",", ":"), ensure_ascii=True).encode()
        if (HELPER_CATALOG in seen or len(files) >= MAX_FILES or len(catalog_payload) > MAX_HELPER_CATALOG
                or total + len(catalog_payload) > MAX_TOTAL):
            raise ValueError("Helper catalog collides with source files or exceeds package limits")
        installed_catalog = addon / HELPER_CATALOG
        if installed_catalog.exists() and not write_manifest and installed_catalog.read_bytes() != catalog_payload:
            raise ValueError("Source helper catalog differs from the tested assets; reuse the exact accepted binaries or explicitly regenerate with --write-manifest")
        files.append((HELPER_CATALOG, catalog_payload))
        for name in (*helpers, *release_notices):
            destination = helper_assets / Path(name).name
            if destination.exists() or destination.is_symlink():
                raise ValueError("Refusing to overwrite an existing helper release asset")
    manifest = {
        "format": FORMAT, "version": version, "min_godot": min_godot,
        "files": [
            {"path": name, "size": len(data), "sha256": hashlib.sha256(data).hexdigest(), "executable": False}
            for name, data in files
        ],
    }
    payload = json.dumps(manifest, separators=(",", ":"), ensure_ascii=True).encode()
    if len(payload) > 512 * 1024:
        raise ValueError("Release manifest exceeds its limit")
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.exists():
        raise ValueError("Refusing to overwrite an existing release archive")
    with zipfile.ZipFile(output, "x", compression=zipfile.ZIP_DEFLATED, allowZip64=False) as archive:
        for name, data in files + [(MANIFEST, payload)]:
            info = zipfile.ZipInfo("addons/orca/" + name, date_time=(2026, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3
            info.external_attr = (stat.S_IFREG | 0o644) << 16
            archive.writestr(info, data)
    if output.stat().st_size > MAX_ARCHIVE:
        output.unlink()
        raise ValueError("Compressed release exceeds the archive limit")
    digest = hashlib.sha256(output.read_bytes()).hexdigest()
    output.with_suffix(output.suffix + ".sha256").write_text(f"{digest}  {output.name}\n", encoding="ascii")
    if helper_assets is not None:
        helper_assets.mkdir(parents=True, exist_ok=True)
        for name, data in helpers.items():
            destination = helper_assets / Path(name).name
            with destination.open("xb") as stream:
                stream.write(data)
            destination.chmod(0o755)
        for name, data in release_notices.items():
            with (helper_assets / Path(name).name).open("xb") as stream:
                stream.write(data)
    if write_manifest:
        # Explicit release preparation for commit-based Asset Library installs.
        (addon / MANIFEST).write_bytes(payload)
        if catalog_payload is not None:
            (addon / HELPER_CATALOG).write_bytes(catalog_payload)
    return {"version": version, "size": output.stat().st_size, "sha256": digest, "files": len(files)}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--addon", type=Path, default=Path("addons/orca"))
    parser.add_argument("--version", help="Must match plugin.cfg; omit to use its version")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--require-platform-helpers", action="store_true", help="Require all four tested credential helpers and analysis workers for separate publication, never inside the ZIP")
    parser.add_argument("--helper-assets", type=Path, help="Write separate native release assets and embed their exact hash catalog in the ZIP")
    parser.add_argument("--write-manifest", action="store_true", help="Also write the generated manifest and helper catalog into source for an Asset Library release commit")
    args = parser.parse_args()
    result = build(args.addon, args.output, args.version, require_platform_helpers=args.require_platform_helpers, write_manifest=args.write_manifest, helper_assets=args.helper_assets)
    print(json.dumps(result, sort_keys=True))


if __name__ == "__main__":
    main()
