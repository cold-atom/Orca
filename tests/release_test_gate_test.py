"""Offline checks for the release workflow's exact-tag test gate."""

import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from check_release_tests import require_tested_tag


class ReleaseTestGateTest(unittest.TestCase):
    def setUp(self):
        self.commit = "1" * 40
        self.tag = "v1.13.0"
        self.repo = "owner/fixture"
        self.jobs = [
            {"name": "Godot 4.7.2", "conclusion": "success"},
            {"name": "Godot 4.8", "conclusion": "success"},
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

    def test_matching_tag_and_both_current_attempt_jobs(self):
        self.assertEqual(require_tested_tag(self.repo, self.tag, self.commit, self.api), 100)

    def test_moved_tag_is_denied(self):
        self.tag_target = "3" * 40
        with self.assertRaisesRegex(ValueError, "no longer identifies"):
            require_tested_tag(self.repo, self.tag, self.commit, self.api)

    def test_one_missing_or_failed_engine_is_denied(self):
        for jobs in ([self.jobs[0]], [self.jobs[0], {"name": "Godot 4.8", "conclusion": "failure"}]):
            with self.subTest(jobs=jobs), self.assertRaisesRegex(ValueError, "both Godot"):
                self.jobs = jobs
                require_tested_tag(self.repo, self.tag, self.commit, self.api)

    def test_branch_run_or_wrong_commit_cannot_qualify(self):
        for field, value in (("head_branch", "main"), ("head_sha", "3" * 40), ("event", "pull_request")):
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, "both Godot"):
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
        self.assertLess(workflow.index("python3 scripts/check_release_tests.py"), workflow.index("gh release create"))


if __name__ == "__main__":
    unittest.main()
