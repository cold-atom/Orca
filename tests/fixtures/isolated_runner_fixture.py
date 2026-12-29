"""Offline Linux x86-64 proof only. No dependency on the plugin or a provider."""

from contextlib import ExitStack, contextmanager
import base64
import ctypes
from dataclasses import dataclass
import errno
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import resource
import select
import selectors
import signal
import stat
import struct
import time
import zlib

from .isolated_resources import MOUNT, PINS, library_matches


RECORDING = bytes.fromhex("4f52434103000c0000000400110000000900150000000300")
MALFORMED = b"FAIL" + RECORDING[4:]
SUMMARY = {"count": 3, "frame": 17, "max_value": 9}
LIMITS = {
    "cpu.max": "100000 100000",
    "cpu.max.burst": "0",
    "memory.max": str(256 * 1024**2),
    "memory.swap.max": "0",
    "memory.oom.group": "1",
    "pids.max": "8",
}
SCRATCH_BYTES = 32 * 1024**2
TAIL_BYTES = 48 * 1024
OUTPUT_BYTES = 1024**2
ARTIFACT_BYTES = 64 * 1024
WALL_SECONDS = 10
REAP_SECONDS = 2
REVIEW_RELEASE_SECONDS = 2
DISPLAY_LOG_BYTES = 2048
SCRIPT_TOOLS = ("awk", "od", "sh", "sleep")
PREVIEW_TOOLS = (*SCRIPT_TOOLS, "dd")
PREVIEW_BYTES = 1024
MAX_INPUT_BYTES = 128 * 1024**2
LAUNCHER = Path("/usr/bin/bwrap")
PROBE = Path("/usr/bin/busybox")
ACTIVE = "active-v1"
DIR = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
READ = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
LIBC = ctypes.CDLL(None, use_errno=True)


class ProofError(RuntimeError):
    pass


class LeaseBusy(ProofError):
    pass


def require(condition, message):
    if not condition:
        raise ProofError(message)


def syscall(result):
    if result < 0:
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error))


@contextmanager
def opened(path, flags=READ, mode=0o600, *, dir_fd=None):
    fd = os.open(path, flags, mode, dir_fd=dir_fd)
    try:
        yield fd
    finally:
        os.close(fd)


def regular(fd, maximum):
    info = os.fstat(fd)
    require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and info.st_size <= maximum,
            "Expected a bounded, single-link regular file")
    return info


def read_bytes(fd, maximum):
    info = regular(fd, maximum)
    data = os.pread(fd, maximum + 1, 0)
    require(len(data) == info.st_size, "File changed while being read")
    return data


def digest(data):
    return hashlib.sha256(data).hexdigest()


def pinned_system_file(fd, expected):
    info = regular(fd, 4 * 1024**2)
    require(info.st_uid == 65534 and stat.S_IMODE(info.st_mode) == 0o755,
            "System executable is not an unprivileged, host-root-owned 0755 file")
    require(digest(read_bytes(fd, 4 * 1024**2)) == expected, "Pinned system executable differs")


def sealed(data, mode):
    fd = os.memfd_create("orca-ga3", os.MFD_CLOEXEC | os.MFD_ALLOW_SEALING)
    try:
        require(os.write(fd, data) == len(data), "Could not copy exact fixture bytes")
        os.lseek(fd, 0, os.SEEK_SET)
        os.fchmod(fd, mode)
        seals = fcntl.F_SEAL_WRITE | fcntl.F_SEAL_GROW | fcntl.F_SEAL_SHRINK | fcntl.F_SEAL_SEAL
        fcntl.fcntl(fd, fcntl.F_ADD_SEALS, seals)
        require(fcntl.fcntl(fd, fcntl.F_GET_SEALS) == seals, "Fixture bytes are not sealed")
        return fd
    except BaseException:
        os.close(fd)
        raise


def seccomp_filter(mute_write=False, script=False):
    # Classic BPF over seccomp_data on Linux x86-64 (audit arch and syscall ABI).
    load, equal, above, bits, ret = 0x20, 0x15, 0x35, 0x45, 0x06
    allow, kill, deny = 0x7fff0000, 0x80000000, 0x00050000
    # The fixed static fixture and pinned BusyBox. A reviewed scratch script
    # needs ordinary pipes, descriptor duplication and vfork for its applets.
    calls = (
        0, 1, 3, 4, 5, 6, 8, 9, 10, 11, 12,       # IO, stat, memory
        13, 14, 15, 17, 19, 20, 21, 24, 25, 28,   # signals, vector IO, memory
        34, 35, 39, 59, 60, 61, 63, 72, 76, 77,   # sleep, bootstrap exec, reaper, files
        79, 80, 83, 84, 86, 87, 88, 89,             # virtual paths
        96, 97, 102, 104, 107, 108, 112, 125, 137, 138,  # IDs, setsid, capget, statfs
        158, 186, 202, 217, 218, 228, 230, 231,     # libc startup, threads, time
        257, 258, 262, 263, 265, 266, 267,          # directory-relative IO
        269, 273, 302, 318, 334,                    # libc startup
    )
    if script:
        calls += (22, 32, 33, 58, 292, 293)
    rules = [
        (load, 0, 0, 4), (equal, 1, 0, 0xc000003e), (ret, 0, 0, kill),
        (load, 0, 0, 0), (above, 0, 1, 0x40000000), (ret, 0, 0, kill),
        # glibc falls back to clone with inspectable flags.
        (equal, 0, 1, 435), (ret, 0, 0, deny | errno.ENOSYS),
        (equal, 0, 4, 56), (load, 0, 0, 16), (bits, 0, 1, 0x7e80b080),
        (ret, 0, 0, deny | errno.EPERM), (ret, 0, 0, allow),
        # The only prctl permitted is PR_GET_NO_NEW_PRIVS.
        (equal, 0, 4, 157), (load, 0, 0, 16), (equal, 0, 1, 39),
        (ret, 0, 0, allow), (ret, 0, 0, deny | errno.EPERM),
        # mknodat is used solely to test refusal of a FIFO result.
        (equal, 0, 5, 259), (load, 0, 0, 32), (0x54, 0, 0, 0o170000),
        (equal, 0, 1, 0o010000), (ret, 0, 0, allow), (ret, 0, 0, deny | errno.EPERM),
    ]
    for number in calls:
        if not mute_write or number not in (1, 20):
            rules.extend(((equal, 0, 1, number), (ret, 0, 0, allow)))
    rules.append((ret, 0, 0, deny | errno.EPERM))
    return b"".join(struct.pack("=HBBI", *rule) for rule in rules)


def read_control(directory, name):
    with opened(name, dir_fd=directory) as fd:
        return os.read(fd, 4096).decode("ascii").strip()


def write_control(directory, name, value):
    with opened(name, os.O_WRONLY | os.O_NOFOLLOW, dir_fd=directory) as fd:
        data = value.encode("ascii")
        require(os.write(fd, data) == len(data), f"Short write to {name}")


def counters(domain, name):
    return {key: int(value) for key, value in
            (line.split() for line in read_control(domain, name).splitlines())}


def populated(domain):
    return counters(domain, "cgroup.events")["populated"] == 1


def tasks(domain):
    return int(read_control(domain, "pids.current"))


def identity(fd):
    info = os.fstat(fd)
    return [info.st_dev, info.st_ino]


@dataclass(frozen=True)
class Scope:
    root: Path
    cgroup: Path
    launcher_hash: str
    probe_hash: str
    program_hash: str

    @contextmanager
    def ownership(self):
        # The caller supplies its uniquely created suite root/cgroup, never a PID
        # or an arbitrary scratch path from a job or a persisted conversation.
        with opened(self.root / "stage-v1", DIR) as stage, \
                opened(self.cgroup.parent, DIR) as parent, \
                opened(self.cgroup.name, DIR, dir_fd=parent) as domain, \
                opened("lease", dir_fd=stage) as lock:
            info = regular(lock, 0)
            require(info.st_uid == os.geteuid(), "Unowned fixture lease")
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError as error:
                raise LeaseBusy("The fixture already has an owner") from error
            with opened("scope.json", dir_fd=stage) as marker:
                expected = {"version": 1, "stage": identity(stage), "cgroup": identity(domain)}
                require(json.loads(read_bytes(marker, 256)) == expected, "Fixture ownership changed")
            yield stage, domain


def active_marker(stage):
    try:
        info = os.stat(ACTIVE, dir_fd=stage, follow_symlinks=False)
    except FileNotFoundError:
        return None
    require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and
            info.st_uid == os.geteuid() and info.st_size == 0, "Unowned active marker")
    return info.st_ino


def retire_active(stage, inode):
    require(active_marker(stage) == inode, "Active marker was replaced")
    os.unlink(ACTIVE, dir_fd=stage)


def kill_and_confirm(domain, wrapper=None):
    started = time.monotonic()
    write_control(domain, "cgroup.kill", "1")
    wait_status = None
    while True:
        while True:
            try:
                child, status = os.waitpid(-1, os.WNOHANG)
            except ChildProcessError:
                break
            if child == 0:
                break
            if child == wrapper:
                wait_status = status
        if not populated(domain) and tasks(domain) == 0 and (wrapper is None or wait_status is not None):
            return wait_status, round((time.monotonic() - started) * 1000, 2)
        require(time.monotonic() - started < REAP_SECONDS, "Owned domain could not be reaped")
        time.sleep(0.005)


def recover(scope):
    with scope.ownership() as (stage, domain):
        marker = active_marker(stage)
        if marker is None:
            require(not populated(domain) and tasks(domain) == 0, "Unrecorded cgroup tasks")
            return {"status": "empty"}
        _, elapsed = kill_and_confirm(domain)
        retire_active(stage, marker)
        return {"status": "recovered", "cleanup_ms": elapsed}


@dataclass(frozen=True)
class FrozenInput:
    fd: int
    sha256: str
    size: int = len(RECORDING)

    def matches(self):
        info = os.fstat(self.fd)
        if (not stat.S_ISREG(info.st_mode) or info.st_nlink != 0 or stat.S_IMODE(info.st_mode) != 0o400
                or not 0 < self.size == info.st_size <= MAX_INPUT_BYTES
                or fcntl.fcntl(self.fd, fcntl.F_GETFL) & os.O_ACCMODE != os.O_RDONLY):
            return False
        hasher = hashlib.sha256()
        for offset in range(0, self.size, 1024**2):
            length = min(1024**2, self.size - offset)
            block = os.pread(self.fd, length, offset)
            if len(block) != length:
                return False
            hasher.update(block)
        final = os.fstat(self.fd)
        return (hasher.hexdigest() == self.sha256 and final.st_size == info.st_size
                and final.st_ctime_ns == info.st_ctime_ns and final.st_mtime_ns == info.st_mtime_ns)


@dataclass(frozen=True)
class Job:
    # Constructed by the standalone tests or the disposable editor fixture.
    arguments: tuple[str, ...] = ()
    malformed: bool = False
    probe: str = ""
    missing_launcher: bool = False
    wrong_launcher: bool = False
    missing_program: bool = False
    wrong_program: bool = False
    recover_only: bool = False
    review_release: bool = False
    frozen_input: FrozenInput | None = None
    script: bytes | None = None
    library: bytes | None = None
    output_kind: str = "json"


def make_scratch(path):
    # Split mount lifetime from the editor and other jobs. Mount propagation was
    # already made private by the outer rootless fixture.
    syscall(LIBC.unshare(0x00020000))  # CLONE_NEWNS
    flags = os.ST_NOSUID | os.ST_NODEV | os.ST_NOEXEC
    syscall(LIBC.mount(b"tmpfs", os.fsencode(path), b"tmpfs", flags,
                        b"size=32m,nr_inodes=128,mode=0700"))


def check_scratch(fd):
    flags = os.ST_NOSUID | os.ST_NODEV | os.ST_NOEXEC
    info = os.fstatvfs(fd)
    require(info.f_blocks * info.f_frsize == SCRATCH_BYTES and info.f_files == 128 and
            info.f_flag & flags == flags, "Could not prove the scratch quota and mount flags")


def sandbox_args(program, snapshot, scratch, filter_fd, info_fd, job, script_fd, library_fd):
    executable = "/fixture/busybox" if job.probe or script_fd is not None else "/fixture/job"
    probe_args = {"sleep": ("sleep", "15"), "uid": ("id", "-u"),
                  "list": ("ls", "-1A", "/"), "muted": ("ls", "-1A", "/"),
                    "tools": ("--list",), "preview-tools": ("--list",), "version": ()}
    arguments = probe_args[job.probe] if job.probe else job.arguments
    command = [str(LAUNCHER), "--unshare-user", "--unshare-pid", "--unshare-net",
               "--unshare-ipc", "--unshare-uts", "--unshare-cgroup",
               "--disable-userns", "--assert-userns-disabled",
               "--uid", "65534", "--gid", "65534", "--cap-drop", "ALL",
               "--die-with-parent", "--new-session", "--clearenv",
               "--perms", "0500", "--ro-bind-data", str(program), executable,
               "--perms", "0400", "--ro-bind-data", str(snapshot), "/inputs/0"]
    if script_fd is not None:
        command.extend(("--perms", "0400", "--ro-bind-data", str(script_fd), "/fixture/program"))
        arguments = ("sh", "-e", "/fixture/program", *arguments)
    if library_fd is not None:
        command.extend(("--perms", "0400", "--ro-bind-data", str(library_fd), MOUNT))
    return [*command, "--bind-fd", str(scratch), "/work", "--remount-ro", "/",
            "--chdir", "/work", "--seccomp", str(filter_fd), "--info-fd", str(info_fd),
            "--", executable, *arguments]


def close_fds_except(kept):
    for name in os.listdir("/proc/self/fd"):
        fd = int(name)
        if fd not in kept:
            try:
                os.close(fd)
            except OSError as error:
                if error.errno != errno.EBADF:
                    raise


def start_parked(launcher, program, snapshot, scratch, filter_fd, stdin, stdout, info, job, script_fd, library_fd):
    gate_read, gate_write = os.pipe()
    try:
        pid = os.fork()
    except OSError:
        os.close(gate_read)
        os.close(gate_write)
        raise
    if pid == 0:
        try:
            os.close(gate_write)
            if os.read(gate_read, 1) != b"R":
                os._exit(125)
            os.dup2(stdin, 0)
            os.dup2(stdout, 1)
            os.dup2(stdout, 2)
            passed = {program, snapshot, scratch, filter_fd, info}
            if script_fd is not None:
                passed.add(script_fd)
            if library_fd is not None:
                passed.add(library_fd)
            close_fds_except(passed | {0, 1, 2, launcher})
            for fd in passed:
                os.set_inheritable(fd, True)
            signal.signal(signal.SIGPIPE, signal.SIG_DFL)
            resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
            resource.setrlimit(resource.RLIMIT_NOFILE, (256, 256))
            syscall(LIBC.prctl(38, 1, 0, 0, 0))  # PR_SET_NO_NEW_PRIVS
            os.execve(launcher, sandbox_args(program, snapshot, scratch, filter_fd, info, job, script_fd, library_fd), {})
        except BaseException:
            os._exit(125)
    os.close(gate_read)
    return pid, gate_write


def append_tail(tail, chunk):
    tail.extend(chunk)
    if len(tail) > TAIL_BYTES:
        del tail[:-TAIL_BYTES]


def collect(process, owner, output, stop_at, domain, emit, started):
    tail = bytearray()
    total = 0
    with selectors.DefaultSelector() as selector:
        selector.register(owner, selectors.EVENT_READ)
        selector.register(output, selectors.EVENT_READ)
        status = None
        while True:
            elapsed = time.monotonic() - started
            if elapsed >= WALL_SECONDS:
                return "limited", "wall", total, tail, status, elapsed
            events = selector.select(min(0.02, WALL_SECONDS - elapsed) if status is None else 0)
            if any(key.fd == owner for key, _ in events):
                return "cancelled", "owner", total, tail, status, elapsed
            if any(key.fd == output for key, _ in events):
                chunk = os.read(output, min(4096, stop_at - total))
                if chunk:
                    if total == 0:
                        emit({"event": "output", "tasks": tasks(domain)})
                    total += len(chunk)
                    append_tail(tail, chunk)
                    if total == stop_at:
                        return "limited", "output", total, tail, status, elapsed
                    continue
                selector.unregister(output)
            if status is None:
                child, current = os.waitpid(process, os.WNOHANG)
                if child:
                    status = current
                    continue  # Check for output buffered just before exit.
            if status is not None:
                return "completed" if status == 0 else "failed", "", total, tail, status, elapsed


def unique_object(items):
    result = dict(items)
    require(len(result) == len(items), "Duplicate JSON key")
    return result


def artifact_bytes(directory, name, limit):
    info = os.stat(name, dir_fd=directory, follow_symlinks=False)
    require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1, "Expected a plain artifact file")
    with opened(name, dir_fd=directory) as fd:
        require(identity(fd) == [info.st_dev, info.st_ino], "Artifact changed before open")
        return read_bytes(fd, limit)


def artifact(directory, kind="json"):
    names = {"summary.json", "preview.png"} if kind == "png" else {"summary.json"}
    with os.scandir(directory) as entries:
        require(all(entry.name in names for entry in entries), "Undeclared scratch contents")
    data = artifact_bytes(directory, "summary.json", 1024 if kind == "png" else ARTIFACT_BYTES)
    result = json.loads(data.decode("utf-8"), object_pairs_hook=unique_object)
    if kind == "png":
        summary = preview_summary(result)
        png = artifact_bytes(directory, "preview.png", PREVIEW_BYTES)
        validate_preview_png(png)
        return {"summary": summary, "preview_png": base64.b64encode(png).decode("ascii"), "preview_sha256": digest(png)}
    require(isinstance(result, dict) and result.keys() == SUMMARY.keys(),
             "Unexpected summary fields")
    for key, maximum in (("count", 65535), ("frame", 2**32 - 1), ("max_value", 65535)):
        require(type(result[key]) is int and 0 <= result[key] <= maximum, "Invalid summary value")
    return {"summary": result}


def preview_summary(result):
    require(isinstance(result, dict), "Expected a preview coverage record")
    width, height = result.get("source_width"), result.get("source_height")
    require(type(width) is int and type(height) is int and 1 <= width <= 8192 and 1 <= height <= 8192, "Invalid source size")
    fields = {"kind", "source_width", "source_height"}
    match result.get("kind"):
        case "frames":
            requested, actual = result.get("requested_ms"), result.get("actual_us")
            require(result.keys() == fields | {"requested_ms", "actual_us"} and isinstance(requested, list)
                    and isinstance(actual, list) and len(requested) == len(actual) in (1, 2), "Invalid frame coverage")
            for request, timestamp in zip(requested, actual):
                require(type(request) is int and type(timestamp) is int and
                        0 <= timestamp <= request * 1000 <= 3_600_000_000, "Invalid frame time")
            require(requested == sorted(set(requested)) and actual == sorted(actual), "Unordered frame coverage")
        case "layers":
            require(result.keys() == fields | {"layers"} and type(result["layers"]) is int
                    and 1 <= result["layers"] <= 32, "Invalid layer coverage")
        case "grid":
            require(result.keys() == fields, "Invalid grid coverage")
        case _:
            raise ProofError("Unexpected preview coverage")
    return result


def validate_preview_png(png):
    require(57 < len(png) <= PREVIEW_BYTES and png[:8] == b"\x89PNG\r\n\x1a\n", "Invalid PNG signature or size")
    width, height = struct.unpack_from(">II", png, 16)
    require(1 <= width <= 16 and 1 <= height <= 16 and png[24:29] == b"\x08\x02\x00\x00\x00",
            "Expected a bounded, non-interlaced RGB PNG")
    pos = 8
    stream = b""
    for expected in (b"IHDR", b"IDAT", b"IEND"):
        require(pos + 12 <= len(png), "Incomplete PNG chunk")
        length, kind = struct.unpack_from(">I4s", png, pos)
        end = pos + 8 + length
        require(kind == expected and end + 4 <= len(png) and
                (length == 13 if kind == b"IHDR" else length > 0 if kind == b"IDAT" else length == 0),
                "Unexpected PNG chunk")
        require(zlib.crc32(png[pos + 4:end]) == struct.unpack_from(">I", png, end)[0], "Invalid PNG checksum")
        if kind == b"IDAT":
            stream = png[pos + 8:end]
        pos = end + 4
    require(pos == len(png), "Trailing PNG contents")
    stride = width * 3 + 1
    inflater = zlib.decompressobj()
    try:
        pixels = inflater.decompress(stream, height * stride + 1)
    except zlib.error as error:
        raise ProofError("Malformed PNG image data") from error
    require(len(pixels) == height * stride and inflater.eof and not inflater.unused_data and not inflater.unconsumed_tail
            and all(pixels[pos] <= 4 for pos in range(0, len(pixels), stride)), "Invalid bounded PNG payload")


def deltas(domain, before):
    metrics = {}
    for file, keys in (("cpu.stat", ("usage_usec", "nr_throttled")),
                       ("memory.events", ("oom_kill",)), ("pids.events", ("max",))):
        current = counters(domain, file)
        for key in keys:
            metrics["pids_blocked" if file == "pids.events" else key] = current[key] - before[file][key]
    return metrics


def run_approved(owner, emit, domain, launcher, program, snapshot, scratch, filter_fd, job, script_fd, library_fd):
    with ExitStack() as resources:
        stdin, unused = os.pipe()
        os.close(unused)  # Guest gets an empty pipe, never the ownership channel.
        output, writer = os.pipe()
        info, info_writer = os.pipe()
        for fd in (stdin, output, info):
            resources.callback(os.close, fd)
        pipe_bytes = fcntl.fcntl(writer, fcntl.F_SETPIPE_SZ, 4096)
        require(pipe_bytes == 4096, "Could not bound the output pipe")
        before = {name: counters(domain, name) for name in ("cpu.stat", "memory.events", "pids.events")}
        try:
            process, gate = start_parked(launcher, program, snapshot, scratch, filter_fd,
                                         stdin, writer, info_writer, job, script_fd, library_fd)
        finally:
            os.close(writer)
            os.close(info_writer)
        status = None
        try:
            try:
                write_control(domain, "cgroup.procs", str(process))
                require(read_control(domain, "cgroup.procs") == str(process) and populated(domain),
                        "Wrapper was not parked in the owned cgroup")
                # Stop, revocation, or EOF can arrive while the child is parked.
                stale = False
                with selectors.DefaultSelector() as selector:
                    selector.register(owner, selectors.EVENT_READ)
                    if job.review_release:
                        emit({"event": "parked"})
                        decision = os.read(owner, 1) if selector.select(REVIEW_RELEASE_SECONDS) else b""
                        stale = decision == b"V"
                        release = decision == b"R" and not selector.select(0)
                    else:
                        release = not selector.select(0)
                if release and job.frozen_input is not None and not job.frozen_input.matches():
                    stale, release = True, False
                if release and select.select([owner], [], [], 0)[0]:
                    release = False
                if release:
                    started = time.monotonic()
                    os.write(gate, b"R")
                    emit({"event": "running"})
            finally:
                os.close(gate)
            if release:
                if job.probe == "sleep":
                    require(select.select([info], [], [], REAP_SECONDS)[0], "Missing launcher namespace report")
                    emit({"event": "sandbox"})
                # Include all bytes the kernel can still accept before cgroup kill.
                outcome, reason, total, tail, status, elapsed = collect(
                    process, owner, output, OUTPUT_BYTES - pipe_bytes, domain, emit, started)
            else:
                outcome, reason = ("rejected", "stale") if stale else ("cancelled", "owner")
                total, tail, elapsed = 0, b"", 0
        finally:
            _, cleanup = kill_and_confirm(domain, process if status is None else None)
        if reason == "output":
            chunk = os.read(output, pipe_bytes)
            total += len(chunk)
            append_tail(tail, chunk)
        report = {"status": outcome, "reason": reason, "seen": total, "retained": len(tail),
                  "elapsed_ms": round(elapsed * 1000, 2), "cleanup_ms": cleanup,
                  **deltas(domain, before)}
        if report["oom_kill"]:
            report.update(status="limited", reason="memory")
        if job.probe:
            os.set_blocking(info, False)
            report["namespaces"] = json.loads(os.read(info, 4096) or b"{}")
            report["root_exact"] = tail == b"fixture\ninputs\nwork\n"
            report["uid_mapped"] = tail == b"65534\n"
            if job.probe in ("tools", "preview-tools"):
                manifest = PREVIEW_TOOLS if job.probe == "preview-tools" else SCRIPT_TOOLS
                report["tools"] = [tool for tool in manifest if tool.encode("ascii") in tail.splitlines()]
            if job.probe == "version":
                version = re.match(rb"BusyBox v([0-9]+\.[0-9]+\.[0-9]+) ", tail)
                report["version"] = version[1].decode("ascii") if version else ""
        elif job.malformed:
            report["explained_locally"] = tail == b"Malformed recording.\n"
        elif report["status"] == "completed":
            try:
                report.update(artifact(scratch, job.output_kind))
            except (ValueError, OSError, ProofError, RecursionError):
                report.update(status="rejected", reason="artifact")
        if job.output_kind == "png":
            report["memory_peak_bytes"] = int(read_control(domain, "memory.peak"))
        if job.review_release:
            report["started"] = release
            report["exit_code"] = os.waitstatus_to_exitcode(status) if status is not None else None
            # Keep raw diagnostics on the local editor pipe. A smaller visible
            # tail than the supervisor's buffer keeps each frame under 8 KiB.
            tail_limit = 512 if job.output_kind == "png" else DISPLAY_LOG_BYTES
            report["log_tail"] = base64.b64encode(bytes(tail[-tail_limit:])).decode("ascii")
        return report


def broker(scope, job, owner, emit):
    try:
        if job.recover_only:
            return recover(scope)
        # The launcher can leave reparented zombies when its namespace is
        # killed. Reap them within this dedicated supervisor before reusing the leaf.
        syscall(LIBC.prctl(36, 1, 0, 0, 0))  # PR_SET_CHILD_SUBREAPER
        with scope.ownership() as (stage, domain), ExitStack() as resources:
            if active_marker(stage) is not None or populated(domain) or tasks(domain) != 0:
                return {"status": "unconfirmed"}
            require(all(read_control(domain, key) == value for key, value in LIMITS.items()),
                    "Required cgroup limits are absent")
            try:
                launcher_path = scope.root / "absent-bwrap" if job.missing_launcher else LAUNCHER
                launcher = resources.enter_context(opened(launcher_path))
                pinned_system_file(launcher, "0" * 64 if job.wrong_launcher else scope.launcher_hash)
                if job.probe or job.script is not None:
                    executable = resources.enter_context(opened(PROBE))
                    pinned_system_file(executable, scope.probe_hash)
                else:
                    name = "absent-job" if job.missing_program else "recording-job"
                    with opened(scope.root / name) as fd:
                        image = read_bytes(fd, 4 * 1024**2)
                    require(digest(image) == ("0" * 64 if job.wrong_program else scope.program_hash),
                            "Pinned fixture program differs")
                    executable = sealed(image, 0o500)
                    resources.callback(os.close, executable)
                if job.frozen_input is not None:
                    require(job.review_release and job.frozen_input.matches(), "Invalid frozen descriptor")
                    snapshot = job.frozen_input.fd
                    # Bubblewrap consumes its data fd. Give each attempt an
                    # independent read offset without reopening the source path.
                    snapshot = resources.enter_context(opened(f"/proc/self/fd/{snapshot}", os.O_RDONLY | os.O_CLOEXEC))
                    require(identity(snapshot) == identity(job.frozen_input.fd), "Frozen descriptor changed")
                else:
                    record = MALFORMED if job.malformed else RECORDING
                    with opened(scope.root / ("malformed.orcarec" if job.malformed else "events.orcarec")) as fd:
                        selected = read_bytes(fd, len(RECORDING))
                    require(selected == record, "Selected revision differs")
                    snapshot = sealed(selected, 0o400)
                    resources.callback(os.close, snapshot)
                script_fd = None
                if job.script is not None:
                    require(job.frozen_input is not None and 1 <= len(job.script) <= 8192 and b"\0" not in job.script,
                            "Script does not have a reviewed input and bounded text")
                    script_fd = sealed(job.script, 0o400)
                    resources.callback(os.close, script_fd)
                library_fd = None
                if job.library is not None:
                    require(script_fd is not None and library_matches(job.library, PINS), "Unverified fixture dependency")
                    library_fd = sealed(job.library, 0o400)
                    resources.callback(os.close, library_fd)
                policy = sealed(seccomp_filter(job.probe == "muted", script_fd is not None), 0o400)
                resources.callback(os.close, policy)
            except (OSError, ProofError):
                return {"status": "rejected", "reason": "identity"}
            make_scratch(scope.root / "stage-v1" / "work")
            # A directory fd opened before unshare still traverses the old
            # mount tree. Re-anchor inside this namespace before opening work.
            mounted_stage = resources.enter_context(opened(scope.root / "stage-v1", DIR))
            require(identity(mounted_stage) == identity(stage), "Scratch staging root changed")
            scratch = resources.enter_context(opened("work", DIR, dir_fd=mounted_stage))
            check_scratch(scratch)
            emit({"event": "ready"})
            with selectors.DefaultSelector() as selector:
                selector.register(owner, selectors.EVENT_READ)
                if not selector.select(WALL_SECONDS) or os.read(owner, 1) != b"R":
                    return {"status": "cancelled"}
            with opened(ACTIVE, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, dir_fd=stage) as fd:
                marker = os.fstat(fd).st_ino
            report = run_approved(owner, emit, domain, launcher, executable, snapshot, scratch, policy, job, script_fd, library_fd)
            retire_active(stage, marker)
            return report
    except LeaseBusy:
        return {"status": "busy"}
