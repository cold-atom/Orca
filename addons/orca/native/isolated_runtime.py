"""Pinned Linux x86-64 Python jobs for the single-threaded Freeze broker.

Only the broker calls this module. Its opt-in probe and per-job release
callback are separate gates. Reviewed code is passed to bubblewrap as data.
"""

import base64
from contextlib import ExitStack, contextmanager
import ctypes
import errno
import fcntl
import hashlib
import json
import os
import re
import resource
import select
import signal
import socket
import stat
import struct
import sys
import time


VERSION = "3.12.3"
PYTHON = "/usr/bin/python3"
PROGRAM = "/fixture/program"
DEPENDENCY = "/fixture/dependency.py"
# The XML inventory entry covers xml.etree.ElementTree.
# SQLite is verified for one read-only, immutable database file.
_TOOLS = (
    "python3", "base64", "binascii", "csv", "hashlib", "io", "json", "math",
    "re", "sqlite3", "struct", "sys", "wave", "xml", "zipfile", "zlib",
)

# Ubuntu 24.04 amd64: bubblewrap 0.9.0-1ubuntu0.3, Python 3.12.3-1ubuntu0.18,
# libc6 2.39-0ubuntu8.13, libsqlite3-0 3.45.1-1ubuntu2.12. This allowlist
# requires a new review for different package bytes, including updates.
_LAUNCHER = ("/usr/bin/bwrap", 72160, "e318903862396f96de3df57264e0158682b952fd3fb53ac23d876413e7b30f71")
_INTERPRETER = ("/usr/bin/python3.12", 8025024, "6aadb2fdb67d93edade833a074619e6be6b060d25ef47b0cebb6f0aa952bd410")
_SYSTEM_LIB = "/usr/lib/x86_64-linux-gnu/"
_GUEST_LIB = "/lib/x86_64-linux-gnu/"
_STDLIB = "/usr/lib/python3.12/"
_LOADER = ("ld-linux-x86-64.so.2", 236616, "bc3a160bc03c5b3d03f8eefada00cc99cb9dee5b0c1057565551b667e087df64")
_LIBC_PIN = ("libc.so.6", "libc.so.6", 2125328, "097407f53c91508039447fce0de01efeb60360abaa6508a47ec9023ff1d63514")
_LAUNCHER_LIBS = (
    _LIBC_PIN,
    ("libpcre2-8.so.0.11.2", "libpcre2-8.so.0", 625344, "6075a70c30fd7216b9214ae50f2def0ce835092b034088ed9bd64c6a376c740f"),
    ("libselinux.so.1", "libselinux.so.1", 174472, "0ec0843463f90e227b0e138e1f379774f50b5514bd7f5dbd4c8a87aca0aa6670"),
    ("libcap.so.2.66", "libcap.so.2", 51536, "6ac6abc86ac891c6e13486470e26f1d939f47fda9e6b5d5508a7f5ec881adc84"),
)
_GUEST_LIBS = (
    _LIBC_PIN,
    ("libm.so.6", "libm.so.6", 952616, "9f251faba7797b5ff70da47a84169d1d1d3f31516660f55cf301bb5647222416"),
    ("libz.so.1.3", "libz.so.1", 113000, "f61677c7bdb7c2aa2a243ea781bfd16afcb361cede7b4ef76127a9d8eb9a5242"),
    ("libexpat.so.1.9.1", "libexpat.so.1", 190728, "6bdc76c89ac6c39e0592f6597bc47413449ebedf9b66d05398b1e0855ab6f0ee"),
    ("libsqlite3.so.0.8.6", "libsqlite3.so.0", 1468440, "fa6d79b17cd5245e288746e4de641e1b75bae90e56aa6287866030efb55a59ba"),
)
# zipfile needs the listed pure-Python helpers. Its optional bzip2 and LZMA
# backends are deliberately absent; ZIP_STORED and ZIP_DEFLATED use this tree.
# binascii, _datetime, _elementtree and pyexpat are built into the interpreter.
# hashlib uses the interpreter's built-in digest algorithms.
# The XML tree contains only the ElementTree modules under namespace packages.
_MODULES = (
    ("_weakrefset.py", 5893, "91895a451d06e9f521a1171b31b9b19bc9740f35af00d4fa106338ab7167c9ac"),
    ("base64.py", 20602, "65c70b5b6361c6f7a71ecc2df0f55315474b669221dd8d81d7c1ae8d56748ada"),
    ("collections/__init__.py", 52378, "0af967cd58036507b3d0fbc33b7a996c61dbb52a94b0b738c8bef12cd4cc7dd4"),
    ("collections/abc.py", 119, "9cb4208f99128a0489b6c8e6c61637617dd7d4250c59e065491957eda084dd10"),
    ("contextlib.py", 27637, "8b7a477f978a8532852fd81e241c78182516bc4975d672d580a5848a76e11eb6"),
    ("copyreg.py", 7614, "c8eda41f05c6bf95a4da4726a530409d2485ae060b8d019b3a8034389a15d3e9"),
    ("csv.py", 16386, "46004923196e98a67f87d30da64d070027c81f144f5ac91242fbfae33507dda8"),
    ("datetime.py", 268, "ef20dc6b3554cd585dddffdc573f1f9a7a54c522f2a3fb4576c44edbb1e14238"),
    ("encodings/__init__.py", 5884, "78c4744d407690f321565488710b5aaf6486b5afa8d185637aa1e7633ab59cd8"),
    ("encodings/aliases.py", 15677, "6fdcc49ba23a0203ae6cf28e608f8e6297d7c4d77d52e651db3cb49b9564c6d2"),
    ("encodings/ascii.py", 1248, "578aa1173f7cc60dad2895071287fe6182bd14787b3fbf47a6c7983dfe3675e3"),
    ("encodings/cp1252.py", 13511, "19aa5bee667f5fb387924a813aec9fa1dda47769d09e8483a748bdb202be6a84"),
    ("encodings/cp437.py", 34564, "5c2a5015cd36cf7f561269f33dec4c323093d3d88b0673969accdabdcb9ce2cb"),
    ("encodings/latin_1.py", 1264, "b75503e532a27c636477396c855209ff5f3036536d2a4bede0a576c89382b60c"),
    ("encodings/utf_16.py", 5236, "6c36257f7b8d214473560d195e71bccef0c69a53e1e52d2800b7a7890aad7e58"),
    ("encodings/utf_16_be.py", 1037, "3357196f3fa52433326a6626880e34964e00c5570aee50e9a0a0a7c6d86f6e4f"),
    ("encodings/utf_16_le.py", 1037, "3aedaf3eb49769282daef1eaedfd4fa1c31fe5eebeff67fe2307c89dc2e2fd80"),
    ("encodings/utf_8.py", 1005, "ba0cac060269583523ca9506473a755203037c57d466a11aa89a30a5f6756f3d"),
    ("encodings/utf_8_sig.py", 4133, "1ef3da8d8aa08149e7f274dc64dbfce2155da812e5258ca8e8f832428d3b5c2d"),
    ("enum.py", 81636, "c8ead615c159598370295649eb296819ad4b40d50b200c4fec2d4269bf7af9ae"),
    ("fnmatch.py", 5999, "6683da36e47af523f3f41e18ad244d837783e19e98911cc0b7415dea81494ebc"),
    ("functools.py", 38126, "cca971c456e1bec8b751aecdf41466f34dbf72321ee0840627280ba2ccf9d033"),
    ("hashlib.py", 9349, "6dbdebf270868b391080e21dc9687eddfaf321c965ad979f68d3f5c423c613ab"),
    ("importlib/__init__.py", 4774, "c9e1b3dbc619ac31e7017ac43668a20200872c1c0e79ae379c0dab6ed399b730"),
    ("importlib/_abc.py", 1354, "80aab7931dc999dee581c8b8b56fcd973fe156335a96ceeaf6acfc03cebf10e8"),
    ("ipaddress.py", 78294, "cc9831e239bd81c1480a12733bded744002d93815fd0d083c77aea348c956e67"),
    ("json/__init__.py", 14020, "d5d41e2c29049515d295d81a6d40b4890fbec8d8482cfb401630f8ef2f77e4d5"),
    ("json/decoder.py", 12473, "9f02654649816145bc76f8c210a5fe3ba1de142d4d97a1c93105732e747c285b"),
    ("json/encoder.py", 16070, "af7bd40a0d0d0a3e726a9b4b3a2a543019f6ab97a340d0162a9c29ca9da97869"),
    ("json/scanner.py", 2425, "8604d9d03786d0d509abb49e9f069337278ea988c244069ae8ca2c89acc2cb08"),
    ("keyword.py", 1073, "18c2be738c04ad20ad375f6a71db34b3823c7f40b0340f5294d0e89f3c9b093b"),
    ("lib-dynload/_json.cpython-312-x86_64-linux-gnu.so", 48952, "55b59b4aa61d656882416ab3c91e2a62d821792a536a7851b4cb46fc874b9f0e"),
    ("lib-dynload/_sqlite3.cpython-312-x86_64-linux-gnu.so", 144792, "9d801dfd456525ba10348b520904dd21c1d799e3333c60c22294d1af823d80ba"),
    ("operator.py", 10965, "b2af20f67667203c1730e686cc5d0427becc94db4c97f1d3efe3ed2158473f6a"),
    ("os.py", 39786, "316d1b7307fd851bded3423c9d437e0a383c725d993f0fcff2e8b749fe560b62"),
    ("pathlib.py", 51153, "b43e134bf7479759838b4ecec3d78e0e67fdfde2d671c5c2d7886a47da93885d"),
    ("re/__init__.py", 16315, "8ff3c37c63b917fcf8dc8d50993a502292a3dc159e41de4f4018c72a53d1c07b"),
    ("re/_casefix.py", 5446, "41572ac50cf96b04496e676d8a6708898bb8e752e06dad34ed4c50c5d8f1fe40"),
    ("re/_compiler.py", 26089, "c05067f8bfa4c13cbbf1eedc4d5cafc9b621bcb6ebc5771ba0518a18095af15a"),
    ("re/_constants.py", 5930, "fa4fdb200f238f9e7817b63892b0d69833d8165134801e775e10cc113348a375"),
    ("re/_parser.py", 41201, "a51a85b37cf3f44ba7ff25754da5f31306e4ccfa6eb3c017f9d37bdf4e770840"),
    ("reprlib.py", 6569, "8da31054076803065758311f54b18b8a616824941977d907dc3ee729228e9015"),
    ("shutil.py", 58120, "819e518cb7a539d09b2526138015541b34d2646afb9c2f6ae4ffd476d6a0fcf4"),
    ("sqlite3/__init__.py", 2501, "f7cc982617b68e147540ef352d38310fe4d25c2c9c2542b67d0590c871df09a8"),
    ("sqlite3/dbapi2.py", 3631, "7c5c8d98df1f2c50c4062a3be2c0f0499190c179fa4fc281507a1ef763a98f28"),
    ("struct.py", 257, "9c231f9497caf513a22dee8f790b07f969b0e45854a0bdd6dd84b492e08c2856"),
    ("threading.py", 60123, "8273b4cf5b6f274b4993f5cae08634dd272c6952af9867ff9aa13ed446f1549b"),
    ("types.py", 10993, "345474ef027a1273f353da9bdc1f7c18f65335e72e681bcc0376774cc51f2405"),
    ("urllib/__init__.py", 0, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
    ("urllib/parse.py", 45591, "a67b5694763137dbac085adbf0c22821d435ec8ca22d3bd3786d2c9f4ee748d5"),
    ("warnings.py", 21760, "8eb1bb88d0beb82ebecfe7ee5cf54ed9b77b4a7acee1989e392a65de42017c49"),
    ("wave.py", 22769, "0330428ea9e45fee49acc4ae5bdca4c235f4236c51dab09f30442ccafa25c1f8"),
    ("weakref.py", 21513, "56f8d313fb74019e53eb9287400702fbce788b7fe30e097b0b6e06296f3f080c"),
    ("xml/etree/ElementPath.py", 13997, "ae8a80a8b51567b4f0965481682705e70c73dd6bfa145283f630d6833f1b4975"),
    ("xml/etree/ElementTree.py", 74017, "ec5e469d55df6c219ed11005e00508a19e2068d12889a4cef3ac2e1f88b104bf"),
    ("zipfile/__init__.py", 88365, "fa12220ba68d58a75767133c93af70d968a4be79da05ef3d67fb32ad5f518f84"),
    ("zipfile/_path/__init__.py", 10753, "be1a1a534b92d4f597b7fde633a5ff847fa9e6725c0dd6867839e735d39f31c2"),
    ("zipfile/_path/glob.py", 893, "7020d375669c257879b5b1278e7649ef51cbfe16e9aef967e5aca51cca11f893"),
)

_CGROUP_ROOT = "/sys/fs/cgroup"
_DOMAIN_PREFIX = "orca-isolated-"
_LIMITS = {
    "cpu.max": "100000 100000", "cpu.max.burst": "0", "memory.max": "268435456",
    "memory.swap.max": "0", "memory.oom.group": "1", "pids.max": "8",
}
_MAX_INPUTS = 4
_MAX_INPUT = 128 * 1024**2
_MAX_OUTPUT = 1024**2
_PIPE_BYTES = 4096
_MAX_REPLY = 160 * 1024  # 96 KiB PNG in base64, bounded summary and local diagnostics
_PREPARE_SECONDS = 5
_RELEASE_SECONDS = 2
_WALL_SECONDS = 10
_REAP_SECONDS = 2
_POLL_SECONDS = 0.02
_SCRATCH_FLAGS = os.ST_NOSUID | os.ST_NODEV | os.ST_NOEXEC
_DIR = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
_READ = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
_SEALS = fcntl.F_SEAL_SEAL | fcntl.F_SEAL_SHRINK | fcntl.F_SEAL_GROW | fcntl.F_SEAL_WRITE
_LIBC = ctypes.CDLL(None, use_errno=True)
_proved_in = None
_cleanup_unconfirmed = False


class _Refused(Exception):
    pass


class _OwnerLost(Exception):
    pass


class _Unconfirmed(Exception):
    pass


def _require(condition):
    if not condition:
        raise _Refused


def _check_syscall(result):
    if result < 0:
        code = ctypes.get_errno()
        raise OSError(code, os.strerror(code))


@contextmanager
def _opened(path, flags=_READ, *, dir_fd=None, mode=0o600):
    fd = os.open(path, flags, mode, dir_fd=dir_fd)
    try:
        yield fd
    finally:
        os.close(fd)


def _owned_fd(resources, fd):
    resources.callback(os.close, fd)
    return fd


def _write_all(fd, data):
    remaining = memoryview(data)
    while remaining:
        count = os.write(fd, remaining)
        _require(count > 0)
        remaining = remaining[count:]


def _read_small(fd, limit):
    with os.fdopen(os.dup(fd), "rb") as data:
        result = data.read(limit + 1)
    _require(len(result) <= limit)
    return result


def _still_owned(directory, name, fd):
    info = os.stat(name, dir_fd=directory, follow_symlinks=False)
    held = os.fstat(fd)
    return stat.S_ISDIR(info.st_mode) and (info.st_dev, info.st_ino) == (held.st_dev, held.st_ino)


def _open_path(path, flags, *, system_file=False):
    with ExitStack() as parents:
        directory = parents.enter_context(_opened("/", _DIR))
        parts = path.removeprefix("/").split("/")
        for name in parts[:-1]:
            directory = parents.enter_context(_opened(name, _DIR, dir_fd=directory))
            if system_file:
                info = os.fstat(directory)
                _require(info.st_uid == 0 and not info.st_mode & 0o022)
        return os.open(parts[-1], flags, dir_fd=directory)


@contextmanager
def _sealing_file(mode):
    fd = os.memfd_create("orca-isolated", os.MFD_CLOEXEC | os.MFD_ALLOW_SEALING)
    try:
        yield fd
        os.fchmod(fd, mode)
        fcntl.fcntl(fd, fcntl.F_ADD_SEALS, _SEALS)
        _require(fcntl.fcntl(fd, fcntl.F_GET_SEALS) == _SEALS)
        os.lseek(fd, 0, os.SEEK_SET)
    except BaseException:
        os.close(fd)
        raise


def _sealed(resources, data, mode=0o400):
    with _sealing_file(mode) as fd:
        _write_all(fd, data)
    return _owned_fd(resources, fd)


def _pinned(resources, path, size, digest, *, executable=False):
    with ExitStack() as reading:
        source = _owned_fd(reading, _open_path(path, _READ, system_file=True))
        info = os.fstat(source)
        _require(stat.S_ISREG(info.st_mode) and info.st_uid == 0 and info.st_nlink == 1
                 and info.st_size == size and stat.S_IMODE(info.st_mode) in (0o644, 0o755)
                 and (not executable or info.st_mode & 0o100))
        data = _read_small(source, size)
    _require(len(data) == size and hashlib.sha256(data).hexdigest() == digest)
    return _sealed(resources, data, 0o500 if executable else 0o400)


def _readable(fd, seconds=0):
    poll = select.poll()
    poll.register(fd, select.POLLIN)
    return bool(poll.poll(max(0, int(seconds * 1000))))


def _owner_check(owner, deadline):
    if _readable(owner):
        raise _OwnerLost
    _require(time.monotonic() < deadline)


def _frozen_revision(fd):
    info = os.fstat(fd)
    _require(stat.S_ISREG(info.st_mode) and info.st_nlink == 0 and info.st_uid == os.geteuid()
             and stat.S_IMODE(info.st_mode) == 0o400 and 0 <= info.st_size <= _MAX_INPUT)
    flags = fcntl.fcntl(fd, fcntl.F_GETFL)
    _require(not flags & os.O_PATH and flags & os.O_ACCMODE == os.O_RDONLY)
    return (info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns)


def _copy_frozen(resources, fd, digest, revision, owner, deadline):
    size = revision[2]
    hasher = hashlib.sha256()
    with _sealing_file(0o400) as copy:
        for offset in range(0, size, 1024**2):
            _owner_check(owner, deadline)
            length = min(1024**2, size - offset)
            block = os.pread(fd, length, offset)
            _require(len(block) == length)
            hasher.update(block)
            _write_all(copy, block)
        _require(hasher.hexdigest() == digest and revision == _frozen_revision(fd))
    return _owned_fd(resources, copy)


def _filesystem(fd):
    # Linux x86-64 struct statfs starts with the filesystem magic (long).
    buffer = (ctypes.c_long * 32)()
    _check_syscall(_LIBC.fstatfs(fd, ctypes.byref(buffer)))
    return buffer[0]


def _control(directory, name):
    with _opened(name, dir_fd=directory) as fd:
        return _read_small(fd, 16384).decode("ascii").strip()


def _write_control(directory, name, value):
    with _opened(name, os.O_WRONLY | os.O_NOFOLLOW, dir_fd=directory) as fd:
        data = value.encode("ascii")
        _require(os.write(fd, data) == len(data))


def _counters(directory, name):
    return dict(line.split() for line in _control(directory, name).splitlines())


def _delegated_ancestor():
    with _opened("/proc/self/cgroup") as fd:
        path = _read_small(fd, 4096).decode("ascii").strip().removeprefix("0::")
    parts = path.removeprefix("/").split("/")
    _require(path.startswith("/") and all(part not in ("", ".", "..") for part in parts)
             and 2 <= len(parts) <= 64)
    with ExitStack() as opened:
        root = _owned_fd(opened, _open_path(_CGROUP_ROOT, _DIR))
        _require(_filesystem(root) == 0x63677270)
        directories = [root]
        for part in parts:
            directory = opened.enter_context(_opened(part, _DIR, dir_fd=directories[-1]))
            _require(os.fstat(directory).st_dev == os.fstat(root).st_dev)
            directories.append(directory)
        for directory in reversed(directories[1:-1]):
            if (os.fstat(directory).st_uid == os.geteuid()
                    and {"cpu", "memory", "pids"} <= set(_control(directory, "cgroup.subtree_control").split())
                    and _control(directory, "cgroup.type") == "domain"
                    and not _control(directory, "cgroup.procs")):
                return os.dup(directory)
    raise _Refused


def _empty(domain, moved=True):
    return (_counters(domain, "cgroup.events")["populated"] == "0"
            and not _control(domain, "cgroup.procs")
            and (not moved or _control(domain, "pids.current") == "0"))


@contextmanager
def _owned_domain():
    with ExitStack() as resources:
        parent = _owned_fd(resources, _delegated_ancestor())
        name = _DOMAIN_PREFIX + os.urandom(16).hex()
        os.mkdir(name, 0o700, dir_fd=parent)
        try:
            domain = resources.enter_context(_opened(name, _DIR, dir_fd=parent))
        except OSError:
            raise _Unconfirmed from None
        registered = os.fstat(domain)
        if registered.st_uid != os.geteuid() or registered.st_dev != os.fstat(parent).st_dev:
            raise _Unconfirmed
        configured = False
        try:
            _require(_empty(domain, moved=False) and _control(domain, "cgroup.type") == "domain"
                     and not _control(domain, "cgroup.subtree_control"))
            for key, value in _LIMITS.items():
                _write_control(domain, key, value)
                _require(_control(domain, key) == value)
            _write_control(domain, "cgroup.kill", "1")
            _require(_empty(domain))
            configured = True
            yield domain
        finally:
            try:
                if not _still_owned(parent, name, domain) or not _empty(domain, moved=configured):
                    raise _Unconfirmed
                os.rmdir(name, dir_fd=parent)
            except (OSError, KeyError, _Refused):
                raise _Unconfirmed from None


def _private_scratch(launcher_files):
    uid, gid = os.geteuid(), os.getegid()
    _check_syscall(_LIBC.unshare(0x10000000 | 0x00020000))  # CLONE_NEWUSER | CLONE_NEWNS
    for name, value in (("setgroups", "deny"), ("uid_map", f"0 {uid} 1"), ("gid_map", f"0 {gid} 1")):
        with _opened("/proc/self/" + name, os.O_WRONLY | os.O_NOFOLLOW) as fd:
            _write_all(fd, value.encode("ascii"))
    _check_syscall(_LIBC.mount(None, b"/", None, 16384 | 262144, None))  # MS_REC | MS_PRIVATE
    with _opened("/tmp", _DIR):
        _check_syscall(_LIBC.mount(b"tmpfs", b"/tmp", b"tmpfs", _SCRATCH_FLAGS,
                                   b"size=32m,nr_inodes=128,mode=0700"))
    os.mkdir("/tmp/work", 0o700)
    # The launcher uses a separate private tmpfs. Staging these exact bytes
    # here avoids leaking launcher-only descriptors to the reviewed program
    # and masks the host loader's global preload/cache configuration.
    launcher_flags = os.ST_NOSUID | os.ST_NODEV
    with _opened("/etc", _DIR):
        _check_syscall(_LIBC.mount(b"tmpfs", b"/etc", b"tmpfs", launcher_flags,
                                   b"size=8m,nr_inodes=16,mode=0700"))
    with _opened("/etc", _DIR) as stage:
        for name, source, mode in launcher_files:
            size = os.fstat(source).st_size
            data = os.pread(source, size, 0)
            _require(len(data) == size)
            with _opened(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                         dir_fd=stage, mode=mode) as dest:
                _write_all(dest, data)
    _check_syscall(_LIBC.mount(None, b"/etc", None, 32 | launcher_flags | os.ST_RDONLY, None))  # MS_REMOUNT


def _check_scratch(fd):
    info = os.fstatvfs(fd)
    _require(_filesystem(fd) == 0x01021994 and info.f_flag & _SCRATCH_FLAGS == _SCRATCH_FLAGS
             and info.f_blocks * info.f_frsize == 32 * 1024**2 and info.f_files == 128)


def _seccomp():
    # Classic BPF with a default EPERM and a fail-stop on a foreign ABI.
    # The guest creates no processes or threads and has no network, namespace,
    # device or cross-process syscalls. The sole exec syscall also bootstraps
    # Python; /work is noexec and only pinned tools are executable.
    load, equal, above, ret = 0x20, 0x15, 0x35, 0x06
    allow, kill, deny = 0x7fff0000, 0x80000000, 0x00050000 | errno.EPERM
    rules = [
        (load, 0, 0, 4), (equal, 1, 0, 0xc000003e), (ret, 0, 0, kill),
        (load, 0, 0, 0), (above, 0, 1, 0x40000000), (ret, 0, 0, kill),
        # CPython opens the script with fopen and then marks its fd CLOEXEC.
        (equal, 0, 4, 16), (load, 0, 0, 24),
        (equal, 1, 0, 0x5451), (ret, 0, 0, deny), (ret, 0, 0, allow),  # FIOCLEX
        # fcntl queries and descriptor flags only; in particular no resizing
        # or changing the ownership of the bounded stdout/stderr pipe.
        (equal, 0, 6, 72), (load, 0, 0, 24),
        (equal, 3, 0, fcntl.F_GETFD), (equal, 2, 0, fcntl.F_SETFD),
        (equal, 1, 0, fcntl.F_GETFL), (ret, 0, 0, deny), (ret, 0, 0, allow),
        # prlimit64 for self queries only (pid == 0 and new_limit == NULL).
        (equal, 0, 8, 302), (load, 0, 0, 16), (equal, 0, 5, 0),
        (load, 0, 0, 32), (equal, 0, 3, 0), (load, 0, 0, 36),
        (equal, 0, 1, 0), (ret, 0, 0, allow), (ret, 0, 0, deny),
    ]
    calls = (
        0, 1, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12,         # IO, stat, poll, memory
        13, 14, 15, 17, 18, 19, 20, 21, 23, 24, 25, 28,  # signals, vector IO, memory
        35, 39, 59, 60, 74, 75, 76, 77,                 # sleep, pid, exec, exit, file IO
        79, 80, 81, 82, 83, 84, 87, 89,                 # virtual paths
        96, 97, 102, 104, 107, 108, 110, 131, 137, 138,  # time, limits, IDs, statfs
        158, 186, 202, 217, 218, 228, 229, 230, 231,     # libc startup, directory IO, time
        257, 258, 262, 263, 264, 267, 269, 270, 271,      # directory-relative IO, polling
        273, 316, 318, 332, 334, 439,                    # libc startup, random bytes, stat/access
    )
    for number in calls:
        rules.extend(((equal, 0, 1, number), (ret, 0, 0, allow)))
    rules.append((ret, 0, 0, deny))
    return b"".join(struct.pack("=HBBI", *rule) for rule in rules)


def _runtime(resources, program, snapshots, library, arguments):
    launcher = _pinned(resources, *_LAUNCHER, executable=True)
    name, size, digest = _LOADER
    loader = _pinned(resources, _SYSTEM_LIB + name, size, digest, executable=True)
    libraries = {
        source: _pinned(resources, _SYSTEM_LIB + source, size, digest)
        for source, _, size, digest in dict.fromkeys(_LAUNCHER_LIBS + _GUEST_LIBS)
    }
    launcher_files = [("bwrap", launcher, 0o500)]
    launcher_files.extend((dest, libraries[source], 0o400) for source, dest, *_ in _LAUNCHER_LIBS)
    command = ["/lib64/" + name, "--inhibit-cache", "--library-path", "/etc",
               "--argv0", _LAUNCHER[0], "/etc/bwrap",
               "--unshare-user", "--unshare-pid", "--unshare-net", "--unshare-ipc",
               "--unshare-uts", "--unshare-cgroup", "--hostname", "orca-isolated",
               "--disable-userns", "--assert-userns-disabled", "--uid", "65534", "--gid", "65534",
               "--cap-drop", "ALL", "--die-with-parent", "--new-session", "--as-pid-1", "--clearenv"]
    mounts = [
        (loader, "/lib64/" + name, "0500"),
        (_pinned(resources, *_INTERPRETER, executable=True), PYTHON, "0500"),
    ]
    mounts.extend((snapshot, f"/inputs/{index}", "0400") for index, snapshot in enumerate(snapshots))
    mounts.append((_sealed(resources, program), PROGRAM, "0400"))
    mounts.extend((libraries[source], _GUEST_LIB + dest, "0400") for source, dest, *_ in _GUEST_LIBS)
    mounts.extend((_pinned(resources, _STDLIB + name, size, digest), _STDLIB + name, "0400")
                  for name, size, digest in _MODULES)
    if library is not None:
        mounts.append((_sealed(resources, library), DEPENDENCY, "0400"))
    passed = set()
    for fd, dest, mode in mounts:
        command.extend(("--perms", mode, "--ro-bind-data", str(fd), dest))
        passed.add(fd)
    policy = _sealed(resources, _seccomp())
    passed.add(policy)
    command.extend(("--seccomp", str(policy)))
    guest = [PYTHON, "-I", "-S", "-B", PROGRAM, *arguments]
    return launcher_files, (loader, command, passed, guest)


def _close_fds(kept):
    for name in os.listdir("/proc/self/fd"):
        fd = int(name)
        if fd not in kept:
            try:
                os.close(fd)
            except OSError as error:
                if error.errno != errno.EBADF:
                    raise


def _park(runtime, scratch, stdin, stdout, info):
    loader, command, passed, guest = runtime
    command = [*command, "--bind-fd", str(scratch), "/work", "--remount-ro", "/", "--chdir", "/work"]
    passed = passed | {scratch}
    if info is not None:
        command.extend(("--info-fd", str(info)))
        passed.add(info)
    command.extend(("--", *guest))
    gate, child_gate = socket.socketpair(type=socket.SOCK_SEQPACKET)
    supervisor = os.getpid()
    try:
        pid = os.fork()
    except OSError:
        gate.close()
        child_gate.close()
        raise
    if pid == 0:
        try:
            _check_syscall(_LIBC.prctl(1, signal.SIGKILL, 0, 0, 0))  # PR_SET_PDEATHSIG
            if os.getppid() != supervisor:
                os._exit(125)
            os.dup2(stdin, 0)
            os.dup2(stdout, 1)
            os.dup2(stdout, 2)
            _close_fds(passed | {0, 1, 2, child_gate.fileno()})
            signal.signal(signal.SIGPIPE, signal.SIG_DFL)
            resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
            resource.setrlimit(resource.RLIMIT_NOFILE, (256, 256))
            _check_syscall(_LIBC.prctl(38, 1, 0, 0, 0))  # PR_SET_NO_NEW_PRIVS
            child_gate.sendall(b"P")
            if child_gate.recv(2) == b"R":
                child_gate.close()
                for fd in passed:
                    os.set_inheritable(fd, True)
                os.execve(loader, command, {})
        finally:
            os._exit(125)
    child_gate.close()
    return pid, gate


def _kill_and_reap(domain, process, status):
    kill_verified = False
    try:
        _write_control(domain, "cgroup.kill", "1")
        kill_verified = True
    except (OSError, _Refused):
        pass
    # Also kill the direct parked child if a failed cgroup move left it
    # outside the domain. Its PID cannot be reused before our waitpid.
    if status is None:
        try:
            os.kill(process, signal.SIGKILL)
        except ProcessLookupError:
            pass
    deadline = time.monotonic() + _REAP_SECONDS
    while time.monotonic() < deadline:
        try:
            pid, current = os.waitpid(-1, os.WNOHANG)
            if pid == process:
                status = current
        except ChildProcessError:
            if status is not None and _empty(domain):
                if kill_verified:
                    return status
                break
        time.sleep(0.005)
    raise _Unconfirmed


_PROBE_INPUT = b"orca isolated runtime check\n"
_PROBE_MARK = b"orca-python-isolated\n"
_PROBE_BLOB = b'{"ready": true}'
_PROBE_PROGRAM = b"""import _socket, base64, binascii, csv, errno, fcntl, io, itertools
import hashlib, json, math, os, re, sqlite3, struct, sys, time, warnings, wave, zipfile, zlib
from contextlib import closing
from xml.etree import ElementTree

assert sys.version_info[:3] == (3, 12, 3)
assert sys.flags.isolated and sys.flags.no_site and sys.flags.dont_write_bytecode
assert 'site' not in sys.modules and '/fixture' not in sys.path and '/work' not in sys.path
assert sys.argv == ['/fixture/program', '-c', 'literal $*; whitespace']
assert os.getpid() == 1 and os.getuid() == os.geteuid() == os.getgid() == os.getegid() == 65534
assert os.getcwd() == '/work' and dict(os.environ) in ({}, {'PWD': '/work'})
assert sorted(os.listdir('/')) == ['fixture', 'inputs', 'lib', 'lib64', 'usr', 'work']
assert os.listdir('/inputs') == ['0'] and sorted(os.listdir('/fixture')) == ['dependency.py', 'program']
assert open('/inputs/0', 'rb').read() == b'orca isolated runtime check\\n'
for name in ('/', '/inputs/0', '/fixture/program', '/fixture/dependency.py', '/usr/bin/python3'):
    assert os.statvfs(name).f_flag & os.ST_RDONLY
scratch = os.statvfs('/work')
assert scratch.f_blocks * scratch.f_frsize == 32 * 1024**2 and scratch.f_files == 128
assert scratch.f_flag & 14 == 14

def denied(action, code):
    try:
        action()
    except OSError as error:
        assert error.errno == code, error
    else:
        raise AssertionError('operation was not denied')

assert os.read(0, 1) == b''
for fd in range(3, 256):
    denied(lambda: os.fstat(fd), errno.EBADF)
denied(lambda: _socket.socket(_socket.AF_UNIX, _socket.SOCK_STREAM), errno.EPERM)
denied(os.fork, errno.EPERM)
denied(lambda: fcntl.fcntl(1, fcntl.F_SETPIPE_SZ, 65536), errno.EPERM)
denied(lambda: open('/probe', 'wb'), errno.EROFS)
assert json.loads('{"a":1}') == {'a': 1}
assert list(csv.reader(['a,2'])) == [['a', '2']] and re.fullmatch(r'a\\d', 'a2')
assert struct.unpack('>H', b'\\0\\x02') == (2,) and math.isqrt(9) == 3
assert zlib.decompress(zlib.compress(b'123')) == b'123' and base64.b64decode('MTIz') == b'123'
assert binascii.__spec__.origin == 'built-in' and binascii.unhexlify('00ff') == b'\\x00\\xff'
assert '_hashlib' not in sys.modules and hashlib.sha256.__module__ == '_sha2'
assert hashlib.sha256(b'abc').hexdigest() == 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
element = ElementTree.fromstring(b'<root xmlns="urn:probe"><value>17</value></root>')
assert element.findtext('{urn:probe}value') == '17'
assert sqlite3.sqlite_version_info == (3, 45, 1)
with closing(sqlite3.connect(':memory:')) as database:
    database.execute('CREATE TABLE sample (label TEXT, value INTEGER)')
    database.executemany('INSERT INTO sample VALUES (?, ?)', [('a', 12), ('a', 5), ('b', 20)])
    database.commit()
    with open('probe.sqlite', 'xb') as fixture:
        fixture.write(database.serialize())
with closing(sqlite3.connect('file:/work/probe.sqlite?mode=ro&immutable=1', uri=True)) as database:
    result = database.execute('SELECT SUM(value) FROM sample WHERE label = ?', ('a',)).fetchone()
    assert result == (17,)
    try:
        database.execute('DELETE FROM sample')
    except sqlite3.OperationalError as error:
        assert error.sqlite_errorcode == sqlite3.SQLITE_READONLY, error
    else:
        raise AssertionError('SQLite accepted a write to the read-only database')
assert os.listdir('/work') == ['probe.sqlite']
os.unlink('probe.sqlite')
assert callable(wave.open) and callable(zipfile.ZipFile) and zipfile.zlib is zlib
assert list(itertools.islice(itertools.count(), 2)) == [0, 1] and io.BytesIO(b'x').read() == b'x'
with warnings.catch_warnings(record=True) as captured:
    warnings.warn('ready', UserWarning)
assert len(captured) == 1
sys.path.append('/fixture')
import dependency
assert dependency.ready is True
with open('summary.json', 'w', encoding='utf-8') as out:
    json.dump({'ready': True}, out)
os.write(1, b'orca-python-isolated\\n')
time.sleep(60)
"""


def _prove_guest(info, domain, process):
    _require(_readable(info, 0.1))
    os.set_blocking(info, False)
    message = os.read(info, 4097)
    _require(len(message) <= 4096)
    namespaces = json.loads(message)
    child = namespaces["child-pid"]
    _require(type(child) is int and child > 1 and child != process
             and {str(process), str(child)} == set(_control(domain, "cgroup.procs").split())
             and int(_control(domain, "pids.current")) == 2)
    for name in ("cgroup", "ipc", "mnt", "net", "pid", "user", "uts"):
        observed = os.stat(f"/proc/{child}/ns/{name}").st_ino
        _require(observed != os.stat(f"/proc/self/ns/{name}").st_ino
                 and (name == "user" or observed == namespaces[name + "-namespace"]))
    with _opened(f"/proc/{child}/status") as fd:
        status = dict(line.split(":", 1) for line in _read_small(fd, 16384).decode("ascii").splitlines())
    _require(status["NoNewPrivs"].strip() == "1" and status["Seccomp"].strip() == "2"
             and status["NSpid"].split()[-1] == "1")
    _require(all(int(status["Cap" + name], 16) == 0 for name in ("Inh", "Prm", "Eff", "Bnd", "Amb")))


def _report(status="rejected", reason="identity", started=False):
    return {"status": status, "reason": reason, "started": started, "seen": 0,
            "exit_code": None, "log_tail": ""}


def _collect(process, domain, owner, output, info, report, tail_limit):
    deadline = time.monotonic() + _WALL_SECONDS
    poll = select.poll()
    poll.register(owner, select.POLLIN)
    poll.register(output, select.POLLIN)
    tail = bytearray()
    status = None
    proved = False
    output_open = True
    while True:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            report.update(status="limited", reason="wall")
            break
        events = dict(poll.poll(max(0, int(min(remaining, _POLL_SECONDS) * 1000))))
        if owner in events:
            report.update(status="cancelled", reason="owner")
            break
        if output in events:
            chunk = os.read(output, min(_PIPE_BYTES, _MAX_OUTPUT - _PIPE_BYTES - report["seen"]))
            if chunk:
                report["seen"] += len(chunk)
                tail[:] = (tail + chunk)[-tail_limit:]
                if report["seen"] == _MAX_OUTPUT - _PIPE_BYTES:
                    report.update(status="limited", reason="output")
                    break
                if info is not None and tail == _PROBE_MARK and report["seen"] == len(_PROBE_MARK):
                    _prove_guest(info, domain, process)
                    proved = True
                    report.update(status="cancelled", reason="owner")
                    break
            else:
                poll.unregister(output)
                output_open = False
        if status is None:
            waited, current = os.waitpid(process, os.WNOHANG)
            if waited:
                status = current
        if status is not None and (not output_open or not _readable(output)):
            report.update(status="completed" if status == 0 else "failed", reason="")
            break
    return tail, status, proved


def _run_parked(runtime, scratch, domain, owner, reply, verify_sources, read_artifacts, kind, proving):
    report = _report()
    with ExitStack() as pipes:
        stdin, no_input = os.pipe()
        os.close(no_input)
        _owned_fd(pipes, stdin)
        output, writer = os.pipe()
        _owned_fd(pipes, output)
        info = info_writer = None
        try:
            _require(fcntl.fcntl(writer, fcntl.F_SETPIPE_SZ, _PIPE_BYTES) == _PIPE_BYTES)
            if proving:
                info, info_writer = os.pipe()
                _owned_fd(pipes, info)
            process, gate = _park(runtime, scratch, stdin, writer, info_writer)
        finally:
            os.close(writer)
            if info_writer is not None:
                os.close(info_writer)
        status = None
        tail_limit = 512 if kind == "png" else 2048
        try:
            with gate:
                _write_control(domain, "cgroup.procs", str(process))
                _require(_readable(gate, 1) and gate.recv(2) == b"P"
                         and _control(domain, "cgroup.procs") == str(process)
                         and _control(domain, "pids.current") == "1")
                _write_all(reply, b"P\n")
                decision = os.read(owner, 1) if _readable(owner, _RELEASE_SECONDS) else b""
                if decision != b"R" or _readable(owner):
                    return _report("rejected", "stale") if decision == b"V" else _report("cancelled", "owner")
                _require(all(_control(domain, name) == value for name, value in _LIMITS.items()))
                verify_sources()
                if _readable(owner):
                    return _report("cancelled", "owner")
                gate.sendall(b"R")
                report["started"] = True
            _write_all(reply, b"L\n")
            tail, status, proved = _collect(process, domain, owner, output, info, report, tail_limit)
        finally:
            status = _kill_and_reap(domain, process, status)
        os.set_blocking(output, False)
        try:
            chunk = os.read(output, _PIPE_BYTES)
        except BlockingIOError:
            chunk = b""
        report["seen"] += len(chunk)
        report["log_tail"] = base64.b64encode((tail + chunk)[-tail_limit:]).decode("ascii")
        report["exit_code"] = os.waitstatus_to_exitcode(status)
        if report["status"] in ("completed", "failed") and int(_counters(domain, "memory.events")["oom_kill"]) > 0:
            report.update(status="limited", reason="memory")
        if proving and proved and report["exit_code"] == -signal.SIGKILL and not chunk:
            with _opened("summary.json", dir_fd=scratch) as fd:
                report["_proof"] = _read_small(fd, len(_PROBE_BLOB)) == _PROBE_BLOB
        if _readable(owner):
            report.update(status="cancelled", reason="owner")
        if not proving and report["status"] == "completed":
            try:
                fields = read_artifacts(scratch, kind)
                _require(type(fields) is dict and fields and not report.keys() & fields.keys())
                report.update(fields)
            except Exception:
                report.update(status="rejected", reason="artifact")
        return report


def _sandbox(owner, reply, inputs, program, arguments, kind, read_artifacts, library, proving):
    deadline = time.monotonic() + _PREPARE_SECONDS
    _check_syscall(_LIBC.prctl(36, 1, 0, 0, 0))  # PR_SET_CHILD_SUBREAPER
    with ExitStack() as resources:
        _owner_check(owner, deadline)
        # Check all source identities and total bytes before allocating any copies.
        revisions = tuple(_frozen_revision(fd) for fd, _ in inputs)
        _require(sum(revision[2] for revision in revisions) <= _MAX_INPUT
                 and len({revision[:2] for revision in revisions}) == len(revisions))
        frozen = tuple(_copy_frozen(resources, fd, digest, revision, owner, deadline)
                       for (fd, digest), revision in zip(inputs, revisions))
        launcher_files, runtime = _runtime(resources, program, frozen, library, arguments)
        _owner_check(owner, deadline)
        with _owned_domain() as domain:
            _private_scratch(launcher_files)
            scratch = resources.enter_context(_opened("/tmp/work", _DIR))
            _check_scratch(scratch)
            _owner_check(owner, deadline)

            def verify_sources():
                _require(all(_frozen_revision(fd) == revision for (fd, _), revision in zip(inputs, revisions)))

            return _run_parked(runtime, scratch, domain, owner, reply, verify_sources, read_artifacts, kind, proving)


def _supervisor(owner, reply, inputs, parameters, proving):
    try:
        os.setsid()  # Broker/terminal death must not take the reaper with it.
        os.chdir("/")
        os.umask(0o077)
        signal.signal(signal.SIGPIPE, signal.SIG_IGN)
        signal.signal(signal.SIGCHLD, signal.SIG_DFL)
        with _opened("/dev/null", os.O_RDWR | os.O_NOFOLLOW) as null:
            info = os.fstat(null)
            _require(stat.S_ISCHR(info.st_mode) and (os.major(info.st_rdev), os.minor(info.st_rdev)) == (1, 3))
            for fd in (0, 1, 2):
                os.dup2(null, fd)
        _close_fds({0, 1, 2, owner, reply, *(fd for fd, _ in inputs)})
        result = _sandbox(owner, reply, inputs, *parameters, proving)
    except _OwnerLost:
        result = _report("cancelled", "owner")
    except (OSError, _Refused):
        result = _report()
    except Exception:
        result = _report("unconfirmed", "")
    try:
        data = json.dumps(result, ensure_ascii=True, allow_nan=False, separators=(",", ":")).encode("ascii")
        if len(data) > _MAX_REPLY:
            raise ValueError
    except (ValueError, TypeError, RecursionError):
        result = {key: result[key] for key in _report()}
        result.update(status="rejected", reason="artifact")
        data = json.dumps(result).encode("ascii")
    # Cleanup is already complete. Bound delivery even if the broker is alive
    # but no longer draining its private reply pipe.
    os.set_blocking(reply, False)
    poll = select.poll()
    poll.register(reply, select.POLLOUT)
    pending = memoryview(data + b"\n")
    deadline = time.monotonic() + 1
    while pending and time.monotonic() < deadline:
        if poll.poll(20):
            try:
                pending = pending[os.write(reply, pending):]
            except BlockingIOError:
                continue
            except BrokenPipeError:
                break


def _cancelled(callback):
    try:
        return callback() is not False
    except Exception:
        return True


def _supervise(inputs, parameters, authorize, cancelled, *, proving=False):
    with os.scandir("/proc/self/task") as entries:
        _require(next(entries, None) is not None and next(entries, None) is None)
    with ExitStack() as pipes:
        owner, command = os.pipe()
        _owned_fd(pipes, command)
        try:
            events, reply = os.pipe()
            _owned_fd(pipes, events)
            try:
                pid = os.fork()
                if pid == 0:
                    try:
                        _supervisor(owner, reply, inputs, parameters, proving)
                    finally:
                        os._exit(0)
            finally:
                os.close(reply)
        finally:
            os.close(owner)
        result = None
        released = False
        release_sent = False
        parked = False
        stopped = False
        pending = b""
        deadline = time.monotonic() + _PREPARE_SECONDS + _RELEASE_SECONDS + _WALL_SECONDS + _REAP_SECONDS + 1
        try:
            while result is None and time.monotonic() < deadline:
                if not stopped and _cancelled(cancelled):
                    # EOF cancels both a parked and a live guest. Send Stop as
                    # well so this path does not depend on immediate pipe close.
                    try:
                        _write_all(command, b"S")
                    except BrokenPipeError:
                        pass
                    stopped = True
                if not _readable(events, _POLL_SECONDS):
                    continue
                data = os.read(events, 4096)
                if not data:
                    break
                pending += data
                if len(pending) > _MAX_REPLY + 1:
                    break
                while b"\n" in pending:
                    line, _, pending = pending.partition(b"\n")
                    if line == b"P" and not parked:
                        parked = True
                        if not stopped:
                            try:
                                allowed = authorize() is True
                            except Exception:
                                allowed = False
                            stopped = _cancelled(cancelled)
                            decision = b"S" if stopped else b"R" if allowed else b"V"
                            try:
                                _write_all(command, decision)
                                release_sent = decision == b"R"
                            except BrokenPipeError:
                                pass
                    elif line == b"L" and release_sent and not released:
                        released = True
                    elif line.startswith(b"{"):
                        result = json.loads(line)
                    else:
                        raise _Unconfirmed
        except (OSError, ValueError, _Unconfirmed):
            result = None
        finally:
            if result is None:
                try:
                    _write_all(command, b"S")
                except BrokenPipeError:
                    pass
            # Never kill the supervisor to cancel: it must empty the cgroup
            # and reap the owned process tree even when the broker is gone.
            reap_deadline = time.monotonic() + _REAP_SECONDS
            while True:
                child, status = os.waitpid(pid, os.WNOHANG)
                if child:
                    if status != 0:
                        result = None
                    break
                if time.monotonic() >= reap_deadline:
                    result = None
                    break
                time.sleep(0.005)
        if result is None or (released and not result["started"]):
            return _report("unconfirmed", "", release_sent)
        if result["status"] != "unconfirmed" and not proving and _cancelled(cancelled):
            result = {key: result[key] for key in _report()}
            result.update(status="cancelled", reason="owner")
        return result


def _supported():
    return (sys.platform == "linux" and os.uname().machine == "x86_64"
            and struct.calcsize("P") == 8 and os.getuid() == os.geteuid() != 0
            and os.getgid() == os.getegid() and os.execve in os.supports_fd)


def probe():
    """Run a fixed isolation/termination check for a fresh Work opt-in."""
    global _proved_in, _cleanup_unconfirmed
    _proved_in = None
    if _cleanup_unconfirmed or not _supported():
        return {}
    try:
        with ExitStack() as resources:
            snapshot = _sealed(resources, _PROBE_INPUT)
            with _opened(f"/proc/self/fd/{snapshot}", os.O_RDONLY) as reader:
                inputs = ((reader, hashlib.sha256(_PROBE_INPUT).hexdigest()),)
                parameters = (_PROBE_PROGRAM,
                              ("-c", "literal $*; whitespace"), "json", None, b"ready = True\n")
                result = _supervise(inputs, parameters, lambda: True, lambda: False, proving=True)
        if result["status"] == "unconfirmed":
            _cleanup_unconfirmed = True
        if result.get("_proof") is True and result["status"] == "cancelled" and result["started"]:
            _proved_in = os.getpid()
            return {"version": VERSION, "tools": list(_TOOLS)}
    except (OSError, _Refused, _Unconfirmed, ValueError):
        pass
    return {}


def _valid_text(text, limit):
    return (type(text) is bytes and 0 < len(text) <= limit and b"\0" not in text
            and "\ufffd" not in text.decode("utf-8"))


def run(input_fd, sha256, program, arguments, output_kind, authorize, cancelled, read_artifacts, library=None):
    """Run with one reviewed frozen revision at /inputs/0."""
    return run_inputs(((input_fd, sha256),), program, arguments, output_kind, authorize, cancelled,
                      read_artifacts, library)


def run_inputs(inputs, program, arguments, output_kind, authorize, cancelled, read_artifacts, library=None):
    """Run with ordered (fd, digest) pairs, after the broker authorizes the parked child."""
    global _cleanup_unconfirmed
    if _cleanup_unconfirmed:
        return _report("unconfirmed", "")
    if _proved_in != os.getpid():
        return _report()
    try:
        _require(type(inputs) in (list, tuple) and 1 <= len(inputs) <= _MAX_INPUTS
                 and _valid_text(program, 8192)
                 and type(arguments) is list and len(arguments) <= 8
                 and type(output_kind) is str and output_kind in ("json", "png")
                 and callable(authorize) and callable(cancelled) and callable(read_artifacts)
                 and (library is None or _valid_text(library, 64 * 1024)))
        approved = []
        for entry in inputs:
            _require(type(entry) in (list, tuple) and len(entry) == 2)
            fd, digest = entry
            _require(type(fd) is int and fd >= 3 and type(digest) is str
                     and re.fullmatch(r"[0-9a-f]{64}", digest))
            approved.append((fd, digest))
        literal = []
        for argument in arguments:
            _require(type(argument) is str and "\0" not in argument and "\ufffd" not in argument)
            encoded = argument.encode("utf-8")
            _require(len(encoded) <= 256)
            literal.append(encoded)
        if _cancelled(cancelled):
            return _report("cancelled", "owner")
        parameters = (program, tuple(literal), output_kind, read_artifacts, library)
        result = _supervise(tuple(approved), parameters, authorize, cancelled)
    except (OSError, _Refused, ValueError):
        return _report()
    except _Unconfirmed:
        result = _report("unconfirmed", "")
    if result["status"] == "unconfirmed":
        _cleanup_unconfirmed = True
    return result
