"""Offline checks for the release workflow's exact-tag and asset gates."""

import os
import re
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from check_release_tests import require_tested_tag


NATIVE_TARGETS = ("linux.x86_64", "macos.arm64", "macos.x86_64", "windows.x86_64.exe")
CREDENTIAL_ASSETS = [f"dist/credential_helper_{target}" for target in NATIVE_TARGETS]
PDF_NOTICES = "dist/PDF-WORKER-NOTICES.txt"
PDF_WORKERS = [f"dist/pdf_worker_{target}" for target in NATIVE_TARGETS]
ANALYSIS_ASSETS = [f"dist/analysis_worker_{target}" for target in NATIVE_TARGETS] + [
    "dist/ANALYSIS-WORKER-NOTICES.txt"
]


class ReleaseTestGateTest(unittest.TestCase):
    def setUp(self):
        self.commit = "1" * 40
        self.tag = "v1.13.0"
        self.repo = "owner/fixture"
        self.jobs = [
            {"name": "Godot 4.7.2", "conclusion": "success"},
            {"name": "Godot 4.8", "conclusion": "success"},
            {"name": "native-helpers / bundle", "conclusion": "success"},
            {"name": "blender-workspaces / native-workspace (macos-15)", "conclusion": "success"},
        ]
        self.run = {"id": 100, "run_attempt": 3, "head_sha": self.commit, "head_branch": self.tag,
                    "event": "push", "conclusion": "success"}
        self.tag_target = self.commit

    def api(self, path, **fields):
        if path.endswith(f"/git/ref/tags/{self.tag}"):
            return {"object": {"type": "tag", "sha": "2" * 40}}
        if path.endswith("/git/tags/" + "2" * 40):
            return {"object": {"type": "commit", "sha": self.tag_target, "url": "fixture"}}
        if path.endswith("/actions/workflows/tests.yml/runs"):
            self.assertEqual(fields["head_sha"], self.commit)
            self.assertEqual(fields["branch"], self.tag)
            return {"workflow_runs": [self.run]}
        if path.endswith("/actions/runs/100/attempts/3/jobs"):
            return {"jobs": self.jobs}
        self.fail(f"Unexpected GitHub read: {path}")

    def test_matching_tag_and_complete_current_attempt(self):
        self.assertEqual(require_tested_tag(self.repo, self.tag, self.commit, self.api), 100)

    def test_moved_tag_is_denied(self):
        self.tag_target = "3" * 40
        with self.assertRaisesRegex(ValueError, "no longer identifies"):
            require_tested_tag(self.repo, self.tag, self.commit, self.api)

    def test_missing_failed_or_skipped_required_job_is_denied(self):
        complete_jobs = self.jobs
        for index, job in enumerate(complete_jobs):
            for replacement in ([], [{**job, "conclusion": "failure"}], [{**job, "conclusion": "skipped"}]):
                with self.subTest(job=job["name"], replacement=replacement):
                    self.jobs = complete_jobs[:index] + replacement + complete_jobs[index + 1:]
                    with self.assertRaisesRegex(ValueError, "passing full Tests run"):
                        require_tested_tag(self.repo, self.tag, self.commit, self.api)

    def test_branch_manual_or_wrong_commit_run_cannot_qualify(self):
        for field, value in (("head_branch", "main"), ("head_sha", "3" * 40),
                             ("event", "pull_request"), ("event", "workflow_dispatch")):
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, "passing full Tests run"):
                original = self.run.copy()
                self.run[field] = value
                try:
                    require_tested_tag(self.repo, self.tag, self.commit, self.api)
                finally:
                    self.run = original

    def test_workflow_uses_strict_components_and_checks_before_release(self):
        workflow = (ROOT / ".github/workflows/release.yml").read_text()
        for case in ("update_service_test.gd", "native_helper_service_test.gd"):
            self.assertIn(f"python3 tests/run_component_test.py {case}", workflow)
        self.assertIn("actions: read", workflow)
        self.assertIn("ref: ${{ needs.native-helpers.outputs.source_commit }}", workflow)
        self.assertIn("analysis_workers: ${{ needs.native-helpers.outputs.analysis_workers }}", workflow)
        self.assertIn("ANALYSIS_WORKERS_REQUIRED: ${{ needs.package.outputs.analysis_workers }}", workflow)
        self.assertIn("!inputs.qualification", workflow)
        self.assertIn("needs.analysis-release-acceptance.result == 'success'", workflow)
        self.assertIn("refs/tags/{0}", workflow)
        self.assertIn("tests/analysis_release_roundtrip.py --prior", workflow)
        self.assertLess(workflow.index("python3 scripts/check_release_tests.py"), workflow.index("gh release create"))

    def run_publication(self, files, *, analysis_required="false"):
        workflow = (ROOT / ".github/workflows/release.yml").read_text()
        step = re.search(r"(?m)^      - name: Publish selected tag\n        run: \|\n((?:^ {10}[^\n]*\n)+)", workflow)
        self.assertIsNotNone(step)
        # Run the real Bash block with builtins standing in for the GitHub
        # gate and publication. No executable lookup or credentials are available.
        script = """\
python3() { [[ "$*" == "scripts/check_release_tests.py" ]]; }
gh() { printf '%s\\0' "$@"; }
""" + textwrap.dedent(step[1])
        bash = shutil.which("bash")
        self.assertIsNotNone(bash)
        with tempfile.TemporaryDirectory(dir=os.environ.get("ORCA_TEST_TMPDIR")) as temp:
            directory = Path(temp)
            (directory / "dist").mkdir()
            for path in CREDENTIAL_ASSETS:
                (directory / path).touch()
            for path, data in files.items():
                (directory / path).write_bytes(data)
            return subprocess.run(
                [bash, "-eu", "-o", "pipefail", "-c", script], cwd=directory, check=False,
                env={"PATH": "", "LC_ALL": "C", "RELEASE_TAG": self.tag,
                     "ANALYSIS_WORKERS_REQUIRED": analysis_required},
                capture_output=True, timeout=5,
            )

    def assert_published(self, result, assets):
        base = ["release", "create", self.tag, f"dist/orca-{self.tag}.zip", f"dist/orca-{self.tag}.zip.sha256"]
        options = ["--verify-tag", "--title", f"Orca {self.tag}", "--notes-file", "dist/release-notes.md"]
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.decode().split("\0"), base + CREDENTIAL_ASSETS + assets + options + [""])

    def assert_publication_denied(self, result, reason):
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(reason.encode(), result.stderr)
        self.assertNotIn(b"release\0create\0", result.stdout)

    def test_release_pdf_asset_arguments(self):
        for label, pdf_files, notice, expected in (
            ("older tag", [], None, []),
            ("notices without workers", [], b"Notices", []),
            ("complete PDF assets", PDF_WORKERS, b"Notices", PDF_WORKERS + [PDF_NOTICES]),
            ("missing PDF notices", PDF_WORKERS, None, None),
            ("empty PDF notices", PDF_WORKERS, b"", None),
        ):
            with self.subTest(label=label):
                files = dict.fromkeys(pdf_files, b"")
                if notice is not None:
                    files[PDF_NOTICES] = notice
                result = self.run_publication(files)
                if expected is None:
                    self.assert_publication_denied(result, PDF_NOTICES)
                else:
                    self.assert_published(result, expected)

    def test_release_analysis_assets_are_explicit_and_keep_legacy_releases(self):
        pdf_assets = PDF_WORKERS + [PDF_NOTICES]
        files = dict.fromkeys(pdf_assets + ANALYSIS_ASSETS + ["dist/analysis_worker_linux.arm64"], b"Fixture")
        self.assert_published(self.run_publication(files), pdf_assets)
        self.assert_published(self.run_publication(files, analysis_required="true"), pdf_assets + ANALYSIS_ASSETS)

    def test_release_analysis_requires_every_worker_and_notices(self):
        files = dict.fromkeys(ANALYSIS_ASSETS, b"Fixture")
        for asset in ANALYSIS_ASSETS:
            with self.subTest(asset=asset, case="absent"):
                incomplete = {name: data for name, data in files.items() if name != asset}
                self.assert_publication_denied(self.run_publication(incomplete, analysis_required="true"), asset)
            with self.subTest(asset=asset, case="empty"):
                incomplete = {**files, asset: b""}
                self.assert_publication_denied(self.run_publication(incomplete, analysis_required="true"), asset)
        self.assert_publication_denied(self.run_publication(files, analysis_required=""), "Missing analysis worker requirement")


if __name__ == "__main__":
    unittest.main()
