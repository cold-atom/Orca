"""Offline checks for the explicit isolated runtime probe and its private reply."""

from pathlib import Path
import sys
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, call, patch


if sys.platform == "linux":
    from addons.orca.native import file_reference_snapshots as snapshots
    from addons.orca.native import isolated_bridge as bridge
    from addons.orca.native import isolated_runtime as runtime


@unittest.skipUnless(sys.platform == "linux", "The snapshot broker is Linux-only")
class IsolatedPreflightTest(unittest.TestCase):
    def setUp(self):
        self.pipe = Mock()
        project = Path(__file__).resolve().parents[1]
        self.broker = snapshots.Broker(self.pipe, str(project), "")
        self.enterContext(patch.object(snapshots.sys, "version_info", (3, 12, 3)))
        self.enterContext(patch.object(snapshots.os, "uname", return_value=SimpleNamespace(machine="x86_64")))
        self.enterContext(patch.object(runtime, "_cleanup_unconfirmed", False))
        self.probe = self.enterContext(patch.object(runtime, "probe", return_value={}))
        self.supported = self.enterContext(patch.object(runtime, "_supported", return_value=True))
        self.seal = self.enterContext(patch.object(runtime, "_sealed"))
        self.pin = self.enterContext(patch.object(runtime, "_pinned"))
        self.ancestor = self.enterContext(patch.object(
            runtime, "_delegated_ancestor", side_effect=PermissionError("/private/controls")))
        modules = {"isolated_bridge": bridge, "isolated_runtime": runtime,
                   "isolated_results": SimpleNamespace(read_artifacts=None)}
        self.load = self.enterContext(patch.object(self.broker, "module", side_effect=lambda name, _: modules[name]))
        self.source = self.enterContext(patch.object(self.broker, "verified_source", return_value=b""))

    def assert_issue(self, issue):
        self.assertEqual(self.broker.check_runtime(), {"issue": issue})
        if self.broker.workflow is not None:
            self.assertFalse(self.broker.workflow.available)
            self.assertIsNone(self.broker.workflow.prepared_digest)

    def test_success_keeps_the_manifest_and_does_not_run_diagnostics(self):
        self.probe.return_value = {"version": "3.12.3", "tools": ["python3", "csv"]}
        self.assertEqual(self.broker.check_runtime(), {
            **self.probe.return_value, "sha256": snapshots.RUNTIME_PIN,
        })
        self.assertTrue(self.broker.workflow.available)
        self.assertEqual(self.load.call_args_list, [
            call("isolated_bridge", snapshots.BRIDGE_PIN),
            call("isolated_runtime", snapshots.RUNTIME_PIN),
            call("isolated_results", snapshots.RESULTS_PIN),
        ])
        self.source.assert_called_once_with("isolated_resources", snapshots.RESOURCES_PIN)
        self.probe.assert_called_once_with()
        self.supported.assert_not_called()
        self.seal.assert_not_called()
        self.pin.assert_not_called()
        self.ancestor.assert_not_called()

    def test_missing_or_unverified_packages_never_probe(self):
        with patch.object(snapshots.sys, "version_info", (3, 11, 9)):
            self.assert_issue("packages")
        self.load.assert_not_called()
        for failure in (FileNotFoundError("/private/addon"), snapshots.Refused("/private/unverified")):
            with self.subTest(failure=type(failure)):
                self.source.side_effect = failure
                self.assert_issue("packages")
                self.assertIsNone(self.broker.workflow)
        self.probe.assert_not_called()

    def test_pin_failure_checks_fixed_manifest_and_releases_private_copies(self):
        released = Mock()
        self.seal.side_effect = lambda resources, _: resources.callback(released)
        missing = runtime._STDLIB + runtime._MODULES[-1][0]

        def check_pin(_resources, path, _size, _digest, *, executable=False):
            if path == missing:
                raise runtime._Refused("/private/package")

        self.pin.side_effect = check_pin
        self.assert_issue("packages")
        self.probe.assert_called_once_with()
        checked = [(item.args[1], item.kwargs.get("executable", False)) for item in self.pin.call_args_list]
        self.assertEqual(checked, [
            (runtime._LAUNCHER[0], True), (runtime._INTERPRETER[0], True),
            (runtime._SYSTEM_LIB + runtime._LOADER[0], True),
            *((runtime._SYSTEM_LIB + name, False) for name, _, _, _
              in dict.fromkeys(runtime._LAUNCHER_LIBS + runtime._GUEST_LIBS)),
            *((runtime._STDLIB + name, False) for name, _, _ in runtime._MODULES),
        ])
        released.assert_called_once_with()
        self.ancestor.assert_not_called()

    def test_unsupported_host_and_unavailable_sealing_are_control_failures(self):
        self.supported.return_value = False
        self.assert_issue("controls")
        self.seal.assert_not_called()
        self.supported.return_value = True
        self.seal.side_effect = PermissionError("/private/sealing")
        self.assert_issue("controls")
        self.pin.assert_not_called()
        self.ancestor.assert_not_called()

    def test_delegation_refusal_is_private_and_sent_only_on_probe(self):
        def commands():
            yield {"op": "drop", "serial": 0, "tokens": []}
            self.load.assert_not_called()
            self.probe.assert_not_called()
            yield {"op": "probe", "serial": 7}
            raise EOFError

        self.pipe.receive.side_effect = commands()
        with patch.object(snapshots.signal, "alarm"), self.assertRaises(EOFError):
            self.broker.run()
        self.ancestor.assert_called_once_with()
        self.assertEqual(self.pipe.send.call_args_list, [
            call({"serial": 0, "status": "ok"}), call({"serial": 7, "status": '{"issue":"controls"}'}),
        ])
        self.assertFalse(self.broker.workflow.available)

    def test_other_failures_return_generic_self_test(self):
        self.ancestor.side_effect = None
        self.ancestor.return_value = 37
        with patch.object(snapshots.os, "close") as close:
            self.assert_issue("self_test")
        close.assert_called_once_with(37)
        self.probe.side_effect = RuntimeError("/private/unexpected")
        self.assert_issue("self_test")

    def test_unconfirmed_cleanup_survives_retry_without_package_or_control_checks(self):
        def unconfirmed():
            runtime._cleanup_unconfirmed = True
            return {}

        self.probe.return_value = {"version": "3.12.3", "tools": ["python3"]}
        self.assertIn("tools", self.broker.check_runtime())
        workflow = self.broker.workflow
        workflow.prepared_digest = b"previous"
        self.probe.side_effect = unconfirmed
        self.assert_issue("cleanup")
        self.assert_issue("cleanup")
        self.assertIs(self.broker.workflow, workflow)
        self.assertEqual(self.load.call_count, 3)
        self.supported.assert_not_called()
        self.seal.assert_not_called()
        self.pin.assert_not_called()
        self.ancestor.assert_not_called()


if __name__ == "__main__":
    unittest.main()
