"""Behavioral checks for platform and ABI refusals in the Linux runtime."""

import os
import sys
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch


@unittest.skipUnless(sys.platform == "linux", "The runtime module requires Linux APIs")
class IsolatedPlatformTest(unittest.TestCase):
    def test_unsupported_identity_revokes_run_proof_without_starting(self):
        from addons.orca.native import isolated_runtime as runtime

        for system, machine, pointer_bytes in (
            ("win32", "AMD64", 8),
            ("darwin", "x86_64", 8),
            ("darwin", "arm64", 8),
            ("linux", "aarch64", 8),
            ("linux", "i686", 4),
            ("linux", "x86_64", 4),
        ):
            with self.subTest(platform=system, machine=machine, pointer_bytes=pointer_bytes):
                uname = Mock(return_value=SimpleNamespace(machine=machine))
                ordinary_user = Mock(return_value=1000)
                host = SimpleNamespace(
                    uname=uname, getpid=os.getpid,
                    getuid=ordinary_user, geteuid=ordinary_user,
                    getgid=ordinary_user, getegid=ordinary_user,
                    execve=os.execve, supports_fd={os.execve},
                )
                abi = SimpleNamespace(calcsize=lambda _format: pointer_bytes)
                seal = Mock(side_effect=AssertionError("Unsupported runtime sealed input"))
                supervise = Mock(side_effect=AssertionError("Unsupported runtime launched"))
                authorize = Mock(return_value=True)
                read_artifacts = Mock()
                with patch.multiple(
                    runtime, sys=SimpleNamespace(platform=system), os=host, struct=abi,
                    _proved_in=os.getpid(), _cleanup_unconfirmed=False,
                    _sealed=seal, _supervise=supervise,
                ):
                    self.assertEqual(runtime.probe(), {})
                    report = runtime.run(3, "0" * 64, b"pass", [], "json",
                                         authorize, lambda: False, read_artifacts)

                self.assertEqual(report["status"], "rejected")
                self.assertIs(report["started"], False)
                if system != "linux":
                    uname.assert_not_called()
                seal.assert_not_called()
                supervise.assert_not_called()
                authorize.assert_not_called()
                read_artifacts.assert_not_called()


if __name__ == "__main__":
    unittest.main()
