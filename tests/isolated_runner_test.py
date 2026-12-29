#!/usr/bin/env python3
"""Run the fixed recording job and containment matrix on an already delegated Linux host."""

import argparse
from contextlib import ExitStack, contextmanager
import fcntl
import json
import os
from pathlib import Path
import platform
import select
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
import traceback

sys.dont_write_bytecode = True
from fixtures.isolated_runner_fixture import (
    ACTIVE, DIR, LAUNCHER, LIBC, LIMITS, MALFORMED, OUTPUT_BYTES, PROBE, RECORDING,
    SUMMARY, TAIL_BYTES, Job, ProofError, Scope, broker, close_fds_except, digest,
    identity, opened, populated, read_bytes, read_control, recover, require, syscall, tasks, write_control,
)
from run_editor_test import failure_reason


FIXTURES = Path(__file__).resolve().with_name("fixtures")
ENVIRONMENT = {"PATH": "/usr/bin:/bin", "LC_ALL": "C"}
CONTROLLERS = {"cpu", "memory", "pids"}
CGROUP = Path("/sys/fs/cgroup")


def emit(fd, message):
    try:
        os.write(fd, json.dumps(message, separators=(",", ":")).encode("ascii") + b"\n")
    except BrokenPipeError:
        pass  # Loss of the owner still requires cleanup.


def serve(scope, job, owner, events):
    os.set_blocking(events, False)
    try:
        result = broker(scope, job, owner, lambda event: emit(events, event))
    except (OSError, ProofError, ValueError) as error:
        # Keep attempted recovery bound to the same scope. Fixture errors themselves
        # are local diagnostics; no guest-controlled text or arguments are included.
        print(f"fixture broker: {type(error).__name__}: {error.strerror if isinstance(error, OSError) else error}",
              file=sys.stderr, flush=True)
        result = {"status": "unconfirmed"}
    emit(events, {"event": "settled", **result})


class EventReader:
    def __init__(self, fd):
        self.fd = fd
        self.pending = bytearray()

    def read(self, timeout):
        deadline = time.monotonic() + timeout
        while b"\n" not in self.pending:
            require(select.select([self.fd], [], [], max(0, deadline - time.monotonic()))[0],
                    "Timed out waiting for a broker event")
            data = os.read(self.fd, 4096)
            require(data and len(self.pending) + len(data) <= 8192, "Missing or oversized broker event")
            self.pending.extend(data)
        raw, _, self.pending = self.pending.partition(b"\n")
        return json.loads(raw)


class Owner:
    def __init__(self, scope, job, sentinel=None):
        read_owner, self.commands = os.pipe()
        self.events, write_events = os.pipe()
        self.pid = os.fork()
        if self.pid == 0:
            try:
                kept = {0, 1, 2, read_owner, write_events}
                if sentinel is not None:
                    # Simulate an inheritable editor-side credential descriptor and env.
                    os.dup2(sentinel, 200, inheritable=True)
                    kept.add(200)
                    os.environ["ORCA_GA3_SECRET"] = "disposable-secret"
                close_fds_except(kept)
                serve(scope, job, read_owner, write_events)
            except BaseException:
                traceback.print_exc()
                os._exit(1)
            os._exit(0)
        os.close(read_owner)
        os.close(write_events)
        self.reader = EventReader(self.events)

    def event(self, expected, timeout=4):
        event = self.reader.read(timeout)
        require(event.get("event") == expected, f"Expected {expected}, received {event}")
        return event

    def send(self, command):
        os.write(self.commands, command)

    def close_commands(self):
        if self.commands is not None:
            os.close(self.commands)
            self.commands = None

    def wait(self, timeout=4):
        deadline = time.monotonic() + timeout
        while self.pid is not None:
            child, status = os.waitpid(self.pid, os.WNOHANG)
            if child:
                self.pid = None
                return os.waitstatus_to_exitcode(status)
            require(time.monotonic() < deadline, "Broker did not exit")
            time.sleep(0.005)

    def kill(self):
        os.kill(self.pid, signal.SIGKILL)
        require(self.wait() == -signal.SIGKILL, "Owned broker did not die")


@contextmanager
def start(scope, job=Job(), sentinel=None):
    owner = Owner(scope, job, sentinel)
    try:
        yield owner
    finally:
        owner.close_commands()
        os.close(owner.events)
        if owner.pid is not None:
            try:
                require(owner.wait() == 0, "Broker failed")
            except ProofError:
                if owner.pid is not None:
                    owner.kill()
                raise


def finished(scope, owner, expected, reason=None):
    report = owner.reader.read(13)
    if report.get("event") == "output":
        report = owner.reader.read(2)
    require(report.get("event") == "settled", f"Expected settlement, received {report}")
    require(report["status"] == expected and (reason is None or report.get("reason") == reason),
            f"Expected {expected}/{reason}, received {report}")
    require(owner.wait() == 0, "Broker failed")
    if "cleanup_ms" in report:
        require(report["cleanup_ms"] <= 2000, "Cleanup exceeded two seconds")
    if expected not in ("busy", "unconfirmed"):
        with scope.ownership() as (stage, domain):
            require(not populated(domain) and tasks(domain) == 0, "Job tasks survived settlement")
            require(ACTIVE not in os.listdir(stage), "Settled job retained its active marker")
        require(not list((scope.root / "stage-v1/work").iterdir()), "Scratch escaped its mount namespace")
    return report


def launched(owner):
    owner.event("ready")
    owner.send(b"R")
    owner.event("running")


def run(scope, job=Job(), expected="completed", reason=None, sentinel=None, writes_output=False):
    with start(scope, job, sentinel) as owner:
        launched(owner)
        if writes_output:
            owner.event("output")
        return finished(scope, owner, expected, reason)


def preflight(scope):
    probe = run(scope, Job(probe="list"), writes_output=True)
    require(probe["root_exact"], "Minimal root mount probe did not match")
    for name in ("cgroup", "ipc", "mnt", "net", "pid", "uts"):
        require(probe["namespaces"][name + "-namespace"] != (Path("/proc/self/ns") / name).stat().st_ino,
                f"{name} namespace is not isolated")
    uid = run(scope, Job(probe="uid"), writes_output=True)
    require(uid["uid_mapped"], "Expected an unprivileged UID in the inner user namespace")
    muted = run(scope, Job(probe="muted"))
    require(muted["seen"] == 0 and not muted["root_exact"], "Seccomp write denial was not enforced")
    with start(scope, Job(probe="sleep")) as owner:
        launched(owner)
        owner.event("sandbox")
        deadline = time.monotonic() + 2
        with opened(scope.cgroup, DIR) as domain:
            while tasks(domain) < 3:
                require(time.monotonic() < deadline, "Trusted prerequisite probe never entered the domain")
                time.sleep(0.005)
        owner.send(b"S")
        stopped = finished(scope, owner, "cancelled", "owner")
        require(stopped["namespaces"].get("child-pid", 0) > 0, "Launcher had not established the namespaces")
    print("PASS prerequisites: private root and namespaces, write-denying seccomp control, delegated cgroup placement and kill", flush=True)


@contextmanager
def local_peers(root):
    with ExitStack() as resources:
        addresses = (("127.0.0.1", 0), ("192.0.2.1", 0), str(root / "editor.sock"), "\x00orca-ga3-fixture")
        peers = []
        for address in addresses:
            inet = isinstance(address, tuple)
            family = socket.AF_INET if inet else socket.AF_UNIX
            peer = resources.enter_context(socket.socket(family))
            peer.bind(address)
            peer.listen(2)
            peer.settimeout(1)
            # Demonstrate that each synthetic sentinel peer really is reachable
            # from the fixture's outer network namespace.
            with socket.socket(family) as control:
                control.settimeout(1)
                control.connect(peer.getsockname())
                connection, _ = peer.accept()
                connection.close()
            peers.append(peer)
        yield tuple(str(peer.getsockname()[1]) for peer in peers[:2])
        require(not select.select(peers, [], [], 0)[0], "Sandbox contacted a synthetic peer")


def prepare_sentinels(root):
    sentinels = root / "sent"
    names = ("sibling", "project/project.godot", "home/config", "vault/token")
    for name in names:
        path = sentinels / name
        path.parent.mkdir(exist_ok=True)
        path.write_text(f"disposable {name}\n", encoding="ascii")
    sources = [*(sentinels / name for name in names), root / "events.orcarec", root / "recording-job"]
    return sentinels, {path: digest(path.read_bytes()) for path in sources}


def assert_hashes(original):
    require(original == {path: digest(path.read_bytes()) for path in original},
            "An input, executable or disposable project/secret sentinel changed")


def exercise_boundaries(scope, sentinels, original):
    with local_peers(sentinels) as ports, opened(sentinels / "vault/token") as sentinel:
        report = run(scope, Job(arguments=("boundary", str(sentinels), *ports)), sentinel=sentinel)
        require(report.get("summary") == SUMMARY, "Wrong boundary check summary")
    print("PASS containment: read-only input/runtime/root, no sibling/home/project/vault, env, descriptors, IPC or synthetic network contact", flush=True)

    selected = scope.root / "events.orcarec"
    saved = scope.root / "selected.saved"
    with start(scope) as owner:
        owner.event("ready")  # Exact input has already been copied into the sealed handle.
        selected.rename(saved)
        selected.write_bytes(MALFORMED)
        try:
            owner.send(b"R")
            owner.event("running")
            require(finished(scope, owner, "completed").get("summary") == SUMMARY,
                    "Late source replacement affected the frozen input")
        finally:
            saved.replace(selected)
    for substitute in (os.symlink, os.link):
        selected.rename(saved)
        try:
            substitute(saved, selected)
            with start(scope) as owner:
                finished(scope, owner, "rejected", "identity")
        finally:
            selected.unlink(missing_ok=True)
            saved.replace(selected)
    assert_hashes(original)
    print("PASS sealed revision survives source replacement; linked sources refused; input/project/sentinel hashes unchanged", flush=True)

    for kind in ("symlink", "hardlink", "directory", "fifo", "oversize", "extra", "duplicate", "wrong-type", "malformed"):
        run(scope, Job(arguments=("artifact", kind)), expected="rejected", reason="artifact")
    print("PASS nine linked, special, oversized, undeclared or invalid JSON results refused after reap", flush=True)


def exercise_limits(scope):
    for mode in ("disk", "inodes", "pids"):
        report = run(scope, Job(arguments=(mode,)))
        require(report.get("summary") == SUMMARY, f"{mode} did not hit the enforced bound")
        if mode == "pids":
            require(report["pids_blocked"] >= 1, "The thread/child count did not hit pids.max")
    print("PASS quota exhaustion: 32 MiB bytes and 128 inodes (ENOSPC), 8 tasks including threads and children (EAGAIN)", flush=True)

    memory = run(scope, Job(arguments=("memory",)), "limited", "memory")
    require(memory["oom_kill"] >= 1 and "summary" not in memory, "Memory was not limited by the cgroup")
    print(f"PASS 256 MiB and zero swap; memory.oom_kill delta={memory['oom_kill']}, cleanup={memory['cleanup_ms']} ms", flush=True)

    output = run(scope, Job(arguments=("output",)), "limited", "output", writes_output=True)
    require(OUTPUT_BYTES - 4096 <= output["seen"] <= OUTPUT_BYTES and output["retained"] == TAIL_BYTES
            and "summary" not in output, "Combined output cap or private tail was not enforced")
    print(f"PASS combined stdout/stderr: {output['seen']} bytes accepted, {output['retained']} retained, cleanup={output['cleanup_ms']} ms", flush=True)

    for mode in ("cpu", "idle"):
        report = run(scope, Job(arguments=(mode,)), "limited", "wall")
        require(10000 <= report["elapsed_ms"] <= 10500 and "summary" not in report, "Independent wall deadline was not enforced")
        require(report["usage_usec"] <= 10_500_000, "Job exceeded one core of aggregate CPU")
        if mode == "cpu":
            require(report["nr_throttled"] > 0, "CPU cgroup did not throttle the multi-process load")
        print(f"PASS {mode} watchdog: {report['elapsed_ms']} ms wall, {report['usage_usec']} us CPU, "
              f"{report['nr_throttled']} throttles, cleanup={report['cleanup_ms']} ms", flush=True)


def reaped_orphans():
    # The fixture is a subreaper for its own disposable process tree.
    deadline = time.monotonic() + 2
    while True:
        try:
            child, _ = os.waitpid(-1, os.WNOHANG)
        except ChildProcessError:
            return
        if child == 0:
            require(time.monotonic() < deadline, "A fixture process survived cleanup")
            time.sleep(0.005)


def exercise_lifetime(scope):
    for job in (Job(missing_launcher=True), Job(wrong_launcher=True),
                Job(missing_program=True), Job(wrong_program=True)):
        with start(scope, job) as owner:
            finished(scope, owner, "rejected", "identity")
    with start(scope) as owner:
        owner.event("ready")
        owner.send(b"S")
        finished(scope, owner, "cancelled")
    with start(scope) as owner:
        owner.event("ready")
        owner.send(b"RS")
        finished(scope, owner, "cancelled", "owner")
    print("PASS absent/mismatched launcher or program and Stop before release: zero starts", flush=True)

    for command in (b"S", b"V", None):
        with start(scope, Job(arguments=("detach",))) as owner:
            launched(owner)
            require(owner.event("output")["tasks"] >= 4, "Detached child did not start")
            with start(scope) as other:
                finished(scope, other, "busy")
            with start(scope, Job(recover_only=True)) as other:
                finished(scope, other, "busy")
            if command is None:
                owner.close_commands()
            else:
                owner.send(command)
            report = finished(scope, owner, "cancelled", "owner")
            require(report["seen"] > 0 and "summary" not in report, "Unexpected cancellation receipt")
        reaped_orphans()
    print("PASS detached descendant, progress, shared project lease, Stop/revocation during output and owner-pipe loss", flush=True)

    stage = scope.root / "stage-v1"
    unrelated = stage / "unowned"
    unrelated.write_text("untouched", encoding="ascii")
    with start(scope, Job(arguments=("detach",))) as owner:
        launched(owner)
        require(owner.event("output")["tasks"] >= 4, "Detached child did not start before broker death")
        owner.kill()
    require((stage / ACTIVE).is_file(), "Crash did not preserve the recovery marker")
    with start(scope) as owner:
        finished(scope, owner, "unconfirmed")
    reaped_orphans()  # Parent-death closure is independent of restart recovery.
    with start(scope, Job(recover_only=True)) as restart:
        finished(scope, restart, "recovered")
    reaped_orphans()
    require(unrelated.read_text(encoding="ascii") == "untouched", "Recovery touched an unrelated file")
    link = stage / ACTIVE
    link.symlink_to(unrelated)
    try:
        with start(scope, Job(recover_only=True)) as restart:
            finished(scope, restart, "unconfirmed")
        require(link.is_symlink() and unrelated.read_text(encoding="ascii") == "untouched",
                "Recovery followed or removed an unowned link")
    finally:
        link.unlink()
    with start(scope, Job(recover_only=True)) as restart:
        finished(scope, restart, "empty")  # Idempotent restart, without a new Run.
    require(run(scope).get("summary") == SUMMARY, "A new explicit launch after recovery failed")
    print("PASS broker SIGKILL: reuse inhibited, independent restart confirms empty domain and preserves unrelated data; no replay", flush=True)


def exercise_review_release(scope):
    # The controller has approved the original frozen revision. Revoke that
    # revision after its handoff but before the parked wrapper can exec.
    job = Job(review_release=True)
    with start(scope, job) as owner:
        owner.event("ready")
        owner.send(b"R")
        event = owner.reader.read(4)
        if event.get("event") == "running":
            report = finished(scope, owner, "completed")
            require(False, f"Released the fixed guest before a live revision check; summary present: {'summary' in report}")
        require(event.get("event") == "parked", "Missing parked release gate")
        owner.send(b"V")
        result = finished(scope, owner, "rejected", "stale")
        require(result["started"] is False and result["seen"] == 0 and "summary" not in result,
                "A retired revision produced guest output")
    with start(scope, job) as owner:
        owner.event("ready")
        owner.send(b"R")
        owner.event("parked")
        owner.send(b"R")
        owner.event("running")
        require(finished(scope, owner, "completed").get("summary") == SUMMARY, "Fresh release did not produce the summary")
    print("PASS retired revision at the parked release gate: zero guest starts and no output", flush=True)


def verify_system_file(path, expected):
    with opened(path) as fd:
        info = os.fstat(fd)
        require(info.st_uid == 0 and info.st_mode & 0o7777 == 0o755, "Expected a non-setuid system executable")
        require(digest(read_bytes(fd, 4 * 1024**2)) == expected, "System executable does not match its pin")


def delegated_path(path):
    relative = Path("/proc/self/cgroup").read_text(encoding="ascii").strip().partition("0::")[2]
    require(relative.startswith("/"), "cgroup v2 is required")
    current = CGROUP / relative.lstrip("/")
    require(path == path.resolve() and path in current.parents and path != CGROUP,
            "Supply an existing, already delegated cgroup v2 ancestor")
    with opened(path, DIR) as directory:
        require(os.fstat(directory).st_uid == os.geteuid(), "cgroup is not delegated to this account")
        require(CONTROLLERS <= set(read_control(directory, "cgroup.subtree_control").split())
                and read_control(directory, "cgroup.type") == "domain"
                and read_control(directory, "cgroup.procs") == "", "Delegated CPU, memory and PID controllers are required")


@contextmanager
def fixture_scope(root, parent, args):
    scope = Scope(root, parent / root.name, args.launcher_sha256, args.probe_sha256,
                  args.program_sha256)
    stage = root / "stage-v1"
    stage.mkdir(mode=0o700)
    (stage / "work").mkdir(mode=0o700)
    (stage / "lease").touch(mode=0o600, exist_ok=False)
    scope.cgroup.mkdir(mode=0o700)
    ready = False
    try:
        with opened(stage, DIR) as stage_fd, opened(scope.cgroup, DIR) as domain:
            for name, value in LIMITS.items():
                write_control(domain, name, value)
                require(read_control(domain, name) == value, f"Limit {name} did not stick")
            (stage / "scope.json").write_text(json.dumps({
                "version": 1, "stage": identity(stage_fd), "cgroup": identity(domain),
            }), encoding="ascii")
        ready = True
        yield scope
    finally:
        # Remove this suite's cgroup only after verifying scope identity and
        # confirming that no job or lock is still owned by a live supervisor.
        if ready:
            recover(scope)
            with scope.ownership():
                scope.cgroup.rmdir()
        else:
            scope.cgroup.rmdir()  # Limits failed; this new empty cgroup was never used.


def check_namespaces(host_uid):
    require(os.geteuid() == 0 and Path("/proc/self/uid_map").read_text().split() == ["0", str(host_uid), "1"]
            and host_uid != 0, "The fixture needs an unprivileged, single-UID outer namespace")
    require([name for _, name in socket.if_nameindex()] == ["lo"], "Fixture network is not private")


def editor_broker(args):
    check_namespaces(args.host_uid)
    root = args.inside
    require(root is not None and (root / "proof-v1").read_text(encoding="ascii") == args.program_sha256,
            "The disposable editor has no prerequisite proof")
    scope = Scope(root, args.cgroup_parent / root.name, args.launcher_sha256, args.probe_sha256,
                  args.program_sha256)
    close_fds_except({0, 1, 2})
    job = Job(recover_only=True) if args.editor_broker == "restart" else Job(arguments=("detach",))
    serve(scope, job, 0, 1)


def project_hashes(project):
    return {path.relative_to(project): digest(path.read_bytes()) for path in project.rglob("*")
            if path.is_file() and ".godot" not in path.relative_to(project).parts}


def wait_no_job(scope, deadline):
    with opened(scope.cgroup, DIR) as domain:
        marker = scope.root / "stage-v1" / ACTIVE
        while marker.exists() or populated(domain) or tasks(domain) != 0:
            require(time.monotonic() < deadline, "Editor loss left an active fixture job")
            time.sleep(0.005)


def exercise_editor(scope, host_uid, binary, index):
    state = scope.root / f"editor-{index}"
    project = state / "project"
    addon = project / "addons/isolated_runner_owner"
    addon.mkdir(parents=True)
    shutil.copyfile(FIXTURES / "isolated_runner_owner.gd.in", addon / "owner.gd")
    (addon / "plugin.cfg").write_text('[plugin]\nname="Fixed runner owner fixture"\nscript="owner.gd"\n',
                                    encoding="ascii")
    (project / "project.godot").write_text('config_version=5\n[application]\nconfig/name="Fixed runner owner fixture"\n'
                                         '[editor_plugins]\nenabled=PackedStringArray("res://addons/isolated_runner_owner/plugin.cfg")\n',
                                         encoding="ascii")
    env = {**ENVIRONMENT, "GODOT_SILENCE_ROOT_WARNING": "1", "ORCA_DISABLE_ACCOUNT_RESTORE": "1",
           "ORCA_DISABLE_UPDATE_CHECKS": "1", "ORCA_DISABLE_NATIVE_HELPER_DOWNLOADS": "1",
           "ORCA_DISABLE_ANALYTICS": "1"}
    for name in ("HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_RUNTIME_DIR"):
        location = state / name.lower()
        location.mkdir(mode=0o700)
        env[name] = str(location)
    command = [binary, "--headless", "--editor", "--path", str(project), "--max-fps", "60"]
    imported = subprocess.run([*command, "--import"], env=env, text=True,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=15)
    error = failure_reason(imported.returncode, imported.stdout)
    require(not error, f"Disposable editor import: {error}\n{imported.stdout}")
    before = project_hashes(project)
    broker_args = ["-B", str(Path(__file__).resolve()), "--inside", str(scope.root),
                   "--host-uid", str(host_uid), "--cgroup-parent", str(scope.cgroup.parent),
                   "--launcher-sha256", scope.launcher_hash, "--probe-sha256", scope.probe_hash,
                   "--program-sha256", scope.program_hash, "--editor-broker"]
    durations = {}
    for phase in ("exit", "crash", "restart", "unload"):
        signal_path = state / phase
        expected = {"restart": "empty", "unload": "unloaded"}.get(phase, "live")
        child_env = {**env, "ORCA_GA3_OWNER_PHASE": phase, "ORCA_GA3_OWNER_SIGNAL": str(signal_path),
                     "ORCA_GA3_BROKER_ARGS": json.dumps([*broker_args, phase])}
        launch = [*command, "--quit-after", "240"] if phase == "unload" else command
        with subprocess.Popen(launch, env=child_env, text=True, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT) as editor:
            try:
                deadline = time.monotonic() + 10
                while not signal_path.is_file() or signal_path.read_text(encoding="ascii") != expected:
                    require(editor.poll() is None and time.monotonic() < deadline,
                            f"Disposable editor did not reach {phase}")
                    time.sleep(0.01)
                started = time.monotonic()
                if phase == "crash":
                    require(editor.poll() is None, "Disposable editor already exited before SIGKILL")
                    editor.kill()
                wait_no_job(scope, started + 2)
                durations[phase] = round((time.monotonic() - started) * 1000, 2)
                if phase == "unload":
                    require(editor.poll() is None, "Editor died before unload cleanup was observed")
            finally:
                try:
                    output, _ = editor.communicate(timeout=8)
                except subprocess.TimeoutExpired:
                    editor.kill()
                    output, _ = editor.communicate(timeout=2)
                error = failure_reason(0 if phase == "crash" and editor.returncode == -signal.SIGKILL
                                       else editor.returncode, output)
                require(not error, f"Disposable editor {phase}: {error}\n{output}")
            require(editor.returncode == (-signal.SIGKILL if phase == "crash" else 0),
                    f"Unexpected editor exit in {phase}")
        reaped_orphans()
        after = project_hashes(project)
        if phase == "unload":
            # Disabling the test plugin is an intentional project-settings edit.
            before.pop(Path("project.godot"))
            after.pop(Path("project.godot"))
        require(after == before, f"Disposable project changed during {phase}")
    version = subprocess.check_output([binary, "--version"], env=env, text=True, timeout=3).strip()
    print(f"PASS real headless Godot {version}: exit, SIGKILL, restart without replay, and live unload; "
          f"cleanup after signal {durations} ms", flush=True)


def inner(args):
    root = args.inside
    check_namespaces(args.host_uid)
    syscall(LIBC.prctl(36, 1, 0, 0, 0))  # PR_SET_CHILD_SUBREAPER
    # Only a local subnet in the disposable namespace. There is no external route.
    subprocess.run(["/usr/sbin/ip", "link", "set", "lo", "up"], check=True, timeout=3)
    subprocess.run(["/usr/sbin/ip", "addr", "add", "192.0.2.1/32", "dev", "lo"], check=True, timeout=3)
    with fixture_scope(root, args.cgroup_parent, args) as scope:
        preflight(scope)
        if args.preflight_only:
            return
        if args.review_release_only:
            exercise_review_release(scope)
            return
        if args.workflow:
            from isolated_workflow_test import exercise_workflow
            exercise_review_release(scope)
            exercise_workflow(scope, args.godot)
            return
        if args.project_results:
            from isolated_project_results_test import exercise_project_results
            exercise_project_results(scope, args.godot, args.pdf_worker, args.evidence_dir)
            return
        sentinels, original = prepare_sentinels(root)
        require(run(scope).get("summary") == SUMMARY, "Unexpected summary for the selected 24 bytes")
        assert_hashes(original)
        print("PASS first recording control: /inputs/0 (24 bytes) -> /work/summary.json", SUMMARY, flush=True)
        malformed = run(scope, Job(malformed=True), "failed", writes_output=True)
        require(malformed["explained_locally"] and "summary" not in malformed, "Malformed input did not fail locally")
        require(run(scope).get("summary") == SUMMARY, "Fresh explicit Run did not succeed")
        print("PASS malformed input yields a local explanation and a coarse failure; fresh explicit Run succeeds", flush=True)
        exercise_boundaries(scope, sentinels, original)
        exercise_limits(scope)
        exercise_lifetime(scope)
        (root / "proof-v1").write_text(scope.program_hash, encoding="ascii")
        for index, path in enumerate(args.godot):
            exercise_editor(scope, args.host_uid, path, index)
        assert_hashes(original)


def outer(args):
    require(platform.system() == "Linux" and platform.machine() == "x86_64" and os.geteuid() != 0,
            "Run from a Linux x86_64 unprivileged account")
    require(args.preflight_only or args.review_release_only or args.godot, "Supply --godot for the real editor lifetime checks")
    require(all(path.is_absolute() and path.is_file() and os.access(path, os.X_OK) for path in args.godot),
            "Supply absolute paths to existing Godot binaries")
    root = Path(tempfile.mkdtemp(prefix="orca-ga3-", dir=args.temp_parent))
    try:
        (root / "events.orcarec").write_bytes(RECORDING)
        (root / "malformed.orcarec").write_bytes(MALFORMED)
        subprocess.run(["/usr/bin/cc", "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror",
                        "-static", "-pthread", str(FIXTURES / "isolated_recording_job.c"),
                        "-o", str(root / "recording-job")], cwd=root, env=ENVIRONMENT, check=True, timeout=15)
        for path in (root / "recording-job", PROBE):
            headers = subprocess.check_output(["/usr/bin/readelf", "-lW", path], env=ENVIRONMENT, timeout=3)
            require(b"INTERP" not in headers, "The probe and fixture guest must be static")
        verify_system_file(LAUNCHER, args.launcher_sha256)
        verify_system_file(PROBE, args.probe_sha256)
        delegated_path(args.cgroup_parent)
        with opened(root / "recording-job") as fd:
            program_hash = digest(read_bytes(fd, 4 * 1024**2))
        command = ["/usr/bin/unshare", "--user", "--map-root-user", "--mount", "--propagation", "private", "--net"]
        environment = {**ENVIRONMENT, "HOME": str(root), "XDG_CONFIG_HOME": str(root / "config"),
                       "XDG_CACHE_HOME": str(root / "cache"), "XDG_DATA_HOME": str(root / "data")}
        if args.workflow:
            from fixtures.isolated_resources import DEPENDENCY
            outer_path = root / "outer-path"
            outer_path.mkdir()
            marker = root / "outer-utility-ran"
            executable = outer_path / DEPENDENCY
            executable.write_text(f"#!/bin/sh\nprintf synthetic > '{marker}'\n", encoding="ascii")
            executable.chmod(0o700)
            trace = root / "outer-path.trace"
            environment["PATH"] = str(outer_path) + ":" + environment["PATH"]
            command.extend(("/usr/bin/strace", "-fqq", "-e", "trace=%file", "-e", "signal=none",
                            "-P", str(executable), "-o", str(trace)))
        command.extend(("/usr/bin/python3", "-B", str(Path(__file__).resolve()), *sys.argv[1:],
                        "--inside", str(root), "--host-uid", str(os.geteuid()), "--program-sha256", program_hash))
        completed = subprocess.run(command, cwd=root, env=environment,
                                    timeout=250 if args.workflow or args.project_results else 140)
        if args.workflow:
            require(not marker.exists() and trace.read_bytes() == b"", "The fixture looked up or ran the outer utility")
            print("PASS discovery and runtime: zero file lookups or executions of the outer PATH utility", flush=True)
        require(completed.returncode == 0, "Offline fixture did not pass")
    finally:
        if (args.cgroup_parent / root.name).exists():
            print(f"Unconfirmed cleanup; keeping disposable fixture state at {root}", file=sys.stderr)
        else:
            shutil.rmtree(root)
    print("PASS preflight only" if args.preflight_only else "isolated_runner_test: PASS", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cgroup-parent", type=Path, required=True)
    parser.add_argument("--launcher-sha256", required=True)
    parser.add_argument("--probe-sha256", required=True)
    parser.add_argument("--temp-parent", type=Path, default=Path("/tmp/opencode"))
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--preflight-only", action="store_true")
    mode.add_argument("--review-release-only", action="store_true")
    mode.add_argument("--workflow", action="store_true", help="Run the disposable Work executor and Share loop")
    mode.add_argument("--project-results", action="store_true", help="Run the disposable preview, import and evidence workflows")
    parser.add_argument("--pdf-worker", type=Path, help="Existing Linux PDF worker for --project-results")
    parser.add_argument("--evidence-dir", type=Path, help="Existing empty or per-run directory for synthetic request and measurement evidence")
    parser.add_argument("--godot", type=Path, action="append", default=[])
    parser.add_argument("--inside", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("--host-uid", type=int, help=argparse.SUPPRESS)
    parser.add_argument("--program-sha256", help=argparse.SUPPRESS)
    parser.add_argument("--editor-broker", choices=("exit", "crash", "restart", "unload"), help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.project_results and (args.pdf_worker is None or not args.pdf_worker.is_absolute() or not args.pdf_worker.is_file()):
        parser.error("--project-results requires an absolute path to the existing Linux --pdf-worker")
    if args.evidence_dir is not None and (not args.project_results or not args.evidence_dir.is_absolute() or not args.evidence_dir.is_dir()):
        parser.error("--evidence-dir requires --project-results and an existing absolute directory")
    if args.editor_broker:
        editor_broker(args)
    elif args.inside is None:
        outer(args)
    else:
        inner(args)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ProofError, subprocess.SubprocessError) as error:
        sys.exit(f"isolated_runner_test: FAIL: {error}")
