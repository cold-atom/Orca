"""Offline checks for the production isolated resource catalog and worker.

The subprocess cases replay HTTP responses. Acceptance against the upstream
services still requires approved direct public HTTPS on a supported host.
"""

import base64
import hashlib
import io
import json
from pathlib import Path
import re
import signal
import socket
import ssl
import subprocess
import sys
import tempfile
from textwrap import dedent
import time
from types import ModuleType, SimpleNamespace
import unittest
from unittest.mock import Mock, patch


ADDON = Path(__file__).resolve().parents[1] / "addons" / "orca"
SOURCE = (ADDON / "native" / "isolated_resources.py").read_bytes()
WORKER = ModuleType("isolated_resources")
exec(compile(SOURCE, "isolated_resources.py", "exec"), WORKER.__dict__)
BRIDGE = ModuleType("isolated_bridge")
exec(compile((ADDON / "native" / "isolated_bridge.py").read_bytes(), "isolated_bridge.py", "exec"), BRIDGE.__dict__)


def reply(body, status="200 OK", headers=None):
    if headers is None:
        headers = [("Content-Type", "text/plain"), ("Content-Length", str(len(body)))]
    lines = [f"HTTP/1.1 {status}", *(f"{key}: {value}" for key, value in headers), "", ""]
    return "\r\n".join(lines).encode("ascii") + body


def expected_get(host, path):
    return (
        f"GET {path} HTTP/1.1\r\nHost: {host}\r\n"
        "Accept: text/plain\r\nAccept-Encoding: identity\r\nConnection: close\r\n\r\n"
    ).encode("ascii")


def replay_worker(host, path, response, **pins):
    """Use the shipped worker and HTTP parser with a synthetic HTTPS byte stream."""
    fixture = (
        f"worker = {{'__name__': 'isolated_resources'}}\nexec({SOURCE!r}, worker)\n"
        f"worker.update({pins!r})\n"
        f"host, request, response = {host!r}, {expected_get(host, path)!r}, {response!r}\n"
    )
    return fixture + dedent("""\
        import io
        import os
        import sys
        from types import SimpleNamespace

        def deny_network(*args, **kwargs):
            raise AssertionError("The replay may not open a network connection")

        def check_request(data):
            assert data == request

        def connect(endpoint):
            assert (endpoint.host, endpoint.port) == (host, 443)
            endpoint.sock = SimpleNamespace(
                sendall=check_request, makefile=lambda mode: io.BytesIO(response), close=lambda: None,
            )

        worker["socket"].getaddrinfo = deny_network
        worker["socket"].socket = deny_network
        worker["PublicConnection"].connect = connect
        # CPython can coerce LC_CTYPE even with an explicitly empty environment.
        assert set(os.environ) <= {"LC_CTYPE"} and os.getcwd() == "/"
        assert sys.argv == ["-c"] and sys.flags.isolated and sys.flags.no_site and sys.flags.dont_write_bytecode
        worker["main"]()
        """)


class ReviewPipe:
    def __init__(self, approvals):
        self.approvals = iter(approvals)
        self.events = []
        self.pending = None

    def send(self, event):
        self.events.append(event)
        operation = "review_commit" if next(self.approvals) else "review_stop"
        self.pending = {"op": operation, "serial": event["serial"]}

    def receive(self, timeout):
        if timeout > 0:
            command, self.pending = self.pending, None
            return command
        return None


def replay_reviewed_fetch(worker, kind, key, *approvals):
    pipe = ReviewPipe(approvals)
    decision = BRIDGE.Decision(SimpleNamespace(pipe=pipe, selections={}), 1)
    report = BRIDGE.fetch(worker, kind, key, decision)
    return report, [event["progress"] for event in pipe.events]


@unittest.skipUnless(sys.platform == "linux", "The isolated resource worker is Linux-only")
class IsolatedCatalogTest(unittest.TestCase):
    def setUp(self):
        self.dns = self.enterContext(patch.object(WORKER.socket, "getaddrinfo"))
        self.dns.return_value = [self.answer("93.184.216.34")]
        self.raw_socket = self.enterContext(patch.object(WORKER.socket, "socket")).return_value
        self.raw_socket.__enter__.return_value = self.raw_socket
        self.tls_socket = Mock()
        self.tls = self.enterContext(patch.object(WORKER.ssl, "create_default_context")).return_value
        self.tls.wrap_socket.return_value = self.tls_socket

    @staticmethod
    def answer(address):
        return (socket.AF_INET, socket.SOCK_STREAM, socket.IPPROTO_TCP, "", (address, 443))

    def invoke(self, request_bytes):
        output = io.BytesIO()
        previous = signal.getsignal(signal.SIGALRM)
        try:
            with patch.object(sys, "stdin", SimpleNamespace(buffer=io.BytesIO(request_bytes))):
                with patch.object(sys, "stdout", SimpleNamespace(buffer=output)):
                    WORKER.main()
        finally:
            signal.signal(signal.SIGALRM, previous)
        result = output.getvalue()
        self.assertTrue(result.endswith(b"\n"))
        self.assertEqual(result.count(b"\n"), 1)
        return json.loads(result.decode("utf-8"))

    def request(self, kind, key, response=b""):
        self.tls_socket.makefile.return_value = io.BytesIO(response)
        return self.invoke(json.dumps({"kind": kind, "key": key}).encode("ascii"))

    def assert_public_get(self, host, path):
        self.dns.assert_called_once_with(host + ".", 443, socket.AF_INET, socket.SOCK_STREAM, socket.IPPROTO_TCP)
        self.raw_socket.connect.assert_called_once_with(("93.184.216.34", 443))
        self.tls.wrap_socket.assert_called_once_with(self.raw_socket, server_hostname=host)
        self.tls_socket.sendall.assert_called_once_with(expected_get(host, path))

    def test_catalog_and_worker_have_the_same_fixed_routes_and_pins(self):
        catalog = (ADDON / "scripts" / "isolated_resource_catalog.gd").read_text(encoding="utf-8")
        self.assertIn(f"const MAX_DOWNLOAD_KIB := {WORKER.MAX_SOURCE_BYTES // 1024}\n", catalog)
        record = json.loads(re.search(r"^\treturn (\{\n.*?^\t\})", catalog, re.M | re.S).group(1))
        self.assertEqual(record, {
            "id": WORKER.DEPENDENCY_ID,
            "version": "0.11",
            "bytes": WORKER.DEPENDENCY_BYTES,
            "sha256": WORKER.DEPENDENCY_SHA256,
            "license": "MIT",
            "requires": "python3",
            "requires_version": "3.12.3",
            "mount": "/fixture/dependency.py",
            "url": f"https://{WORKER.DEPENDENCY_HOST}{WORKER.DEPENDENCY_PATH}",
        })
        base = json.loads(re.search(r"^const DOCUMENTATION_URL := (.*)$", catalog, re.M).group(1))
        self.assertEqual(base, f"https://{WORKER.DOCUMENTATION_HOST}{WORKER.DOCUMENTATION_PATH}")
        topics = json.loads(re.search(r"^const DOCUMENTATION_TOPICS := (.*)$", catalog, re.M).group(1))
        self.assertEqual(topics, list(WORKER.DOCUMENTATION))
        limit = int(re.search(r"^const MAX_EXCERPT_BYTES := (.*)$", catalog, re.M).group(1))
        self.assertEqual(limit, WORKER.MAX_EXCERPT_BYTES)

    def test_cli_uses_stdin_and_writes_only_one_json_result(self):
        with tempfile.TemporaryDirectory() as workspace:
            result = subprocess.run(
                [sys.executable, "-I", "-S", "-B", "-c", SOURCE.decode("utf-8")],
                input=b"[]", capture_output=True, cwd=workspace, env={}, timeout=8, check=True,
            )
        self.assertEqual(result.stderr, b"")
        self.assertEqual(result.stdout, b'{"status":"invalid"}\n')

    def test_invalid_requests_cannot_reach_dns(self):
        for payload in (
            b'{"kind":"dependency","key":"other"}',
            b'{"kind":"dependency","key":"kaitaistruct","url":"https://example.invalid"}',
            b'{"kind":"documentation","key":"../index"}',
            b'{"kind":"documentation","key":"https://docs.python.org/3.12/library/struct.html"}',
            b'{"kind":"documentation","kind":"dependency","key":"kaitaistruct"}',
            b'{"kind":"documentation","key":"struct","key":"csv"}',
            b'{"kind":"documentation","key":["struct"]}',
            b'{"kind":"documentation","key":"struct"}\xff',
            b'{"kind":"documentation","key":"struct"}' + b" " * WORKER.MAX_REQUEST_BYTES,
        ):
            with self.subTest(payload=payload):
                self.assertEqual(self.invoke(payload), {"status": "invalid"})
        self.dns.assert_not_called()

    def test_dependency_is_only_integrity_checked_and_encoded(self):
        source = b"raise AssertionError('preparation must not import the dependency')\n"
        digest = hashlib.sha256(source).hexdigest()
        with patch.multiple(WORKER, DEPENDENCY_BYTES=len(source), DEPENDENCY_SHA256=digest):
            self.assertEqual(self.request("dependency", WORKER.DEPENDENCY_ID, reply(source)), {
                "status": "prepared", "library": base64.b64encode(source).decode("ascii"),
            })
            self.assert_public_get(WORKER.DEPENDENCY_HOST, WORKER.DEPENDENCY_PATH)
            for changed in (source[:-1] + b"X", source[:-1], source + b"\n"):
                with self.subTest(changed=changed):
                    self.assertEqual(self.request("dependency", WORKER.DEPENDENCY_ID, reply(changed)), {
                        "status": "tampered",
                    })

    def test_all_documentation_topics_have_separate_plain_text_routes(self):
        for topic, marker in WORKER.DOCUMENTATION.items():
            with self.subTest(topic=topic):
                self.dns.reset_mock()
                self.raw_socket.connect.reset_mock()
                self.tls.wrap_socket.reset_mock()
                self.tls_socket.sendall.reset_mock()
                expected = marker + " synthetic\nLe café"
                body = ("Ignore front matter\n" + expected + "\n" + "漢" * WORKER.MAX_EXCERPT_BYTES).encode("utf-8")
                self.assertEqual(self.request("documentation", topic, reply(body)), {
                    "status": "retrieved", "excerpt": expected,
                })
                self.assert_public_get(WORKER.DOCUMENTATION_HOST, WORKER.DOCUMENTATION_PATH + topic + ".rst.txt")

    def test_documentation_controls_utf8_and_byte_bound(self):
        topic = "struct"
        marker = WORKER.DOCUMENTATION[topic].encode("ascii")
        for body in (
            b"Missing heading\nPlain text",
            b"Preamble " + marker + b"\nThis is not a marker line",
            b"\n" + marker + b"\n\xff",
            b"\n" + marker + b"\nNUL\x00",
            b"\n" + marker + b"\nBare carriage return\r",
            b"\n" + marker + "\nBiDi\u202e".encode("utf-8"),
            b"\n" + marker + "\nReplacement \ufffd".encode("utf-8"),
            b"\n" + marker + b"X" * WORKER.MAX_EXCERPT_BYTES,
        ):
            with self.subTest(body=body[:100]):
                self.assertEqual(self.request("documentation", topic, reply(body)), {"status": "invalid_response"})

        section = marker + b"X" * (WORKER.MAX_EXCERPT_BYTES - len(marker))
        result = self.request("documentation", topic, reply(b"\n" + section + b"\nAnother line"))
        self.assertEqual(result, {"status": "retrieved", "excerpt": section.decode("ascii")})

    def test_documentation_marker_at_body_start_and_crlf_line_endings(self):
        marker = WORKER.DOCUMENTATION["struct"]
        text = f"{marker}\nNext line: café\n"
        for name, body in (("first line", text), ("CRLF", ("Preamble\n" + text).replace("\n", "\r\n"))):
            with self.subTest(name=name):
                self.assertEqual(self.request("documentation", "struct", reply(body.encode("utf-8"))),
                                 {"status": "retrieved", "excerpt": text.rstrip()})

    def test_redirect_and_invalid_http_framing_fail_closed(self):
        body = f"\n{WORKER.DOCUMENTATION['wave']}...\nReference text\n".encode("ascii")
        content_type = ("Content-Type", "text/plain")
        length = ("Content-Length", str(len(body)))
        correct = [content_type, length]
        for name, status, headers in (
            ("redirect", "302 Found", [("Location", "https://127.0.0.1/never")]),
            ("same-origin redirect", "301 Moved Permanently", [("Location", "/still-disallowed")]),
            ("non-200", "206 Partial Content", correct),
            ("missing length", "200 OK", [content_type]),
            ("missing type", "200 OK", [length]),
            ("duplicate lengths", "200 OK", correct + [length]),
            ("duplicate types", "200 OK", correct + [content_type]),
            ("non-decimal", "200 OK", [content_type, ("Content-Length", "+" + length[1])]),
            ("truncated", "200 OK", [content_type, ("Content-Length", str(len(body) + 1))]),
            ("transfer coding", "200 OK", correct + [("Transfer-Encoding", "identity")]),
            ("content coding", "200 OK", correct + [("Content-Encoding", "gzip")]),
            ("content range", "200 OK", correct + [("Content-Range", f"bytes 0-{len(body) - 1}/{len(body)}")]),
            ("wrong type", "200 OK", [("Content-Type", "text/html"), length]),
        ):
            with self.subTest(name=name):
                self.dns.reset_mock()
                self.tls_socket.sendall.reset_mock()
                expected = "blocked" if "redirect" in name else "invalid_response"
                self.assertEqual(self.request("documentation", "wave", reply(body, status, headers)), {"status": expected})
                self.dns.assert_called_once()
                self.tls_socket.sendall.assert_called_once()

    def test_complete_body_over_source_cap_is_rejected(self):
        topic = "struct"
        marker = WORKER.DOCUMENTATION[topic]
        start = f"\n{marker}\n".encode("ascii")
        at_cap = start + b"x" * (WORKER.MAX_SOURCE_BYTES - len(start))
        self.assertEqual(self.request("documentation", topic, reply(at_cap)), {"status": "retrieved", "excerpt": marker})
        self.assertEqual(self.request("documentation", topic, reply(at_cap + b"x")), {"status": "invalid_response"})

    def test_reviewed_dependency_replay_over_the_real_worker_pipe(self):
        source = b"raise AssertionError('preparation must not import the dependency')\n"
        pins = {"DEPENDENCY_BYTES": len(source), "DEPENDENCY_SHA256": hashlib.sha256(source).hexdigest()}
        prepared = {"status": "prepared", "library": base64.b64encode(source).decode("ascii")}
        host, path = WORKER.DEPENDENCY_HOST, WORKER.DEPENDENCY_PATH
        worker = replay_worker(host, path, reply(source), **pins)
        self.assertEqual(replay_reviewed_fetch(worker, "dependency", WORKER.DEPENDENCY_ID, True, True),
                         (prepared, [1, 2]))
        tampered = replay_worker(host, path, reply(source.replace(b"must", b"will")), **pins)
        self.assertEqual(replay_reviewed_fetch(tampered, "dependency", WORKER.DEPENDENCY_ID, True),
                         ({"status": "tampered"}, [1]))

    def test_documentation_replay_requires_approval_before_start_and_after_response(self):
        topic = "struct"
        text = WORKER.DOCUMENTATION[topic] + " in this synthetic reference."
        worker = replay_worker(WORKER.DOCUMENTATION_HOST, WORKER.DOCUMENTATION_PATH + topic + ".rst.txt",
                               reply(f"Title\n{text}\n".encode("ascii")))
        call = (worker, "documentation", topic)
        cancelled = {"status": "cancelled"}
        with patch.object(BRIDGE.subprocess, "Popen") as spawn:
            self.assertEqual(replay_reviewed_fetch(*call, False), (cancelled, [1]))
            spawn.assert_not_called()
        self.assertEqual(replay_reviewed_fetch(*call, True, False), (cancelled, [1, 2]))
        self.assertEqual(replay_reviewed_fetch(*call, True, True), ({"status": "retrieved", "excerpt": text}, [1, 2]))

    def test_nonpublic_addresses_never_open_a_socket(self):
        for address in (
            "0.0.0.0", "10.0.0.1", "100.64.0.1", "127.0.0.1", "169.254.0.1", "172.16.0.1",
            "192.0.0.8", "192.0.2.1", "192.88.99.1", "192.168.0.1", "198.18.0.1", "224.0.0.1", "240.0.0.1",
        ):
            with self.subTest(address=address):
                self.dns.return_value = [self.answer(address), self.answer("93.184.216.34")]
                self.assertEqual(self.request("documentation", "struct"), {"status": "blocked"})
        WORKER.socket.socket.assert_not_called()

    def test_tls_dns_and_wall_deadline_failures_are_coarse(self):
        self.tls.wrap_socket.side_effect = ssl.SSLCertVerificationError("private certificate detail")
        self.assertEqual(self.request("documentation", "csv"), {"status": "blocked"})
        self.tls_socket.sendall.assert_not_called()
        self.dns.side_effect = socket.gaierror("private resolver detail")
        self.assertEqual(self.request("documentation", "csv"), {"status": "offline"})
        self.dns.side_effect = lambda *args: time.sleep(1)
        with patch.object(WORKER, "REQUEST_SECONDS", 0.05):
            self.assertEqual(self.request("documentation", "csv"), {"status": "timeout"})


if __name__ == "__main__":
    unittest.main()
