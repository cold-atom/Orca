"""Linux broker for selected Orca references and opt-in isolated inspections.

The private editor pipe carries selections and reviewed operations. Snapshots
have no directory entry. Only a confined job receives a read-only input.
"""

import ctypes
import errno
import fcntl
import hashlib
import json
import os
import re
import select
import signal
import stat
import struct
import sys
import time
import types
from contextlib import contextmanager


MIB = 1024 * 1024
MAX_FILE = 128 * MIB
MAX_HELD_BYTES = 320 * MIB
MAX_HELD_FILES = 48
MAX_BATCH = 24
MAX_COMMAND = 256 * 1024
TTL = 15 * 60
PATH_FLAGS = os.O_PATH | os.O_NOFOLLOW | os.O_CLOEXEC
LOCAL_FILESYSTEMS = {"ext4", "xfs", "btrfs", "tmpfs"}
WATCH_CHANGES = 0x2 | 0x4 | 0x8 | 0x400 | 0x800  # modify, attrib, close-write, delete/move self
WATCH_OVERFLOW = 0x4000
WATCH_IGNORED = 0x8000
WATCH_EVENT = struct.Struct("=iIII")
WATCH_READ_LIMIT = 256 * WATCH_EVENT.size
LIBC = ctypes.CDLL(None, use_errno=True)
LEASE_BROKEN = False
RUNTIME_PIN = "f9a9e94380b37508b141e3bc19da5c007953b74d087b9cd6a7125822272ef82b"
RESULTS_PIN = "db9ba5d9b016a3dd26b805b0e3355fe31e494096567e37f23edb435de49c3eb5"
RESOURCES_PIN = "634c14f9047102ca62230354bb890a1d7a985c57806d515e433d01ac5d7bdf78"
BRIDGE_PIN = "49b774338e876f4ebe90bc87dcf9f216ca6e0e5b41affcc60b468fbb8f1764a6"


class Refused(Exception):
    pass


def revision(fd):
    info = os.fstat(fd)
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
        raise Refused("file")
    return (info.st_dev, info.st_ino, info.st_size, info.st_ctime_ns, info.st_mtime_ns)


def directory_id(fd):
    info = os.fstat(fd)
    return info.st_dev, info.st_ino


def fd_path(fd):
    return f"/proc/self/fd/{fd}"


def mount_id(fd):
    with open(f"/proc/self/fdinfo/{fd}", encoding="ascii") as info:
        for line in info:
            if line.startswith("mnt_id:"):
                return line.split()[1]
    raise Refused("unavailable")


def check_local_mount(fd):
    identity = mount_id(fd)
    # No nested-volume aliases. In particular, an external bind mount of a
    # protected project subdirectory must not bypass project ancestry checks.
    # The selected mount may appear before unrelated mounts fill our scan
    # budget. Never depend on the size of rows after an exact matching ID.
    expected_id = identity.encode("ascii")
    remaining = 256 * 1024
    with open("/proc/self/mountinfo", "rb") as mounts:
        while remaining > 0:
            line = mounts.readline(remaining + 1)
            remaining -= len(line)
            if not line or remaining < 0:
                break
            front, _, back = line.partition(b" - ")
            fields = front.split()
            if len(fields) >= 6 and fields[0] == expected_id:
                fs = back.split(maxsplit=1)
                if fields[3] == b"/" and fs and fs[0].decode("ascii") in LOCAL_FILESYSTEMS:
                    return
                break
    raise Refused("unavailable")


@contextmanager
def anchored(path, directory=False, project_id=None, check_mount=True):
    if not isinstance(path, str) or not path.startswith("/") or len(os.fsencode(path)) > 4095:
        raise Refused("file")
    parts = path[1:].split("/")
    if any(part in ("", ".", "..") for part in parts) or len(parts) > 64:
        raise Refused("file")
    fd = os.open("/", PATH_FLAGS | os.O_DIRECTORY)
    try:
        inside_project = directory_id(fd) == project_id
        for part in parts[:-1]:
            child = os.open(part, PATH_FLAGS | os.O_DIRECTORY, dir_fd=fd)
            try:
                if inside_project and mount_id(child) != mount_id(fd):
                    raise Refused("file")
            finally:
                os.close(fd)
                fd = child
            inside_project |= directory_id(fd) == project_id
        child = os.open(parts[-1], PATH_FLAGS | (os.O_DIRECTORY if directory else 0), dir_fd=fd)
        try:
            if directory:
                inside_project |= directory_id(child) == project_id
            elif inside_project and mount_id(child) != mount_id(fd):
                raise Refused("file")
            if check_mount:
                check_local_mount(child)
            yield child, inside_project
        finally:
            os.close(child)
    finally:
        os.close(fd)


def lease_break(_signum, _frame):
    global LEASE_BROKEN
    LEASE_BROKEN = True


@contextmanager
def read_lease(anchor):
    # Reopen only our O_PATH descriptor, never a user-controlled path. A read
    # lease requires no live writer or writable mapping. Release immediately on
    # a break; the source remains user-owned.
    global LEASE_BROKEN
    try:
        fd = os.open(fd_path(anchor), os.O_RDONLY | os.O_CLOEXEC | os.O_NONBLOCK | os.O_NOATIME)
    except PermissionError:
        raise Refused("unavailable") from None
    try:
        LEASE_BROKEN = False
        try:
            fcntl.fcntl(fd, fcntl.F_SETLEASE, fcntl.F_RDLCK)
        except OSError as err:
            if err.errno in (errno.EACCES, errno.EAGAIN):
                raise Refused("busy") from None
            if err.errno in (errno.EINVAL, errno.ENOLCK, errno.EOPNOTSUPP):
                raise Refused("unavailable") from None
            raise
        yield fd
    finally:
        os.close(fd)


def lease_valid(fd):
    return not LEASE_BROKEN and fcntl.fcntl(fd, fcntl.F_GETLEASE) == fcntl.F_RDLCK


class SourceWatch:
    def __init__(self, descriptor, inode):
        self.descriptor = descriptor
        self.inode = inode
        self.references = 0
        self.generation = 0


class SourceWatches:
    """One nonblocking inotify queue for the broker's anchored regular files."""

    def __init__(self):
        self.fd = -1
        self.by_inode = {}
        self.by_descriptor = {}

    def retain(self, anchor, inode):
        # Drain the IN_IGNORED from any explicit removal before the kernel can
        # reuse its descriptor, and settle earlier changes before reselection.
        self.drain()
        watch = self.by_inode.get(inode)
        if watch is None:
            if self.fd < 0:
                self.fd = LIBC.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
                if self.fd < 0:
                    raise Refused("unavailable")
            descriptor = LIBC.inotify_add_watch(self.fd, fd_path(anchor).encode("ascii"), WATCH_CHANGES)
            if descriptor < 0:
                if not self.by_descriptor:
                    self.close()
                raise Refused("unavailable")
            previous = self.by_descriptor.get(descriptor)
            if previous is not None:
                # An implicit removal raced the drain and add. The same
                # number now names another inode; reject the ambiguous watch.
                self.remove(previous)
                raise Refused("changed")
            watch = SourceWatch(descriptor, inode)
            self.by_inode[inode] = self.by_descriptor[descriptor] = watch
        watch.references += 1
        return watch

    def current(self, watch, generation):
        self.drain()
        return self.by_descriptor.get(watch.descriptor) is watch and watch.generation == generation

    def release(self, watch):
        watch.references -= 1
        # An old selection must never remove a reused descriptor.
        if watch.references == 0 and self.by_descriptor.get(watch.descriptor) is watch:
            self.remove(watch)

    def forget(self, watch):
        del self.by_inode[watch.inode]
        del self.by_descriptor[watch.descriptor]

    def remove(self, watch):
        self.forget(watch)
        if not self.by_descriptor:
            self.close()
        elif LIBC.inotify_rm_watch(self.fd, watch.descriptor) < 0 and ctypes.get_errno() != errno.EINVAL:
            self.close()

    def drain(self):
        if self.fd < 0:
            return
        try:
            events = os.read(self.fd, WATCH_READ_LIMIT)
        except BlockingIOError:
            return
        except OSError:
            self.close()
            return
        # Only inode events have been registered, so every record is fixed
        # size. A full read may hide changes beyond the bounded scan.
        if not events or len(events) == WATCH_READ_LIMIT or len(events) % WATCH_EVENT.size:
            self.close()
            return
        for descriptor, mask, _, name_length in WATCH_EVENT.iter_unpack(events):
            if mask & WATCH_OVERFLOW or name_length:
                self.close()
                return
            watch = self.by_descriptor.get(descriptor)
            if watch is not None:
                if mask & WATCH_IGNORED:
                    self.forget(watch)
                else:
                    watch.generation += 1
        if not self.by_descriptor:
            self.close()

    def close(self):
        self.by_inode.clear()
        self.by_descriptor.clear()
        if self.fd >= 0:
            os.close(self.fd)
            self.fd = -1


class Selection:
    def __init__(self, fd, path, project, size, watches):
        self.path = path
        self.project = project
        self.expires = time.monotonic() + TTL
        self.anchor = self.snapshot = -1
        self.watches = watches
        self.watch = None
        self.digest = ""
        try:
            self.anchor = os.dup(fd)
            self.revision = revision(fd)
            if self.revision[2] != size:
                raise Refused("changed")
            self.watch = watches.retain(self.anchor, self.revision[:2])
            self.watch_generation = self.watch.generation
            # No payload read or staging at selection. Confirm a stable
            # starting point without a pre-existing writable mapping.
            with read_lease(fd) as source:
                self.check(source)
        except BaseException:
            self.close()
            raise

    def check(self, source):
        try:
            unchanged = revision(source) == self.revision
        except Refused:
            unchanged = False
        if not unchanged or not lease_valid(source) or not self.watches.current(self.watch, self.watch_generation):
            raise Refused("changed")

    def close_source(self):
        if self.watch is not None:
            self.watches.release(self.watch)
            self.watch = None
        if self.anchor >= 0:
            os.close(self.anchor)
            self.anchor = -1

    def close(self):
        self.close_source()
        if self.snapshot >= 0:
            os.close(self.snapshot)
            self.snapshot = -1


class Pipe:
    def __init__(self):
        self.buffer = bytearray()

    def receive(self, timeout):
        until = time.monotonic() + timeout
        while b"\n" not in self.buffer:
            if not select.select([0], [], [], max(0, until - time.monotonic()))[0]:
                return None
            data = os.read(0, 4096)
            if not data or len(self.buffer) + len(data) > MAX_COMMAND:
                raise EOFError
            self.buffer.extend(data)
            if timeout == 0 and b"\n" not in self.buffer:
                return None
        line, _, rest = self.buffer.partition(b"\n")
        self.buffer = rest
        return json.loads(line)

    @staticmethod
    def send(payload):
        sys.stdout.write(json.dumps(payload, separators=(",", ":")) + "\n")
        sys.stdout.flush()


class Broker:
    def __init__(self, pipe, project, storage):
        self.pipe = pipe
        self.project = project
        self.storage = storage
        self.selections = {}
        self.watches = SourceWatches()
        self.workflow = None
        with anchored(project, directory=True, check_mount=False) as (fd, _):
            self.project_id = directory_id(fd)

    def verified_source(self, name, pin):
        path = f"{self.project}/addons/orca/native/{name}.py"
        with anchored(path, project_id=self.project_id, check_mount=False) as (fd, inside):
            if not inside or not 0 < revision(fd)[2] <= 128 * 1024:
                raise Refused("unavailable")
            with open(fd_path(fd), "rb") as source:
                data = source.read(128 * 1024 + 1)
        if hashlib.sha256(data).hexdigest() != pin:
            raise Refused("unavailable")
        return data

    def module(self, name, pin):
        # No project imports or second path open. Only these pinned addon
        # modules run in the broker; proposed programs are data for the guest.
        data = self.verified_source(name, pin)
        module = types.ModuleType(name)
        sys.modules[name] = module
        exec(compile(data, name, "exec"), module.__dict__)
        return module

    def check_runtime(self):
        # Retain the supervisor's refusal after unconfirmed cleanup. Replacing
        # its module on each settings click would lose that process-local state.
        try:
            if self.workflow is None:
                if sys.version_info[:2] != (3, 12) or os.uname().machine != "x86_64":
                    return {"issue": "packages"}
                try:
                    bridge = self.module("isolated_bridge", BRIDGE_PIN)
                    runtime = self.module("isolated_runtime", RUNTIME_PIN)
                    results = self.module("isolated_results", RESULTS_PIN)
                    worker = self.verified_source("isolated_resources", RESOURCES_PIN)
                    self.workflow = bridge.Workflow(self, runtime, results, worker, RUNTIME_PIN)
                except (OSError, Refused, ImportError):
                    return {"issue": "packages"}
            proof = self.workflow.check()
            return proof or {"issue": self._failed_runtime_issue(self.workflow.runtime)}
        except Exception:
            # Unexpected failures carry no raw exception text over the pipe.
            return {"issue": "self_test"}

    @staticmethod
    def _failed_runtime_issue(runtime):
        from contextlib import ExitStack

        if runtime._cleanup_unconfirmed:
            return "cleanup"
        if not runtime._supported():
            return "controls"
        # Diagnose only after proof failed. Seal private copies with the same
        # package pins, and inspect delegation without creating another child.
        with ExitStack() as resources:
            try:
                runtime._sealed(resources, b"")
            except (OSError, runtime._Refused):
                return "controls"
            try:
                runtime._pinned(resources, *runtime._LAUNCHER, executable=True)
                runtime._pinned(resources, *runtime._INTERPRETER, executable=True)
                name, size, digest = runtime._LOADER
                runtime._pinned(resources, runtime._SYSTEM_LIB + name, size, digest, executable=True)
                for name, _, size, digest in dict.fromkeys(runtime._LAUNCHER_LIBS + runtime._GUEST_LIBS):
                    runtime._pinned(resources, runtime._SYSTEM_LIB + name, size, digest)
                for name, size, digest in runtime._MODULES:
                    runtime._pinned(resources, runtime._STDLIB + name, size, digest)
            except (OSError, runtime._Refused):
                return "packages"
        try:
            os.close(runtime._delegated_ancestor())
        except (OSError, ValueError, runtime._Refused):
            return "controls"
        return "self_test"

    def open_source(self, path, project):
        if type(project) is not bool:
            raise Refused("file")
        relative = path.removeprefix(self.project + "/") if isinstance(path, str) else ""
        if project:
            parts = relative.lower().split("/")
            if relative == path or parts[:2] == ["addons", "orca"] or any(
                    part in (".git", ".godot", ".orca-update") or
                    part.startswith((".orca_tmp_", ".orca_backup_")) for part in parts):
                raise Refused("file")
        return anchored(path, project_id=self.project_id)

    def select(self, entries):
        if not 1 <= len(entries) <= MAX_BATCH or len(self.selections) + len(entries) > MAX_HELD_FILES:
            raise Refused("quota")
        pending = {}
        try:
            for entry in entries:
                token, path, project, size = (entry[key] for key in ("token", "path", "project", "bytes"))
                if not re.fullmatch(r"[0-9a-f]{32}", token) or token in self.selections or token in pending:
                    raise Refused("file")
                if type(size) is not int or not 0 <= size <= MAX_FILE:
                    raise Refused("quota")
                with self.open_source(path, project) as (fd, inside):
                    if inside != project:
                        raise Refused("file")
                    pending[token] = Selection(fd, path, project, size, self.watches)
            if sum(item.revision[2] for item in self.selections.values()) + sum(
                    item.revision[2] for item in pending.values()) > MAX_HELD_BYTES:
                raise Refused("quota")
            self.selections.update(pending)
        except BaseException:
            for item in pending.values():
                item.close()
            raise

    def freeze(self, token, serial):
        item = self.selections.get(token)
        if not item or item.anchor < 0 or time.monotonic() >= item.expires:
            raise Refused("changed")
        deadline = min(item.expires, time.monotonic() + 29.5)
        try:
            self.check_named_source(item)
            with read_lease(item.anchor) as source:
                item.check(source)
                with anchored(self.storage, directory=True, project_id=self.project_id) as (directory, inside):
                    if inside or os.fstat(directory).st_uid != os.geteuid():
                        raise Refused("unavailable")
                    try:
                        out = os.open(".", os.O_TMPFILE | os.O_EXCL | os.O_RDWR | os.O_CLOEXEC,
                                      0o600, dir_fd=directory)
                    except OSError as err:
                        if err.errno in (errno.EINVAL, errno.EOPNOTSUPP):
                            raise Refused("unavailable") from None
                        raise
                try:
                    size = item.revision[2]
                    if size:
                        os.posix_fallocate(out, 0, size)
                    self.pipe.send({"serial": serial, "progress": 0})
                    digest = hashlib.sha256()
                    copied = 0
                    while copied < size:
                        self.check_copy(token, item, source, serial, deadline)
                        chunk = os.read(source, min(MIB, size - copied))
                        if not chunk or os.write(out, chunk) != len(chunk):
                            raise Refused("changed")
                        digest.update(chunk)
                        copied += len(chunk)
                        if copied % (4 * MIB) == 0:
                            self.pipe.send({"serial": serial, "progress": copied})
                    if os.fstat(out).st_size != size:
                        raise Refused("storage")
                    os.fdatasync(out)
                    self.check_named_source(item)
                    self.check_copy(token, item, source, serial, deadline)
                    # Retain only the read-only, unpublishable inode.
                    os.fchmod(out, 0o400)
                    item.snapshot = os.open(fd_path(out), os.O_RDONLY | os.O_CLOEXEC)
                    item.digest = digest.hexdigest()
                finally:
                    os.close(out)
        except OSError as err:
            if err.errno in (errno.ENOSPC, errno.EDQUOT, errno.EFBIG):
                raise Refused("space") from None
            raise
        item.close_source()

    def check_copy(self, token, item, source, serial, deadline):
        item.check(source)
        if time.monotonic() >= deadline:
            raise Refused("timeout")
        control = self.pipe.receive(0)
        if control is not None:
            if control == {"op": "cancel", "serial": serial}:
                raise Refused("cancelled")
            if control.get("op") == "drop" and control.get("serial") == 0:
                tokens = control["tokens"]
                self.drop(tokens)
                if token in tokens:
                    raise Refused("cancelled")
                return
            raise EOFError

    def check_named_source(self, item):
        try:
            with self.open_source(item.path, item.project) as (fd, inside):
                if inside != item.project or revision(fd) != item.revision:
                    raise Refused("changed")
        except (OSError, Refused):
            raise Refused("changed") from None

    def drop(self, tokens):
        for token in tokens:
            item = self.selections.pop(token, None)
            if item:
                item.close()

    def run(self):
        while True:
            now = time.monotonic()
            self.drop([token for token, item in self.selections.items() if item.expires <= now])
            request = self.pipe.receive(1)
            if request is None:
                continue
            op, serial = request["op"], request["serial"]
            if op in ("cancel", "review_stop", "review_commit"):
                continue  # The operation may already have sent its final reply.
            # Hard stop if cooperative checks can't run. Kernel cleanup also
            # covers interruption between opening an fd and recording it.
            timeout = 30 if op == "freeze" else 5
            if op in ("probe", "review_job", "review_resource"):
                timeout = 24  # Allow for final bounded supervisor reap.
            signal.alarm(timeout)
            status = "ok"
            try:
                if op == "select":
                    self.select(request["entries"])
                elif op == "drop":
                    self.drop(request["tokens"])
                elif op == "freeze":
                    self.freeze(request["token"], serial)
                elif op == "probe":
                    status = json.dumps(self.check_runtime(), separators=(",", ":"))
                elif op in ("review_job", "review_resource") and self.workflow is not None:
                    status = json.dumps(self.workflow.handle(request), separators=(",", ":"))
                else:
                    raise EOFError
            except Refused as error:
                status = str(error)
            except OSError:
                status = "storage" if op == "freeze" else "file"
            finally:
                signal.alarm(0)
            self.pipe.send({"serial": serial, "status": status})


def main():
    # Owner-bound even if a slow copy is not polling its pipe when Godot dies.
    parent = int(sys.argv[1])
    if LIBC.prctl(1, signal.SIGKILL, 0, 0, 0) != 0 or os.getppid() != parent:
        return
    signal.signal(signal.SIGIO, lease_break)
    signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
    signal.signal(signal.SIGALRM, signal.SIG_DFL)
    os.umask(0o077)
    pipe = Pipe()
    hello = pipe.receive(5)
    if hello and hello.get("version") == 1:
        broker = Broker(pipe, hello["project"], hello["storage"])
        try:
            broker.run()
        finally:
            broker.watches.close()


if __name__ == "__main__":
    try:
        main()
    except (EOFError, OSError, Refused, ValueError, TypeError, KeyError, IndexError):
        # No path-bearing exceptions or other private details leave the broker.
        sys.exit(1)
