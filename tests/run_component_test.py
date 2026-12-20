#!/usr/bin/env python3
"""Run a direct Godot component case against the already imported project."""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import re
import shutil

from run_editor_test import execute


MARKERS = {
    "account_service_test.gd": "Account service tests: PASS",
    "hosted_defaults_test.gd": "Hosted defaults: PASS",
    "native_helper_service_test.gd": "Native helper catalog/header tests: PASS",
    "update_service_test.gd": "Update service: PASS",
}
FAILURE_COUNTS = {
    "auto_apply_test.gd",
    "blender_asset_validator_test.gd",
    "mcp_test.gd",
    "practical_authoring_test.gd",
    "project_change_journal_test.gd",
    "project_exploration_test.gd",
    "startup_verification_test.gd",
}


def parse_error(message: str, location: str) -> re.Pattern[str]:
    return re.compile(re.escape("SCRIPT ERROR: Parse Error: " + message)
                      + r"\nat: GDScript::reload \(res://" + location + r"\)")


DUPLICATE_MEMBER = 'Variable "value" has the same name as a previously declared variable.'
UNCLOSED_PARAMETERS = 'Expected closing ")" after function parameters.'
EXPECTED_DIAGNOSTICS = {
    "auto_apply_test.gd": (
        parse_error(UNCLOSED_PARAMETERS, r"tests/auto_apply_fixture_\d+\.gd:2"),
    ),
    "diagnostics_service_test.gd": (
        parse_error("Expected parameter name.", r"invalid_fixture\.gd:3"),
        parse_error(DUPLICATE_MEMBER, r"duplicate_class_variable\.gd:4"),
        parse_error('There is already a variable named "value" declared in this scope.', r"duplicate_local_variable\.gd:5"),
    ),
    "game_process_service_test.gd": (
        re.compile(r"WARNING: Orca could not stop its owned game process during shutdown: Busy"
                   r"\nat: push_warning \(core/variant/variant_utility\.cpp:\d+\)"),
    ),
    "scene_proposal_test.gd": (
        parse_error(UNCLOSED_PARAMETERS, r"\.orca_scene_proposal_test_\d+/invalid\.gd:2"),
    ),
    "tools_test.gd": (
        parse_error(DUPLICATE_MEMBER, r"\.orca_tools_test_\d+/mutation_fixture\.gd:4"),
        parse_error('There is already a variable named "local" declared in this scope.', r"\.orca_tools_test_\d+/mutation_fixture\.gd:7"),
    ),
}


def run_case(binary: str, project: Path, case: str, env: dict[str, str]) -> bool:
    marker = MARKERS.get(case, Path(case).stem + (": 0 failures" if case in FAILURE_COUNTS else ": PASS"))
    command = [binary, "--headless", "--path", str(project), "--script", f"res://tests/{case}"]
    return execute(command, env, marker, expected_diagnostics=EXPECTED_DIAGNOSTICS.get(case, ()),
                   exact_marker=True, label=case)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("case")
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN"))
    parser.add_argument("--project", type=Path, default=Path("."))
    args = parser.parse_args()
    binary = shutil.which(args.godot) if args.godot else None
    if binary is None:
        parser.error("Set GODOT_BIN or pass --godot to an executable")
    if not re.fullmatch(r"[a-z0-9_]+_test\.gd", args.case) or not (args.project / "tests" / args.case).is_file():
        parser.error("Choose a test script in the project's tests directory")
    return 0 if run_case(binary, args.project, args.case, dict(os.environ)) else 1


if __name__ == "__main__":
    raise SystemExit(main())
