"""Disposable editor bridge. This file is outside the addon and its ZIP."""

import base64
import json
import os
from pathlib import Path
import re
import select
import signal
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from fixtures.isolated_runner_fixture import (
    LIBC, RECORDING, FrozenInput, Job, ProofError, Scope, broker, close_fds_except, digest, require, syscall,
)
from fixtures import isolated_resources as resources


def emit(fd, event):
    data = json.dumps(event, separators=(",", ":")).encode("ascii") + b"\n"
    require(len(data) <= 4096 and os.write(fd, data) == len(data), "Invalid supervisor reply")


def fork_supervisor(scope, job):
    owner_read, owner_write = os.pipe()
    reply_read, reply_write = os.pipe()
    try:
        pid = os.fork()
    except OSError:
        for fd in (owner_read, owner_write, reply_read, reply_write):
            os.close(fd)
        raise
    if pid == 0:
        try:
            null = os.open(os.devnull, os.O_RDWR)
            os.dup2(null, 0)
            os.dup2(null, 1)
            # Only the approved anonymous descriptor is inherited. No source
            # paths, other selections or editor pipes are visible here.
            close_fds_except({0, 1, 2, owner_read, reply_write, job.frozen_input.fd})
            try:
                result = broker(scope, job, owner_read, lambda event: emit(reply_write, event))
            except (OSError, ProofError, ValueError):
                result = {"status": "unconfirmed"}
            emit(reply_write, {"event": "settled", **result})
        finally:
            os._exit(0)
    os.close(owner_read)
    os.close(reply_write)
    return pid, owner_write, reply_read


def reap_supervisor(pid):
    deadline = time.monotonic() + 2.5
    while True:
        child, status = os.waitpid(pid, os.WNOHANG)
        if child:
            return status == 0
        if time.monotonic() >= deadline:
            os.kill(pid, signal.SIGKILL)
            os.waitpid(pid, 0)
            return False
        time.sleep(0.005)


def signal_supervisor(fd, command):
    try:
        os.write(fd, command)
    except BrokenPipeError:
        pass  # Drain an already buffered settlement instead of guessing.


def supervise(pipe, selections, scope, request, job):
    token, serial = request["revision"], request["serial"]
    selected = selections.selections[token]
    pid, owner, events = fork_supervisor(scope, job)
    report = None
    stage, data = "", bytearray()
    try:
        deadline = time.monotonic() + 15
        while report is None and time.monotonic() < deadline:
            command = pipe.receive_owner(0)
            if command is not None:
                if command.get("op") == "drop" and command.get("serial") == 0:
                    selections.drop(command["tokens"])
                    if stage in ("committed", "running") and token in command["tokens"]:
                        signal_supervisor(owner, b"S")
                        stage = "stopping"
                elif command == {"op": "workflow_commit", "serial": serial} and stage == "parked":
                    stage = "committing"
                elif command == {"op": "workflow_stop", "serial": serial}:
                    signal_supervisor(owner, b"S")
                    stage = "stopping"
                else:
                    raise EOFError
                continue  # Process queued retirements/Stop before authorizing release.
            if stage == "committing":
                current = selections.selections.get(token)
                authorized = (current is selected and current.snapshot >= 0 and
                              current.expires > time.monotonic() and
                              current.snapshot == job.frozen_input.fd and
                              current.digest == job.frozen_input.sha256)
                signal_supervisor(owner, b"R" if authorized else b"V")
                stage = "committed"
            if stage in ("committed", "running") and time.monotonic() >= selected.expires:
                selections.drop([token])
                signal_supervisor(owner, b"S")
                stage = "stopping"
            ready, _, _ = select.select([events], [], [], 0.01)
            if not ready:
                continue
            chunk = os.read(events, 4096)
            if not chunk:
                break
            data.extend(chunk)
            require(len(data) <= 8192, "Oversized supervisor reply")
            while b"\n" in data:
                line, _, data = data.partition(b"\n")
                event = json.loads(line)
                match event.pop("event"):
                    case "ready":
                        if stage != "stopping":
                            signal_supervisor(owner, b"R")  # The editor consumed a Run decision.
                    case "parked":
                        if stage != "stopping":
                            stage = "parked"
                            pipe.send({"serial": serial, "progress": 1})
                    case "running":
                        if stage != "stopping":
                            stage = "running"
                        pipe.send({"serial": serial, "progress": 2})
                    case "output":
                        pipe.send({"serial": serial, "progress": 3})
                    case "settled":
                        report = event
                        break
    except BrokenPipeError:
        # The supervisor may already have replied; an unobserved outcome is
        # deliberately unconfirmed and is never retried.
        pass
    finally:
        os.close(owner)
        os.close(events)
        if not reap_supervisor(pid):
            report = {"status": "unconfirmed"}
    return report if report is not None else {"status": "unconfirmed"}


def run_request(pipe, selected, settings, request):
    fields = {"op", "serial", "revision", "program", "program_sha256", "arguments", "runner", "output_kind"}
    require(request.keys() in (fields, fields | {"library"}),
             "Unexpected private Run fields")
    require(type(request["serial"]) is int and request["serial"] > 0 and
            request["runner"] == settings["runner"], "Private runner binding differs")
    token = request["revision"]
    require(isinstance(token, str) and re.fullmatch(r"[0-9a-f]{32}", token), "Invalid revision identity")
    item = selected.selections.get(token)
    if item is None or item.snapshot < 0 or item.expires <= time.monotonic():
        return {"status": "rejected", "reason": "stale"}
    previews = settings.get("previews", False)
    if (request["output_kind"] not in (("json", "png") if previews else ("json",))
            or not previews and (item.revision[2] != len(RECORDING) or item.digest != digest(RECORDING))):
        return {"status": "rejected", "reason": "identity"}
    program = request["program"].encode("utf-8")
    arguments = request["arguments"]
    require(0 < len(program) <= 8192 and b"\0" not in program and digest(program) == request["program_sha256"] and
            isinstance(arguments, list) and len(arguments) <= 8 and all(
                isinstance(arg, str) and "\0" not in arg and len(arg.encode("utf-8")) <= 256 for arg in arguments),
            "Program or arguments differ from the private contract")
    scope = Scope(Path(settings["root"]), Path(settings["cgroup"]), settings["launcher"], settings["busybox"],
                  settings["program"])
    library = None
    if "library" in request:
        encoded = request["library"]
        if not isinstance(encoded, str) or len(encoded) > 4 * ((resources.MEMBER_LIMIT + 2) // 3):
            return {"status": "rejected", "reason": "identity"}
        try:
            library = base64.b64decode(encoded, validate=True)
        except ValueError:
            return {"status": "rejected", "reason": "identity"}
        if (not resources.library_matches(library, resources.PINS)
                or base64.b64encode(library).decode("ascii") != encoded
                or settings["versions"].get("awk") != resources.MANIFEST["requires"]["awk"]):
            return {"status": "rejected", "reason": "identity"}
    job = Job(arguments=tuple(arguments), review_release=True,
              frozen_input=FrozenInput(item.snapshot, item.digest, item.revision[2]), script=program,
              library=library, output_kind=request["output_kind"])
    return supervise(pipe, selected, scope, request, job)


def resource_command(pipe, serial, timeout):
    deadline = time.monotonic() + timeout
    while True:
        command = pipe.receive_owner(max(0, deadline - time.monotonic()))
        if command == {"op": "resource_stop", "serial": serial}:
            return "stop"
        if command is not None and command.get("op") == "drop" and command.get("serial") == 0:
            pipe.selections.drop(command["tokens"])
            continue
        if command == {"op": "resource_continue", "serial": serial}:
            return "continue"
        require(command is None, "Unexpected private resource command")
        return None


def resource_gate(pipe, serial, stage):
    pipe.send({"serial": serial, "progress": stage})
    return resource_command(pipe, serial, 2) == "continue" and resource_command(pipe, serial, 0) is None


def download(pipe, serial, kind, port):
    parent = os.getpid()

    def die_with_broker():
        syscall(LIBC.prctl(1, signal.SIGKILL, 0, 0, 0))  # PR_SET_PDEATHSIG
        if os.getppid() != parent:
            os._exit(125)

    # The fixed network worker receives just the route kind and provisioned
    # port. It has no selection descriptors, model credentials or project env.
    worker_path = Path(__file__).resolve().with_name("isolated_resources.py")
    deadline = time.monotonic() + resources.FETCH_SECONDS
    with subprocess.Popen([sys.executable, "-I", "-S", "-B", str(worker_path), kind, str(port)],
                          env={}, cwd="/", stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, close_fds=True, preexec_fn=die_with_broker) as worker:
        try:
            body = bytearray()
            limit = resources.ROUTES[kind].limit
            while time.monotonic() < deadline:
                command = resource_command(pipe, serial, 0)
                if command is not None:
                    return "cancelled", b""
                if not select.select([worker.stdout], [], [], 0.01)[0]:
                    continue
                chunk = os.read(worker.stdout.fileno(), limit + 1 - len(body))
                if not chunk:
                    remaining = deadline - time.monotonic()
                    code = worker.wait(timeout=max(0, remaining))
                    return ("received", bytes(body)) if code == 0 else (resources.FETCH_ERRORS.get(code, "invalid_response"), b"")
                body.extend(chunk)
                if len(body) > limit:
                    return "invalid_response", b""
            return "timeout", b""
        except subprocess.TimeoutExpired:
            return "timeout", b""
        finally:
            if worker.poll() is None:
                worker.kill()


def resource_request(pipe, settings, request):
    require(request.keys() == {"op", "serial", "kind", "url"} and type(request["serial"]) is int and request["serial"] > 0,
            "Unexpected private resource request")
    serial, kind = request["serial"], request["kind"]
    if kind not in resources.ROUTES:
        return {"status": "blocked"}
    port = settings["ports"][kind]
    if kind == "dependency" and request["url"] == resources.approved_url(kind, settings["offline_port"]):
        port = settings["offline_port"]  # The fixture's reserved, non-listening control.
    if request["url"] != resources.approved_url(kind, port):
        return {"status": "blocked"}
    if not resource_gate(pipe, serial, 1):
        return {"status": "cancelled"}
    status, body = download(pipe, serial, kind, port)
    if status != "received":
        return {"status": status}
    if kind == "dependency":
        status, library = resources.decode_archive(body, resources.PINS, settings["versions"])
        result = {"status": status}
        if status == "prepared":
            result["library"] = base64.b64encode(library).decode("ascii")
    else:
        try:
            result = {"status": "retrieved", "excerpt": body.decode("utf-8", errors="strict")}
        except UnicodeDecodeError:
            result = {"status": "invalid_response"}
    # The network process is already gone. Stale/cancelled completion may
    # neither publish a library nor offer documentation to the provider.
    return result if resource_gate(pipe, serial, 2) else {"status": "cancelled"}


def main():
    settings = json.loads(os.environ["ORCA_ISOLATED_WORKFLOW"])
    root = Path(settings["root"])
    require((root / "workflow-v1").read_text(encoding="ascii") == settings["runner"] and
            Path(__file__).resolve().is_relative_to(root), "The offline runner proof is absent")
    # The existing GDScript loader supplied the verified GA-2 broker bytes.
    # Only those trusted bytes are loaded here; reviewed program text is
    # sealed as data for the child, never Python or host command input.
    source = sys.argv.pop(2)
    freeze = {"__name__": "orca_fixture_freeze"}
    exec(compile(source, "verified_file_reference_snapshots", "exec"), freeze)
    base_pipe = freeze["Pipe"]
    base_broker = freeze["Broker"]

    class FixturePipe(base_pipe):
        def receive_owner(self, timeout):
            return super().receive(timeout)

        def receive(self, timeout):
            request = self.receive_owner(timeout)
            if request is None or request.get("op") not in ("workflow_run", "workflow_resource"):
                return request
            try:
                if request["op"] == "workflow_run":
                    report = run_request(self, self.selections, settings, request)
                else:
                    report = resource_request(self, settings, request)
            except (OSError, ProofError, ValueError, TypeError, AttributeError):
                report = {"status": "unconfirmed" if request["op"] == "workflow_run" else "invalid_response"}
            self.send({"serial": request["serial"], "status": json.dumps(report, separators=(",", ":"))})
            return {"op": "cancel", "serial": 0}  # A handled command, without altering GA-2's loop.

    class FixtureBroker(base_broker):
        def __init__(self, pipe, project, storage):
            super().__init__(pipe, project, storage)
            pipe.selections = self

    freeze.update(Pipe=FixturePipe, Broker=FixtureBroker)
    freeze["main"]()


if __name__ == "__main__":
    try:
        main()
    except (EOFError, OSError, ProofError, ValueError, KeyError):
        sys.exit(1)
