"""Exercise the two-stage private protocol independently of network access."""

from collections import deque
import base64
import hashlib
import io
import json
from types import SimpleNamespace
import unittest
from unittest.mock import MagicMock, Mock, patch

from addons.orca.native import isolated_bridge as bridge
from addons.orca.native import file_reference_snapshots as snapshots


class MountCheckTest(unittest.TestCase):
    def check_mount(self, data):
        with patch.object(snapshots, "mount_id", return_value="101"), \
                patch("builtins.open", return_value=io.BytesIO(data)):
            snapshots.check_local_mount(3)

    def test_exact_mount_before_scan_bound_can_ignore_unrelated_rows(self):
        good = b"101 7 8:1 / /work rw - ext4 /dev/sda1 rw\n"
        self.check_mount(good + b"102 7 8:1 / /elsewhere rw - ext4 /dev/sda1 rw\n" * 10000)

    def test_alias_remote_and_beyond_scan_bound_fail_closed(self):
        local = b"101 7 8:1 / /work rw - ext4 /dev/sda1 rw\n"
        candidates = [local.replace(b" / /work ", b" /protected /work "),
                      local.replace(b" ext4 ", b" nfs "),
                      b"102 7 8:1 / /elsewhere rw - ext4 /dev/sda1 rw\n" * 10000 + local]
        for data in candidates:
            with self.subTest(size=len(data)), self.assertRaises(snapshots.Refused):
                self.check_mount(data)


class ReadyPipe:
    def __init__(self, commands=(), events=None):
        self.commands = deque(commands)
        self.events = [] if events is None else events

    def receive(self, timeout):
        if self.commands and (timeout != 0 or self.commands[0].get("op") != "review_commit"):
            return self.commands.popleft()
        return None

    def send(self, reply):
        self.events.append(reply)


class BridgeTest(unittest.TestCase):
    def setUp(self):
        self.token = "a" * 32
        self.second_token = "b" * 32
        self.selection = SimpleNamespace(snapshot=31, digest="a" * 64, expires=float("inf"))
        self.second_selection = SimpleNamespace(snapshot=32, digest="b" * 64, expires=float("inf"))
        self.broker = SimpleNamespace(pipe=ReadyPipe(), selections={
            self.token: self.selection, self.second_token: self.second_selection,
        })
        self.broker.drop = lambda tokens: [self.broker.selections.pop(token, None) for token in tokens]
        self.runtime = SimpleNamespace(probe=lambda: {"version": "3.12.3", "tools": ["python3"]},
                                       run=Mock(), run_inputs=Mock())
        self.workflow = bridge.Workflow(self.broker, self.runtime, SimpleNamespace(read_artifacts=None), b"", "runner")
        self.assertEqual(self.workflow.check()["tools"], ["python3"])

    def job(self, **optional):
        program = "print('isolated')"
        legacy_revision = {} if "revisions" in optional else {"revision": self.token}
        return {"op": "review_job", "serial": 1, "runner": "runner", **legacy_revision,
                "program": program, "program_sha256": hashlib.sha256(program.encode()).hexdigest(),
                "arguments": ["literal"], "output_kind": "json", **optional}

    def test_multi_input_shape_denies_duplicates_mixed_and_extra_fields(self):
        revisions = [self.token, self.second_token]
        cases = [
            self.job(revisions=[]),
            self.job(revisions=revisions[:1]),
            self.job(revisions=["a" * 32, "b" * 32, "c" * 32, "d" * 32, "e" * 32]),
            self.job(revisions=[self.token, self.token]),
            self.job(revisions=[self.token, self.second_token.upper()]),
            self.job(revisions=[self.token, False]),
            self.job(revisions={"0": self.token, "1": self.second_token}),
            self.job(revisions=revisions, revision=self.token),
            self.job(revisions=revisions, mounts=["/inputs/2"]),
        ]
        missing = self.job()
        del missing["revision"]
        for request in [missing, *cases]:
            with self.subTest(request=request):
                self.assertEqual(self.workflow.handle(request), {"status": "rejected", "reason": "identity"})
        self.runtime.run.assert_not_called()
        self.runtime.run_inputs.assert_not_called()
        self.assertEqual(self.broker.pipe.events, [])

    def test_missing_unfrozen_or_expired_second_input_denies_dispatch(self):
        request = self.job(revisions=[self.token, self.second_token])
        unfrozen = SimpleNamespace(snapshot=-1, digest="", expires=float("inf"))
        expired = SimpleNamespace(snapshot=32, digest=self.second_selection.digest, expires=0)
        for second in [None, unfrozen, expired]:
            with self.subTest(second=second):
                if second is None:
                    self.broker.drop([self.second_token])
                else:
                    self.broker.selections[self.second_token] = second
                self.assertEqual(self.workflow.handle(request), {"status": "rejected", "reason": "stale"})
        self.runtime.run_inputs.assert_not_called()
        self.assertEqual(self.broker.pipe.events, [])

    def test_multi_input_order_survives_an_unrelated_drop_during_review(self):
        class UnrelatedDrop(ReadyPipe):
            def send(self, reply):
                super().send(reply)
                if reply["progress"] == 1:
                    self.commands.appendleft({"op": "drop", "serial": 0, "tokens": [unrelated]})

        unrelated = "c" * 32
        self.broker.selections[unrelated] = SimpleNamespace()
        self.broker.pipe = UnrelatedDrop([{"op": "review_commit", "serial": 1}])

        def run_inputs(inputs, program, arguments, kind, authorize, cancelled, _reader, library):
            self.assertEqual(inputs, ((32, self.second_selection.digest), (31, self.selection.digest)))
            self.assertEqual((program, arguments, kind, library), (b"print('isolated')", ["literal"], "json", None))
            self.assertTrue(authorize())
            self.assertFalse(cancelled())
            return {"status": "completed"}

        self.runtime.run_inputs.side_effect = run_inputs
        self.assertEqual(self.workflow.handle(self.job(revisions=[self.second_token, self.token])),
                         {"status": "completed"})
        self.runtime.run.assert_not_called()
        self.assertNotIn(unrelated, self.broker.selections)
        self.assertEqual(self.broker.pipe.events, [{"serial": 1, "progress": 1}, {"serial": 1, "progress": 2}])

    def test_second_input_change_before_parked_approval_denies_release(self):
        request = self.job(revisions=[self.token, self.second_token])
        for change in ("expiry", "replacement", "descriptor", "digest"):
            with self.subTest(change=change):
                second = SimpleNamespace(**vars(self.second_selection))
                self.broker.selections[self.second_token] = second
                self.broker.pipe = ReadyPipe([{"op": "review_commit", "serial": 1}])

                def run_inputs(_inputs, _program, _arguments, _kind, authorize, cancelled, _reader, _library):
                    if change == "expiry":
                        second.expires = 0
                    elif change == "replacement":
                        self.broker.selections[self.second_token] = SimpleNamespace(**vars(second))
                    elif change == "descriptor":
                        second.snapshot += 1
                    else:
                        second.digest = "c" * 64
                    self.assertFalse(authorize())
                    self.assertTrue(cancelled())
                    return {"status": "cancelled"}

                self.runtime.run_inputs.side_effect = run_inputs
                self.assertEqual(self.workflow.handle(request), {"status": "cancelled"})
                self.assertEqual(self.broker.pipe.events, [])

    def test_drop_after_commit_denies_release(self):
        token = self.second_token

        class DropAfterCommit(ReadyPipe):
            def receive(self, timeout):
                if timeout > 0:
                    self.commands.append({"op": "drop", "serial": 0, "tokens": [token]})
                return super().receive(timeout)

        self.broker.pipe = DropAfterCommit([{"op": "review_commit", "serial": 1}])
        decision = bridge.Decision(self.broker, 1, (self.token, token))
        self.assertFalse(decision.approve())
        self.assertTrue(decision.cancelled())
        self.assertEqual(self.broker.pipe.events, [{"serial": 1, "progress": 1}])

    def test_second_input_drop_or_expiry_cancels_live_job(self):
        request = self.job(revisions=[self.token, self.second_token])
        for retired in ("drop", "expired"):
            with self.subTest(retired=retired):
                second = SimpleNamespace(**vars(self.second_selection))
                self.broker.selections[self.second_token] = second
                self.broker.pipe = ReadyPipe([{"op": "review_commit", "serial": 1}])

                def run_inputs(_inputs, _program, _arguments, _kind, authorize, cancelled, _reader, _library):
                    self.assertTrue(authorize())
                    self.assertFalse(cancelled())
                    if retired == "drop":
                        self.broker.pipe.commands.append({"op": "drop", "serial": 0, "tokens": [self.second_token]})
                    else:
                        second.expires = 0
                    self.assertTrue(cancelled())
                    return {"status": "cancelled"}

                self.runtime.run_inputs.side_effect = run_inputs
                self.assertEqual(self.workflow.handle(request), {"status": "cancelled"})
                self.assertEqual(self.broker.pipe.events, [{"serial": 1, "progress": 1}, {"serial": 1, "progress": 2}])

    def test_output_and_digest_fail_closed_until_fresh_authority(self):
        calls = []

        def run(fd, digest, program, args, kind, authorize, _cancelled, _reader, library):
            self.assertEqual((fd, digest, args, kind), (31, self.selection.digest, ["literal"], "json"))
            self.assertEqual(program, b"print('isolated')")
            released = authorize()
            calls.append((released, library))
            return {"status": "completed" if released else "cancelled"}

        self.runtime.run = run
        self.broker.pipe = ReadyPipe([{"op": "review_stop", "serial": 1}])
        self.assertEqual(self.workflow.handle(self.job())["status"], "rejected")
        self.assertEqual(calls, [])
        library = b"VALUE = 3"
        data = base64.b64encode(library).decode("ascii")
        self.broker.pipe = ReadyPipe([{"op": "review_commit", "serial": 1}])
        self.assertEqual(self.workflow.handle(self.job(library=data))["status"], "rejected")
        resource = {"op": "review_resource", "serial": 2, "runner": "runner", "kind": "dependency", "key": "pinned"}
        with patch.object(bridge, "fetch", return_value={"status": "prepared", "library": data}):
            self.assertEqual(self.workflow.handle(resource)["status"], "prepared")
        self.assertEqual(self.workflow.handle(self.job(library=data))["status"], "completed")
        self.assertEqual(calls, [(True, library)])
        self.workflow.check()
        self.assertEqual(self.workflow.handle(self.job(library=data))["status"], "rejected")

    def test_resource_child_has_only_reviewed_input_and_requires_commit_after_fetch(self):
        payload = {"status": "retrieved", "excerpt": "plain documentation"}
        for commit in [False, True]:
            with self.subTest(commit=commit):
                approve = Mock(side_effect=[True, commit])
                decision = SimpleNamespace(approve=approve, cancelled=lambda: False)
                child = MagicMock(stdin=Mock(), stdout=Mock())
                child.__enter__.return_value = child
                child.__exit__.return_value = False
                child.wait.return_value = 0
                child.poll.return_value = 0
                with patch.object(bridge.subprocess, "Popen", return_value=child) as launch, \
                        patch.object(bridge.select, "select", return_value=([child.stdout], [], [])), \
                        patch.object(bridge.os, "read", side_effect=[json.dumps(payload).encode(), b""]):
                    report = bridge.fetch("source", "documentation", "struct", decision)
                self.assertEqual(report, payload if commit else {"status": "cancelled"})
                self.assertEqual([args.args for args in approve.call_args_list], [(), (2,)])
                self.assertEqual(json.loads(child.stdin.write.call_args.args[0]), {"kind": "documentation", "key": "struct"})
                self.assertEqual(launch.call_args.kwargs["env"], {})
                self.assertTrue(launch.call_args.kwargs["close_fds"])


if __name__ == "__main__":
    unittest.main()
