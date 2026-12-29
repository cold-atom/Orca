#!/usr/bin/env python3
"""Exercise the production runtime using synthetic files and pre-existing delegation."""

import argparse
import base64
from contextlib import ExitStack, closing, contextmanager
import errno
import fcntl
import hashlib
import io
import json
import os
from pathlib import Path
import select
import signal
import stat
import struct
import tempfile
import time
import types
from unittest.mock import patch
import wave
import zipfile
import zlib


SOURCE = Path(__file__).resolve().parents[1] / "addons/orca/native/isolated_runtime.py"
RECORDING = bytes.fromhex("4f52434103000c0000000400110000000900150000000300")
SUMMARY = {"count": 3, "frame": 17, "max_value": 9}
HELD = b"private disposable bytes"
LOUD = b"running Python\n"


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def load_runtime():
    module = types.ModuleType("orca_test_runtime")
    exec(compile(SOURCE.read_bytes(), str(SOURCE), "exec"), module.__dict__)
    # Observe only this driver's leaves, even while editor jobs run next door.
    module._DOMAIN_PREFIX = "orca-isolated-test-" + os.urandom(8).hex() + "-"
    return module


@contextmanager
def snapshot(root, blocks, *, keep_writer=False):
    fd = os.open(root, os.O_TMPFILE | os.O_EXCL | os.O_RDWR | os.O_CLOEXEC, 0o600)
    digest = hashlib.sha256()
    try:
        for block in blocks:
            require(os.write(fd, block) == len(block), "Could not write the synthetic snapshot")
            digest.update(block)
        os.fchmod(fd, 0o400)
        reader = os.open(f"/proc/self/fd/{fd}", os.O_RDONLY | os.O_CLOEXEC)
        try:
            if not keep_writer:
                os.close(fd)
                fd = None
            yield reader, digest.hexdigest(), fd
        finally:
            os.close(reader)
    finally:
        if fd is not None:
            os.close(fd)


def png_chunk(kind, payload):
    return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind + payload))


PNG = (b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0))
       + png_chunk(b"IDAT", zlib.compress(b"\x00\xcc\x42\x18")) + png_chunk(b"IEND", b""))


def read_artifacts(fd, kind):
    # This driver validates its own fixtures. Product artifact validation is
    # covered separately; this also checks the runner's callback boundary.
    names = ("summary.json", "preview.png") if kind == "png" else ("summary.json",)
    require(set(os.listdir(fd)) == set(names), "Unexpected scratch contents")
    values = {}
    for name in names:
        child = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
        try:
            st = os.fstat(child)
            require(stat.S_ISREG(st.st_mode) and st.st_nlink == 1 and st.st_size <= 1024, "Invalid fixture output")
            values[name] = os.read(child, 1025)
        finally:
            os.close(child)
    result = {"summary": json.loads(values["summary.json"])}
    if kind == "png":
        require(values["preview.png"] == PNG, "Preview changed")
        result.update(preview_png=base64.b64encode(PNG).decode(), preview_sha256=hashlib.sha256(PNG).hexdigest())
    return result


def tail(report):
    return base64.b64decode(report["log_tail"], validate=True)


def checked(report, status, reason="", *, started=True):
    require(report["status"] == status and report["reason"] == reason and report["started"] == started,
            f"Expected {status}/{reason} with started={started}: {report}, tail={tail(report)!r}")
    require(0 <= len(tail(report)) <= min(report["seen"], 2048) and report["seen"] <= 1024**2, "Unbounded log")
    if status != "completed":
        require("summary" not in report and "preview_png" not in report, "Leaked an uncompleted artifact")
    return report


def run(runtime, frozen, program, arguments=None, *, authorize=lambda: True, cancelled=lambda: False,
        kind="json", library=None, reader=read_artifacts):
    fd, digest, _ = frozen
    return runtime.run(fd, digest, program, [] if arguments is None else arguments, kind,
                        authorize, cancelled, reader, library)


def run_inputs(runtime, frozen, program, arguments=None, *, authorize=lambda: True, cancelled=lambda: False):
    inputs = [(fd, digest) for fd, digest, _ in frozen]
    return runtime.run_inputs(inputs, program, [] if arguments is None else arguments, "json",
                              authorize, cancelled, read_artifacts)


def member_pids(domain):
    try:
        return [int(pid) for pid in (domain / "cgroup.procs").read_text().split()]
    except FileNotFoundError:
        return []


def wait_until(condition, seconds, message):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        value = condition()
        if value:
            return value
        time.sleep(0.005)
    raise AssertionError(message)


def guest_running(domain):
    for pid in member_pids(domain):
        try:
            if Path(f"/proc/{pid}/comm").read_bytes() != b"python3\n":
                continue
            status = Path(f"/proc/{pid}/status").read_text()
            if any(line.startswith("NSpid:") and line.split()[-1] == "1" for line in status.splitlines()):
                return True
        except FileNotFoundError:
            pass
    return False


def no_launch(runtime, root):
    calls = []

    def authorize():
        calls.append(True)
        return True

    with snapshot(root, (RECORDING,)) as frozen:
        checked(run(runtime, frozen, b"raise AssertionError", authorize=authorize), "rejected", "identity", started=False)
    require(not calls, "Run asked for authorization before a successful probe")
    with patch.object(runtime, "_LAUNCHER", (str(root / "absent-bwrap"), 0, "0" * 64)):
        require(runtime.probe() == {}, "Probe advertised an absent launcher")
    with patch.object(runtime, "_CGROUP_ROOT", str(root)):
        require(runtime.probe() == {}, "Probe accepted a non-cgroup filesystem")
    print("PASS unavailable runtime: run before opt-in, missing launcher, missing cgroup v2")


def check_release_and_identity(runtime, root, domains):
    calls = []

    def parked():
        active = domains()
        require(len(active) == 1 and len(member_pids(active[0])) == 1, "No uniquely parked launcher")
        limits = {
            "cpu.max": "100000 100000", "cpu.max.burst": "0", "pids.max": "8",
            "memory.max": "268435456", "memory.swap.max": "0", "memory.oom.group": "1",
        }
        require(all((active[0] / name).read_text().strip() == value for name, value in limits.items()),
                "Cgroup limits not enforced before authorization")
        calls.append(True)
        return False

    def mark_authorization():
        calls.append(False)
        return True

    with snapshot(root, (RECORDING,)) as frozen:
        program = b"raise AssertionError('this program must not start')"
        checked(run(runtime, frozen, program, authorize=parked), "rejected", "stale", started=False)
        require(calls == [True], "Fresh authorization was not requested exactly once after parking")
        calls.clear()
        checked(run(runtime, frozen, program, authorize=None), "rejected", "identity", started=False)
        checked(run(runtime, frozen, program, cancelled=None), "rejected", "identity", started=False)
        checked(run(runtime, frozen, program, authorize=mark_authorization, cancelled=lambda: True),
                "cancelled", "owner", started=False)
        incorrect = (frozen[0], "0" * 64, None)
        checked(run(runtime, incorrect, program, authorize=mark_authorization),
                "rejected", "identity", started=False)
        # An incomplete controller set or missing kill control must deny Run
        # before authorizing the parked executable, even after a good probe.
        normal_write = runtime._write_control
        for control in ("memory.swap.max", "cgroup.kill"):
            def missing(directory, name, value):
                if name == control:
                    raise FileNotFoundError(errno.ENOENT, "test control unavailable")
                return normal_write(directory, name, value)

            with patch.object(runtime, "_write_control", missing):
                checked(run(runtime, frozen, program, authorize=mark_authorization),
                        "rejected", "identity", started=False)
        with patch.object(runtime, "_INTERPRETER", (*runtime._INTERPRETER[:2], "0" * 64)):
            checked(run(runtime, frozen, program, authorize=mark_authorization),
                    "rejected", "identity", started=False)
        require(not calls and not domains(), "Missing controls reached authorization or left a domain")

        def cancel_at_release():
            calls.append(True)
            return True

        checked(run(runtime, frozen, program, authorize=cancel_at_release, cancelled=lambda: bool(calls)),
                "cancelled", "owner", started=False)
        require(calls == [True], "Stop-after-PARKED control did not reach the fresh handshake")
        calls.clear()

    with snapshot(root, (RECORDING,), keep_writer=True) as frozen:
        rw = (frozen[2], frozen[1], None)
        checked(run(runtime, rw, program, authorize=mark_authorization), "rejected", "identity", started=False)
        require(not calls, "Writable descriptor reached the release boundary")

        def change_after_approval():
            calls.append(True)
            require(os.pwrite(frozen[2], b"X", 0) == 1, "Could not mutate test alias")
            return True

        checked(run(runtime, frozen, program, authorize=change_after_approval),
                "rejected", "identity", started=False)
        require(calls == [True], "Stale frozen inode was not tested at release")
    require(not domains(), "Parked job cgroup persisted")
    print("PASS parked authorization, Stop before release, altered/writable input, and missing controls fail closed")


def check_multi_input_rejection(runtime, root, domains):
    calls = []
    program = b"raise AssertionError('invalid inputs must not reach the guest')"

    def mark_authorization():
        calls.append(True)
        return True

    with snapshot(root, (b"first",)) as first, snapshot(root, (b"second",), keep_writer=True) as second:
        missing = fcntl.fcntl(second[0], fcntl.F_DUPFD_CLOEXEC, 64)
        os.close(missing)
        with os.fdopen(os.dup(second[0]), "rb") as alias:
            for invalid in ((first, (missing, second[1], None)), (first, first),
                            (second, (alias.fileno(), second[1], None)),
                            (first, (second[2], second[1], None)), (first,) * 5):
                checked(run_inputs(runtime, invalid, program, authorize=mark_authorization),
                        "rejected", "identity", started=False)
        require(os.pwrite(second[2], b"X", 0) == 1, "Could not tamper with the second synthetic input")
        checked(run_inputs(runtime, (first, second), program, authorize=mark_authorization),
                "rejected", "identity", started=False)
        require(not calls and not domains(), "Invalid multi-input set reached authorization or left a domain")

        def change_second_at_release():
            active = domains()
            require(len(active) == 1 and len(member_pids(active[0])) == 1, "The multi-input guest was not parked")
            require(os.pwrite(second[2], b"Y", 0) == 1, "Could not change the second input at release")
            calls.append(True)
            return True

        changed = (second[0], hashlib.sha256(b"Xecond").hexdigest(), None)
        checked(run_inputs(runtime, (first, changed), program, authorize=change_second_at_release),
                "rejected", "identity", started=False)
        require(calls == [True] and not domains(), "The changed second input was not tested at the parked boundary")
    print("PASS missing, duplicate, writable, tampered and changed-at-release second input denied")


ORDERED_INPUTS = b"""import errno, json, os, sys

assert not os.listdir('/work')
assert os.listdir('/fixture') == ['program']
names = [str(index) for index in range(len(sys.argv) - 1)]
assert sorted(os.listdir('/inputs')) == names
assert os.statvfs('/inputs').f_flag & os.ST_RDONLY
observed = []
for name in names:
    path = '/inputs/' + name
    assert os.statvfs(path).f_flag & os.ST_RDONLY
    with open(path, 'r', encoding='ascii') as data:
        observed.append(data.read())
assert observed == sys.argv[1:]
for fd in range(3, 256):
    try:
        os.fstat(fd)
    except OSError as error:
        assert error.errno == errno.EBADF
    else:
        raise AssertionError('inherited input or editor descriptor')
with open('summary.json', 'w', encoding='utf-8') as out:
    json.dump({'order': observed}, out)
"""


def check_ordered_inputs(runtime, root, domains):
    with ExitStack() as resources:
        values = ["one", "two", "", "four"]
        frozen = [resources.enter_context(snapshot(root, (value.encode("ascii"),))) for value in values]
        for order in ((2, 0), (3, 1, 0, 2), (0, 3)):
            expected = [values[index] for index in order]
            inputs = [frozen[index] for index in order]
            report = checked(run_inputs(runtime, inputs, ORDERED_INPUTS, expected), "completed")
            require(report["summary"] == {"order": expected} and not domains(),
                    "Multi-input mount order changed or cleanup failed")
    print("PASS two and four ordered read-only paths, no extra input paths or descriptors, fresh scratch for each job")


def check_multi_input_size(runtime, root, domains):
    chunk = b"z" * 1024**2
    calls = []

    def mark_authorization():
        calls.append(True)
        return True

    program = b"""import json, os

assert sorted(os.listdir('/inputs')) == ['0', '1']
sizes = [os.stat('/inputs/' + str(i)).st_size for i in range(2)]
assert sizes == [64 * 1024**2, 64 * 1024**2]
for i in range(2):
    with open('/inputs/' + str(i), 'rb') as data:
        data.seek(-1, 2)
        assert data.read() == b'z'
with open('summary.json', 'w', encoding='utf-8') as out:
    json.dump({'bytes': sum(sizes)}, out)
"""
    with snapshot(root, (chunk,) * 64) as first, snapshot(root, (chunk,) * 64) as second, \
            snapshot(root, (b"z",)) as extra:
        report = checked(run_inputs(runtime, (first, second), program), "completed")
        require(report["summary"] == {"bytes": 128 * 1024**2} and not domains(),
                "Exactly 128 MiB of multi-input data did not settle")
        checked(run_inputs(runtime, (first, second, extra), program, authorize=mark_authorization),
                "rejected", "identity", started=False)
        require(not calls and not domains(), "Over-limit combined bytes reached authorization or left a domain")
    print("PASS multi-input total of 128 MiB accepted; 128 MiB plus one byte denied before authorization")


DEPENDENCY = b"""import itertools, io, struct, sys, warnings

def decode(data):
    reader = io.BytesIO(data)
    assert reader.read(4) == b'ORCA' and sys.flags.isolated
    count, = struct.unpack('<H', reader.read(2))
    records = list(itertools.islice(struct.iter_unpack('<IH', reader.read()), count))
    with warnings.catch_warnings(record=True) as notices:
        warnings.warn('synthetic parser', UserWarning)
    assert len(notices) == 1
    frame, value = max(records, key=lambda pair: pair[1])
    return dict(count=count, frame=frame, max_value=value)
""" + b"#" * 34260

READ_RECORDING = b"""import os, sys, json

assert sys.argv[1:6] == ['-c', '', 'a ;$* b', 'caf\\u00e9', '--']
assert sys.flags.isolated and sys.flags.no_site and sys.flags.dont_write_bytecode
assert os.read(0, 1) == b''
assert 'site' not in sys.modules and '/fixture' not in sys.path and '/work' not in sys.path
assert sorted(os.listdir('/')) == ['fixture', 'inputs', 'lib', 'lib64', 'usr', 'work']
assert dict(os.environ) in ({}, {'PWD': '/work'})
assert os.listdir('/inputs') == ['0'] and os.statvfs('/inputs/0').f_flag & os.ST_RDONLY
for path in sys.argv[7:]:
    assert not os.path.lexists(path), path
assert not os.path.lexists(os.path.join(os.path.dirname(sys.argv[7]), 'sibling'))
try:
    os.fstat(int(sys.argv[6]))
except OSError:
    pass
else:
    raise AssertionError('inherited editor credential descriptor')
sys.path.append('/fixture')
from dependency import decode
with open('summary.json', 'w', encoding='utf-8') as out:
    json.dump(decode(open('/inputs/0', 'rb').read()), out)
if sys.argv[-1] == 'png':
    with open('preview.png', 'wb') as out:
        out.write(bytes.fromhex('""" + PNG.hex().encode() + b"""'))
os.write(1, b'validated stdout\\n')
os.write(2, b'validated stderr\\n')
"""


def check_real_python(runtime, root, domains):
    def read_after_reap(fd, kind):
        active = domains()
        require(len(active) == 1 and not member_pids(active[0])
                and (active[0] / "pids.current").read_text().strip() == "0"
                and "populated 0" in (active[0] / "cgroup.events").read_text(),
                "Artifact read preceded domain reap")
        return read_artifacts(fd, kind)

    paths = [root / name for name in ("sibling", "project", "vault")]
    for file in paths:
        file.write_bytes(HELD)
    source = root / "selected"
    source.write_bytes(RECORDING)
    with source.open("rb") as selected, snapshot(root, iter(lambda: selected.read(4096), b"")) as frozen:
        source.write_bytes(b"replacement")
        with paths[-1].open("rb") as secret:
            fd = fcntl.fcntl(secret.fileno(), fcntl.F_DUPFD, 180)
            try:
                os.set_inheritable(fd, True)
                arguments = ["-c", "", "a ;$* b", "café", "--", str(fd), str(paths[1]), str(paths[2])]
                with patch.dict(os.environ, {"ORCA_TEST_SECRET": "disposable", "PYTHONHOME": str(root),
                                             "PYTHONPATH": str(root), "HOME": str(root)}):
                    report = checked(run(runtime, frozen, READ_RECORDING, arguments,
                                         library=DEPENDENCY, reader=read_after_reap), "completed")
                require(report["summary"] == SUMMARY and report["exit_code"] == 0
                        and tail(report) == b"validated stdout\nvalidated stderr\n", "Unexpected recording receipt")
                preview = checked(run(runtime, frozen, READ_RECORDING, [*arguments[:-1], "png"],
                                      library=DEPENDENCY, kind="png"), "completed")
                require(base64.b64decode(preview["preview_png"]) == PNG and preview["summary"] == SUMMARY,
                        "Unexpected preview receipt")
            finally:
                os.close(fd)
        report = checked(run(runtime, frozen, b"print('local error', flush=True)\nraise SystemExit(7)\n"), "failed")
        require(report["exit_code"] == 7 and tail(report) == b"local error\n", "Nonzero exit evidence lost")
        checked(run(runtime, frozen, b"open('summary.json', 'w').write('not json')"), "rejected", "artifact")
    require(source.read_bytes() == b"replacement" and all(p.read_bytes() == HELD for p in paths)
            and not domains() and not (root / "summary.json").exists(), "Synthetic files or cgroups changed")
    print("PASS pinned Python, frozen original bytes, literal Unicode argv, optional module, JSON/PNG and private diagnostics")


READ_ZIP = b"""import json, os, threading, zipfile

assert os.statvfs('/inputs/0').f_flag & os.ST_RDONLY
assert zipfile.is_zipfile('/inputs/0')
assert zipfile.bz2 is None and zipfile.lzma is None
try:
    threading.Thread(target=lambda: None).start()
except RuntimeError:
    pass
else:
    raise AssertionError('zipfile helper activated native threads')
with zipfile.ZipFile('/inputs/0', 'r') as archive:
    assert archive.testzip() is None
    assert [item.compress_type for item in archive.infolist()] == [zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED]
    with archive.open('notes.txt') as entry:
        assert entry.read() == b'fixture'
    rows = (zipfile.Path(archive) / 'data' / 'telemetry.csv').read_text(encoding='utf-8').splitlines()
    with open('summary.json', 'w', encoding='utf-8') as out:
        json.dump({'rows': len(rows), 'header': rows[0]}, out)
"""

READ_WAVE = b"""import json, os, struct, wave

assert os.statvfs('/inputs/0').f_flag & os.ST_RDONLY
with wave.open('/inputs/0', 'rb') as audio:
    assert (audio.getnchannels(), audio.getsampwidth(), audio.getcomptype()) == (2, 2, 'NONE')
    audio.setpos(1)
    values = struct.unpack('<hh', audio.readframes(1))
    with open('summary.json', 'w', encoding='utf-8') as out:
        json.dump({'frames': audio.getnframes(), 'rate': audio.getframerate(), 'sample': values}, out)
"""


READ_SHA256 = b"""import hashlib, json, os

assert os.statvfs('/inputs/0').f_flag & os.ST_RDONLY
with open('/inputs/0', 'rb') as snapshot:
    digest = hashlib.file_digest(snapshot, 'sha256').hexdigest()
with open('summary.json', 'w', encoding='utf-8') as out:
    json.dump({'sha256': digest}, out)
"""


READ_XML = b"""import binascii, json, zipfile
from xml.etree import ElementTree

namespaces = {'s': 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'}
with zipfile.ZipFile('/inputs/0') as archive:
    with archive.open('xl/worksheets/sheet1.xml') as part:
        worksheet = ElementTree.parse(part)
    row = worksheet.find(".//s:row[@r='7']", namespaces)
    player = row.findtext("s:c[@r='B7']/s:is/s:t", namespaces=namespaces)
    score = int(row.findtext("s:c[@r='C7']/s:v", namespaces=namespaces))
    with archive.open('malformed.xml') as part:
        try:
            ElementTree.parse(part)
        except ElementTree.ParseError:
            pass
        else:
            raise AssertionError('Malformed XML was accepted')
    pixel = binascii.hexlify(archive.read('layers/pixel.rgba')).decode('ascii')
with open('summary.json', 'w', encoding='utf-8') as out:
    json.dump({'player': player, 'score': score, 'pixel': pixel}, out)
"""


READ_SQLITE = b"""import errno, fcntl, json, os, sqlite3
from contextlib import closing

assert os.listdir('/inputs') == ['0'] and os.statvfs('/inputs/0').f_flag & os.ST_RDONLY
with open('/inputs/0', 'rb') as snapshot:
    try:
        fcntl.lockf(snapshot, fcntl.LOCK_SH | fcntl.LOCK_NB)
    except PermissionError as error:
        assert error.errno == errno.EPERM, error
    else:
        raise AssertionError('File locking was allowed')

with closing(sqlite3.connect('file:/inputs/0?mode=ro&immutable=1', uri=True)) as database:
    scores = database.execute(
        'SELECT player, SUM(points) AS total FROM scores WHERE stage = ? '
        'GROUP BY player ORDER BY total DESC, player', (2,)
    ).fetchall()
    try:
        database.execute('UPDATE scores SET points = 0')
    except sqlite3.OperationalError as error:
        assert error.sqlite_errorcode == sqlite3.SQLITE_READONLY, error
    else:
        raise AssertionError('SQLite accepted a write to the frozen input')
assert os.listdir('/inputs') == ['0'] and not os.listdir('/work')
with open('summary.json', 'w', encoding='utf-8') as out:
    json.dump({'scores': scores}, out)
"""


def check_sqlite_snapshot(runtime, root):
    import sqlite3

    path = root / "scores.sqlite"
    expected = {"scores": [["Bryn", 32], ["Ada", 23]]}
    with closing(sqlite3.connect(path)) as database:
        require(database.execute("PRAGMA journal_mode=DELETE").fetchone() == ("delete",),
                "Could not set rollback journal mode for the standalone fixture")
        database.executescript("""
            CREATE TABLE scores (player TEXT, stage INTEGER, points INTEGER);
            INSERT INTO scores VALUES ('Ada', 1, 7), ('Ada', 2, 12), ('Ada', 2, 11), ('Bryn', 2, 32);
        """)
        standalone = path.read_bytes()
        with snapshot(root, (standalone,)) as frozen:
            report = checked(run(runtime, frozen, READ_SQLITE), "completed")
            require(report["summary"] == expected, "Wrong immutable SQLite query result")
        require(path.read_bytes() == standalone and not any(root.glob("scores.sqlite-*")),
                "Standalone fixture changed or had a journal sidecar")

        # The snapshot contains only the main file. A transaction only in the
        # source WAL must not be mistaken for content of the frozen input.
        require(database.execute("PRAGMA journal_mode=WAL").fetchone() == ("wal",),
                "Could not set WAL mode for the sidecar fixture")
        database.execute("PRAGMA wal_autocheckpoint=0")
        database.execute("INSERT INTO scores VALUES ('Ada', 2, 100)")
        database.commit()
        wal = root / "scores.sqlite-wal"
        wal_bytes = wal.read_bytes()
        require(len(wal_bytes) > 32 and database.execute(
            "SELECT SUM(points) FROM scores WHERE player = 'Ada' AND stage = 2"
        ).fetchone() == (123,), "The host database did not observe the WAL-only transaction")
        main_bytes = path.read_bytes()
        with snapshot(root, (main_bytes,)) as frozen:
            report = checked(run(runtime, frozen, READ_SQLITE), "completed")
            require(report["summary"] == expected, "The single-file snapshot did not show just the main database")
        require(path.read_bytes() == main_bytes and wal.read_bytes() == wal_bytes,
                "The sandbox changed the source database or its WAL")


def check_pinned_formats(runtime, root, domains):
    with io.BytesIO() as blob:
        with zipfile.ZipFile(blob, "w") as archive:
            archive.writestr("notes.txt", b"fixture", compress_type=zipfile.ZIP_STORED)
            rows = b"frame,value\n" + b"17,9\n" * 1024
            archive.writestr("data/telemetry.csv", rows, compress_type=zipfile.ZIP_DEFLATED)
        with snapshot(root, (blob.getvalue(),)) as frozen:
            report = checked(run(runtime, frozen, READ_ZIP), "completed")
            require(report["summary"] == {"rows": 1025, "header": "frame,value"}, "Wrong ZIP data")

    with io.BytesIO() as blob:
        with wave.open(blob, "wb") as audio:
            audio.setnchannels(2)
            audio.setsampwidth(2)
            audio.setframerate(8000)
            audio.writeframes(struct.pack("<hhhh", -10, 11, 12, -13))
        with snapshot(root, (blob.getvalue(),)) as frozen:
            report = checked(run(runtime, frozen, READ_WAVE), "completed")
            require(report["summary"] == {"frames": 2, "rate": 8000, "sample": [12, -13]}, "Wrong PCM WAVE data")

    with snapshot(root, (bytes(range(256)) * 1024, b"\x00orca\xff")) as frozen:
        report = checked(run(runtime, frozen, READ_SHA256), "completed")
        require(report["summary"] == {"sha256": "20121cde700a812845877c80dcaedb137dee7eaba01b331bf848d908a31064a6"},
                "Wrong SHA-256 for frozen bytes")

    with io.BytesIO() as blob:
        with zipfile.ZipFile(blob, "w", compression=zipfile.ZIP_DEFLATED) as archive:
            archive.writestr("xl/worksheets/sheet1.xml", """<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData><row r="7">
    <c r="B7" t="inlineStr"><is><t>Zoë</t></is></c>
    <c r="C7"><v>19</v></c>
  </row></sheetData>
</worksheet>""")
            archive.writestr("malformed.xml", "<worksheet><row></worksheet>")
            archive.writestr("layers/pixel.rgba", bytes.fromhex("cc4218ff"))
        with snapshot(root, (blob.getvalue(),)) as frozen:
            report = checked(run(runtime, frozen, READ_XML), "completed")
            require(report["summary"] == {"player": "Zoë", "score": 19, "pixel": "cc4218ff"},
                    "Wrong namespaced worksheet or binary pixel data")

    check_sqlite_snapshot(runtime, root)
    require(not domains(), "Format tests left an owned cgroup")
    print("PASS frozen ZIP/PCM WAVE, SHA-256, OOXML and malformed XML, binascii pixel, immutable SQLite and WAL scope")


DISK = b"""import errno, json, os

data = b'x' * (1024**2)
with open('fill', 'wb', buffering=0) as stream:
    total = 0
    try:
        while True:
            total += stream.write(data)
    except OSError as e:
        assert e.errno == errno.ENOSPC and total == 32 * 1024**2
os.unlink('fill')
names = []
try:
    for i in range(129):
        name = 'file-%d' % i
        open(name, 'xb').close()
        names.append(name)
except OSError as e:
    assert e.errno == errno.ENOSPC and 1 < len(names) < 128
else:
    raise AssertionError('inode quota missing')
for name in names:
    os.unlink(name)
with open('summary.json', 'w') as out:
    json.dump({'limited': True}, out)
"""

LONG_JOB = b"""import time
with open('scratch-marker', 'wb') as marker:
    marker.write(b'private scratch')
print('running Python', flush=True)
time.sleep(60)
"""


def check_limits(runtime, root, domains):
    with snapshot(root, (RECORDING,)) as frozen:
        disk = checked(run(runtime, frozen, DISK), "completed")
        require(disk["summary"] == {"limited": True}, "Scratch disk/inode quotas were not exercised")
        checked(run(runtime, frozen, b"bytearray(300 * 1024**2)"), "limited", "memory")
        flood = b"import os\nwhile True:\n    os.write(1, b'x' * 4096)\n    os.write(2, b'y' * 4096)\n"
        output = checked(run(runtime, frozen, flood), "limited", "output")
        require(1024**2 - 4096 <= output["seen"] <= 1024**2 and len(tail(output)) == 2048, "Output cutoff failed")

        ready_since = None

        def stop_live():
            nonlocal ready_since
            paths = domains()
            if ready_since is None and paths and guest_running(paths[0]):
                ready_since = time.monotonic()
            return ready_since is not None and time.monotonic() - ready_since >= 0.1

        with snapshot(root, (HELD,)) as second:
            stopped = checked(run_inputs(runtime, (frozen, second), LONG_JOB, cancelled=stop_live),
                              "cancelled", "owner")
        require(stopped["exit_code"] == -signal.SIGKILL and tail(stopped) == LOUD and not domains(),
                "Stop failed to kill and reap live Python after output")
        start = time.monotonic()
        limited = checked(run(runtime, frozen, LONG_JOB), "limited", "wall")
        require(10 <= time.monotonic() - start <= 14 and tail(limited) == LOUD and not domains(), "Wall deadline failed")

    # Exercise the real byte limit as well as the 24-byte control. Only a
    # bounded slice is read by Python so the leaf stays below memory.max.
    data = b"r" * (1024**2)
    with snapshot(root, (data for _ in range(128))) as frozen:
        program = b"""with open('/inputs/0', 'rb') as data:
    assert data.seek(0, 2) == 128 * 1024**2
    data.seek(-3, 2)
    assert data.read() == b'rrr'
with open('summary.json', 'w') as out:
    out.write('{"large": true}')
"""
        completed = checked(run(runtime, frozen, program), "completed")
        require(completed["summary"] == {"large": True} and not domains(), "128 MiB input did not settle")
    print("PASS disk, inode, memory, output and wall bounds, live Stop, 128 MiB frozen input")


def check_crash(runtime, root, domains, phase):
    ready, notify = os.pipe()
    owner = os.fork()
    if owner == 0:
        try:
            os.close(ready)
            if phase == "editor":
                parent = os.getpid()
                child = os.fork()
                if child != 0:
                    os.close(notify)
                    os.waitpid(child, 0)
                    os._exit(0)
                runtime._check_syscall(runtime._LIBC.prctl(1, signal.SIGKILL, 0, 0, 0))  # broker's parent-death rule
                if os.getppid() != parent:
                    os._exit(1)

            def authorize():
                os.write(notify, b"P")
                if phase == "parked":
                    time.sleep(5)
                return True

            require(bool(runtime.probe()), "Crash fixture failed to opt in")
            with snapshot(root, (RECORDING,)) as frozen:
                run(runtime, frozen, LONG_JOB, authorize=authorize)
        finally:
            os._exit(1)
    os.close(notify)
    killed = False
    try:
        require(select.select([ready], [], [], 6)[0] and os.read(ready, 1) == b"P", "Crash fixture never parked")
        active = wait_until(domains, 1, "Crash fixture has no cgroup")
        require(len(active) == 1, "Crash fixture should own exactly one cgroup")
        domain = active[0]
        if phase == "parked":
            require(len(member_pids(domain)) == 1, "The job was released before authorization")
        else:
            wait_until(lambda: guest_running(domain), 2, "Crash fixture did not start the guest")
        owned = member_pids(domain)
        start = time.monotonic()
        os.kill(owner, signal.SIGKILL)
        killed = True
        wait_until(lambda: not domain.exists(), 2, "Crash left the dedicated cgroup behind")
        require(all(not Path(f"/proc/{pid}").exists() for pid in owned), "An owned guest task survived cleanup")
        print(f"PASS {phase} SIGKILL: processes and cgroup gone in {(time.monotonic() - start) * 1000:.0f} ms")
    finally:
        os.close(ready)
        if not killed:
            os.kill(owner, signal.SIGKILL)
        # Reap only processes adopted by this standalone test's subreaper.
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline:
            try:
                pid, _ = os.waitpid(-1, os.WNOHANG)
            except ChildProcessError:
                break
            if not pid:
                time.sleep(0.005)
        else:
            raise AssertionError("Crash test left a supervisor unreaped")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--require-runtime", action="store_true", help="Fail if the exact pinned runtime is unavailable")
    args = parser.parse_args()
    runtime = load_runtime()
    with tempfile.TemporaryDirectory(prefix="orca-ga9-runtime-") as directory:
        root = Path(directory)
        no_launch(runtime, root)
        manifest = runtime.probe()
        if not manifest:
            require(not args.require_runtime, "Exact runtime probe failed on this host")
            print("SKIP real jobs: exact platform, pins, namespace controls or existing cgroup delegation unavailable")
            return
        require(manifest == {"version": "3.12.3", "tools": ["python3", "base64", "binascii", "csv", "hashlib",
                                                            "io", "json", "math", "re", "sqlite3",
                                                            "struct", "sys", "wave", "xml", "zipfile", "zlib"]},
                "Unexpected runtime inventory")
        parent_fd = runtime._delegated_ancestor()
        try:
            ancestor = Path(os.readlink(f"/proc/self/fd/{parent_fd}"))
        finally:
            os.close(parent_fd)
        controllers = (ancestor / "cgroup.subtree_control").read_bytes()

        def domains():
            return list(ancestor.glob(runtime._DOMAIN_PREFIX + "*"))

        with patch.object(runtime, "_seccomp", lambda: b""):
            require(runtime.probe() == {} and not domains(), "Probe advertised Python without a working filter")
        require(runtime.probe() == manifest, "A fresh trusted probe failed")
        print("PASS live probe verified namespaces, mounts, clean descriptors, Python imports, seccomp, cgroup kill and reap")
        check_release_and_identity(runtime, root, domains)
        check_multi_input_rejection(runtime, root, domains)
        check_real_python(runtime, root, domains)
        check_pinned_formats(runtime, root, domains)
        check_limits(runtime, root, domains)
        check_ordered_inputs(runtime, root, domains)
        check_multi_input_size(runtime, root, domains)
        runtime._check_syscall(runtime._LIBC.prctl(36, 1, 0, 0, 0))  # PR_SET_CHILD_SUBREAPER
        for phase in ("parked", "broker", "editor"):
            check_crash(runtime, root, domains, phase)
        require(not domains() and (ancestor / "cgroup.subtree_control").read_bytes() == controllers,
                "Temporary cgroup remains or the delegated ancestor's controller state changed")
    print("isolated_runtime_test: PASS")


if __name__ == "__main__":
    main()
