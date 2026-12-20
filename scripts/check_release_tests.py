"""Require a successful Tests matrix for the exact tag prepared for publication."""

import json
import os
import re
import subprocess


ENGINE_JOBS = {"Godot 4.7.2", "Godot 4.8"}


def github_get(path, **fields):
    command = ["gh", "api", "--method", "GET", path]
    for key, value in fields.items():
        command.extend(["-f", f"{key}={value}"])
    return json.loads(subprocess.check_output(command, text=True, timeout=30))


def require_tested_tag(repository, tag, commit, get=github_get):
    if not re.fullmatch(r"v(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})", tag):
        raise ValueError("Expected the selected stable release tag")
    if not re.fullmatch(r"[0-9a-f]{40}", commit):
        raise ValueError("The package job did not record a valid commit SHA")
    prefix = f"repos/{repository}"
    reference = get(f"{prefix}/git/ref/tags/{tag}")["object"]
    for _ in range(4):
        if reference["type"] != "tag":
            break
        reference = get(f"{prefix}/git/tags/{reference['sha']}")["object"]
    if reference.get("type") != "commit" or reference.get("sha") != commit:
        raise ValueError("The selected tag no longer identifies the packaged commit")

    runs = get(f"{prefix}/actions/workflows/tests.yml/runs", branch=tag, head_sha=commit,
               event="push", status="success", per_page=20)
    for run in runs["workflow_runs"]:
        if (run.get("head_sha"), run.get("head_branch"), run.get("event"), run.get("conclusion")) != (
            commit, tag, "push", "success"
        ):
            continue
        jobs = get(f"{prefix}/actions/runs/{run['id']}/attempts/{run['run_attempt']}/jobs", per_page=100)["jobs"]
        passed = {job["name"] for job in jobs if job.get("conclusion") == "success"}
        if ENGINE_JOBS <= passed:
            return run["id"]
    raise ValueError("The selected tag needs a passing Tests run with both Godot matrix jobs")


if __name__ == "__main__":
    try:
        run_id = require_tested_tag(os.environ["GH_REPO"], os.environ["RELEASE_TAG"], os.environ["PACKAGE_COMMIT"])
    except (ValueError, KeyError, subprocess.SubprocessError) as error:
        raise SystemExit(f"Release tests gate: {error}") from error
    print(f"Verified Godot 4.7.2 and 4.8 in Tests run {run_id}.")
