"""Turn a reviewed editor operation into one confined job or one catalog fetch."""

import base64
import ctypes
import hashlib
import json
import os
import re
import select
import signal
import subprocess
import sys
import time


class Decision:
    """Handle Stop and selection retirement even while the supervisor is parked."""

    def __init__(self, broker, serial, revisions=()):
        self.broker = broker
        self.serial = serial
        self.selected = tuple((token, broker.selections.get(token)) for token in revisions)
        self.inputs = tuple((item.snapshot, item.digest) if item is not None else (-1, "")
                            for _, item in self.selected)
        self.stopped = False

    def receive(self, timeout):
        command = self.broker.pipe.receive(timeout)
        if command is None:
            return None
        if command.get("op") == "drop" and command.get("serial") == 0:
            self.broker.drop(command["tokens"])
            return "drop"
        if command == {"op": "review_stop", "serial": self.serial}:
            self.stopped = True
            return "stop"
        if command == {"op": "review_commit", "serial": self.serial}:
            return "commit"
        raise EOFError

    def _selections_current(self):
        now = time.monotonic()
        return all(item is not None and self.broker.selections.get(token) is item
                   and fd >= 0 and item.snapshot == fd and item.digest == digest and now < item.expires
                   for (token, item), (fd, digest) in zip(self.selected, self.inputs))

    def cancelled(self):
        while not self.stopped:
            command = self.receive(0)
            if command is None:
                break
            if command == "commit":
                self.stopped = True  # Never bank approval for a later stage.
        if not self._selections_current():
            self.stopped = True
        return self.stopped

    def approve(self, stage=1):
        if self.cancelled():
            return False
        self.broker.pipe.send({"serial": self.serial, "progress": stage})
        expires = min((item.expires for _, item in self.selected), default=float("inf"))
        deadline = min(time.monotonic() + 2, expires)
        while time.monotonic() < deadline:
            command = self.receive(max(0, deadline - time.monotonic()))
            if command == "commit":
                return not self.cancelled()
            if command != "drop" or not self._selections_current():
                break
        return False


def fetch(worker_code, kind, key, decision):
    """Use a credential-free child without any reference, editor or job descriptors."""
    parent = os.getpid()

    def bind_lifetime():
        if ctypes.CDLL(None).prctl(1, signal.SIGKILL, 0, 0, 0) or os.getppid() != parent:
            os._exit(125)

    if not decision.approve():
        return {"status": "cancelled"}
    payload = json.dumps({"kind": kind, "key": key}).encode("ascii")
    deadline = time.monotonic() + 8
    with subprocess.Popen([sys.executable, "-I", "-S", "-B", "-c", worker_code],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                          cwd="/", env={}, close_fds=True, preexec_fn=bind_lifetime) as worker:
        try:
            worker.stdin.write(payload)
            worker.stdin.close()
            raw = bytearray()
            while time.monotonic() < deadline:
                if decision.cancelled():
                    return {"status": "cancelled"}
                if not select.select([worker.stdout], [], [], 0.02)[0]:
                    continue
                data = os.read(worker.stdout.fileno(), 4096)
                if not data:
                    if worker.wait(timeout=0.5) != 0:
                        return {"status": "invalid_response"}
                    report = json.loads(raw)
                    if not isinstance(report, dict):
                        return {"status": "invalid_response"}
                    if report.get("status") in ("prepared", "retrieved") and not decision.approve(2):
                        return {"status": "cancelled"}
                    return report
                raw.extend(data)
                if len(raw) > 96 * 1024:
                    return {"status": "invalid_response"}
            return {"status": "timeout"}
        finally:
            if worker.poll() is None:
                worker.kill()
                worker.wait(timeout=1)


class Workflow:
    def __init__(self, broker, runtime, results, worker_code, runtime_pin):
        self.broker = broker
        self.runtime = runtime
        self.read_artifacts = results.read_artifacts
        self.worker_code = worker_code
        self.pin = runtime_pin
        self.prepared_digest = None
        self.available = False

    def check(self):
        self.available = False
        self.prepared_digest = None
        manifest = self.runtime.probe()
        if not manifest:
            return {}
        self.available = True
        return {"version": manifest["version"], "tools": manifest["tools"], "sha256": self.pin}

    def handle(self, request):
        if not self.available or request.get("runner") != self.pin:
            return {"status": "rejected", "reason": "identity"}
        if request["op"] == "review_resource":
            kind = request["kind"]
            key = request["key"]
            if kind not in ("dependency", "documentation") or not isinstance(key, str) or not 1 <= len(key) <= 128:
                return {"status": "invalid"}
            try:
                result = fetch(self.worker_code, kind, key, Decision(self.broker, request["serial"]))
                if kind == "dependency" and result.get("status") == "prepared":
                    self.prepared_digest = hashlib.sha256(base64.b64decode(result["library"], validate=True)).digest()
                return result
            except (OSError, ValueError, KeyError, subprocess.SubprocessError):
                return {"status": "invalid_response"}
        if request["op"] != "review_job":
            raise EOFError

        invalid = {"status": "rejected", "reason": "identity"}
        fields = {"op", "serial", "runner", "program", "program_sha256", "arguments", "output_kind"}
        keys = request.keys() - {"library"}
        if keys == fields | {"revision"}:
            revisions = (request["revision"],)
        elif keys == fields | {"revisions"}:
            revisions = request["revisions"]
            if not isinstance(revisions, list) or not 2 <= len(revisions) <= 4:
                return invalid
        else:
            return invalid
        if (any(not isinstance(token, str) or not re.fullmatch(r"[0-9a-f]{32}", token) for token in revisions)
                or len(set(revisions)) != len(revisions)):
            return invalid

        decision = Decision(self.broker, request["serial"], revisions)
        if decision.cancelled():
            return {"status": "rejected", "reason": "stale"}
        arguments = request["arguments"]
        kind = request["output_kind"]
        try:
            if not isinstance(request["program"], str):
                return invalid
            program = request["program"].encode("utf-8")
            if (not 0 < len(program) <= 8192 or b"\0" in program or kind not in ("json", "png")
                    or hashlib.sha256(program).hexdigest() != request["program_sha256"]
                    or not isinstance(arguments, list) or len(arguments) > 8
                    or any(not isinstance(arg, str) or "\0" in arg or len(arg.encode("utf-8")) > 256
                           for arg in arguments)):
                return invalid
            library = None
            if "library" in request:
                library = base64.b64decode(request["library"], validate=True)
                if not 0 < len(library) <= 65536 or hashlib.sha256(library).digest() != self.prepared_digest:
                    return invalid
        except (TypeError, ValueError):
            return invalid

        def authorize():
            if not decision.approve():
                return False
            self.broker.pipe.send({"serial": decision.serial, "progress": 2})
            return True

        parameters = (program, arguments, kind, authorize, decision.cancelled, self.read_artifacts, library)
        if len(decision.inputs) == 1:
            result = self.runtime.run(*decision.inputs[0], *parameters)
        else:
            result = self.runtime.run_inputs(decision.inputs, *parameters)
        if result.get("status") == "unconfirmed":
            self.available = False
        return result
