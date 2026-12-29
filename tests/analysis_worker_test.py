"""Exercise the exact native analysis companion and embedded CPython through its editor protocol."""

from __future__ import annotations

import argparse
import base64
import errno
import hashlib
import json
import os
from pathlib import Path
import queue
import sqlite3
import subprocess
import tempfile
import threading
import time
import unittest
import zipfile


class AnalysisWorkerTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(prefix="orca-worker-")
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve()
        project = self.root / "game"
        project.mkdir()
        self.digest = hashlib.sha256(WORKER.read_bytes()).hexdigest()
        self.serial = 0
        self.process = subprocess.Popen(
            [WORKER], cwd=project, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            env={**os.environ, "ORCA_PRIVATE_SENTINEL": "not-a-guest-variable"},
        )
        self.addCleanup(self.close_worker)
        self.replies = queue.Queue()
        threading.Thread(target=self.read_replies, daemon=True).start()
        self.send(version=1, project=project.as_posix(), storage=self.root.as_posix())

    def read_replies(self):
        for line in self.process.stdout:
            self.replies.put(line)
        self.replies.put(None)

    def close_worker(self):
        self.process.stdin.close()
        try:
            self.process.wait(timeout=4)
            self.assertEqual(self.process.stderr.read(), b"")
            self.assertEqual(self.process.returncode, 0)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait()
            self.fail("analysis worker did not stop when its owner disconnected")
        finally:
            self.process.stdout.close()
            self.process.stderr.close()

    def send(self, **message):
        self.process.stdin.write((json.dumps(message) + "\n").encode())
        self.process.stdin.flush()

    def reply(self):
        raw = self.replies.get(timeout=25)
        self.assertIsNotNone(raw, "worker exited without replying")
        self.assertLessEqual(len(raw), 192 << 10)
        result = json.loads(raw)
        self.assertEqual(result["serial"], self.serial)
        return result

    def request(self, op, **fields):
        self.serial += 1
        self.send(op=op, serial=self.serial, **fields)
        result = self.reply()
        while op == "freeze" and "progress" in result:
            result = self.reply()
        return result

    def probe(self):
        start = time.monotonic()
        proof = json.loads(self.request("probe")["status"])
        self.assertEqual(proof.get("sha256"), self.digest, proof)
        self.assertTrue({"python3", "zipfile", "sqlite3", "xml", "struct", "zlib"} <= set(proof["tools"]))
        print(f"Verified CPython {proof['version']} in {time.monotonic() - start:.2f}s", flush=True)

    def freeze(self, *files):
        entries = [{"token": f"{i:032x}", "bytes": file.stat().st_size,
                    "path": file.as_posix(), "project": False} for i, file in enumerate(files)]
        self.assertEqual(self.request("select", entries=entries)["status"], "ok")
        for entry in entries:
            self.assertEqual(self.request("freeze", token=entry["token"])["status"], "ok")
        return [entry["token"] for entry in entries]

    def propose(self, program, tokens, **options):
        fields = {"runner": self.digest, "arguments": ["two words", "$HOME"], "program": program,
                  "output_kind": "json", "program_sha256": hashlib.sha256(program.encode()).hexdigest()}
        if len(tokens) == 1:
            fields["revision"] = tokens[0]
        else:
            fields["revisions"] = tokens
        return self.request("review_job", **(fields | options))

    def start(self, program, tokens, **options):
        self.assertEqual(self.propose(program, tokens, **options).get("progress"), 1)
        self.send(op="review_commit", serial=self.serial)
        self.assertEqual(self.reply().get("progress"), 2)

    def run_job(self, program, tokens, **options):
        self.start(program, tokens, **options)
        return json.loads(self.reply()["status"])

    def test_review_and_measurement(self):
        sample = self.root / "sample.bin"
        sample.write_bytes(b"ORCA")
        data = self.root / "save.db"
        db = sqlite3.connect(data)
        db.execute("create table points(value integer)")
        db.execute("insert into points values(87)")
        db.commit()
        db.close()
        archive = self.root / "level.data"
        with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED) as package:
            package.writestr("tree.xml", "<tree>7</tree>")
        notes = self.root / "table.export"
        notes.write_bytes(b"coin,4")
        tokens = self.freeze(sample, data, archive, notes)
        sample.write_bytes(b"changed")
        code = """import csv, json, os, sqlite3, sys, zipfile
from xml.etree import ElementTree
assert not os.environ and sys.argv[1:] == ['two words', '$HOME']
assert os.listdir('/work') == []
assert not os.path.exists('/inputs/4')
assert open('/inputs/3', 'rb').read() == b'ORCA'
row = next(csv.reader(open('/inputs/0')))
tree = ElementTree.fromstring(zipfile.ZipFile('/inputs/1').read('tree.xml'))
db = sqlite3.connect('file:/inputs/2?mode=ro&immutable=1', uri=True)
total = db.execute('select sum(value) from points').fetchone()[0]
with open('/work/summary.json', 'w') as out:
    json.dump({'coverage':'complete', 'data':[total, int(tree.text), row]}, out)
"""
        tokens.reverse()
        self.assertEqual(json.loads(self.propose(code, tokens)["status"])["status"], "rejected")
        self.probe()
        for extra in ({"program_sha256": "0" * 64}, {"runner": "f" * 64}, {"library": "YWJj"}):
            self.assertEqual(json.loads(self.propose(code, tokens, **extra)["status"])["status"], "rejected")
        self.assertEqual(self.propose(code, tokens)["progress"], 1)
        self.send(op="review_stop", serial=self.serial)
        self.assertFalse(json.loads(self.reply()["status"])["started"])
        start = time.monotonic()
        result = self.run_job(code, tokens)
        self.assertEqual(result["status"], "completed", base64.b64decode(result.get("log_tail", "")))
        self.assertEqual(result["summary"], {"coverage": "complete", "data": [87, 7, ["coin", "4"]]})
        print(f"Four-input job in {time.monotonic() - start:.2f}s", flush=True)
        self.send(op="drop", serial=0, tokens=tokens)
        self.assertEqual(json.loads(self.replies.get(timeout=5)), {"serial": 0, "status": "ok"})
        self.assertEqual(json.loads(self.propose(code, tokens)["status"])["reason"], "stale")

    def test_limits_stop_and_ownership(self):
        source = self.root / "small.bin"
        source.write_bytes(b"case")
        self.probe()
        inputs = self.freeze(source)
        for program, reason in (
            ("open('/work/summary.json','w').write('not JSON')", "artifact"),
            ("print('x' * 1100000)", "output"),
            ("while True: pass", "wall"),
        ):
            result = self.run_job(program, inputs)
            self.assertEqual(result.get("reason"), reason, result["status"])
            self.assertNotIn("summary", result)
        self.start("while True: pass", inputs)
        start = time.monotonic()
        self.send(op="review_stop", serial=self.serial)
        self.assertEqual(json.loads(self.reply()["status"])["status"], "cancelled")
        self.assertLess(time.monotonic() - start, 2)
        self.start("while True: pass", inputs)
        self.process.stdin.close()
        self.assertEqual(self.process.wait(timeout=3), 0)

    def test_large_input_and_frame(self):
        source = self.root / "run.recording"
        size = 100 << 20
        with source.open("wb") as stream:
            stream.seek(size - 4)
            stream.write(b"LAST")
        self.probe()
        inputs = self.freeze(source)
        source.unlink()
        program = """import json, struct, zlib
def chunk(tag, data):
    return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data))
with open('/inputs/0', 'rb') as src:
    src.seek(-4, 2)
    label = src.read(4).decode('ascii')
with open('/work/summary.json', 'w') as dest:
    json.dump({'coverage':'partial', 'data':label}, dest)
with open('/work/preview.png', 'wb') as dest:
    dest.write(b'\\x89PNG\\r\\n\\x1a\\n')
    dest.write(chunk(b'IHDR', struct.pack('>IIBBBBB', 180, 180, 8, 2, 0, 0, 0)))
    dest.write(chunk(b'IDAT', zlib.compress((b'\\0' + b'\\x00\\x7f\\xff' * 180) * 180, 0)))
    dest.write(chunk(b'IEND', b''))
"""
        result = self.run_job(program, inputs, output_kind="png")
        self.assertEqual(result["status"], "completed", base64.b64decode(result.get("log_tail", "")))
        self.assertEqual(result["summary"], {"coverage": "partial", "data": "LAST"})
        png = base64.b64decode(result["preview_png"], validate=True)
        self.assertGreater(len(png), 95 << 10)
        self.assertEqual(result["preview_sha256"], hashlib.sha256(png).hexdigest())

    def test_paths_quota_and_no_runtime_residue(self):
        candidate = self.root / "stable.data"
        candidate.write_bytes(b"ready")
        token = "a" * 32
        entry = {"token": token, "path": candidate.as_posix(), "project": False, "bytes": 5}
        self.assertEqual(self.request("select", entries=[entry | {"bytes": (128 << 20) + 1}])["status"], "quota")
        self.assertEqual(self.request("select", entries=[entry | {"project": True}])["status"], "file")
        self.assertEqual(self.request("select", entries=[entry])["status"], "ok")
        replacement = self.root / "replacement.data"
        replacement.write_bytes(b"other")
        try:
            replacement.replace(candidate)
        except PermissionError as error:
            if os.name != "nt" or error.errno != errno.EACCES:
                raise
            # A live metadata handle may disallow replacement on NTFS.
            # Change the contents and prove that selection is invalidated.
            candidate.write_bytes(b"other")
            replacement.unlink()
        self.assertEqual(self.request("freeze", token=token)["status"], "changed")
        self.assertEqual({path.name for path in self.root.iterdir()}, {"stable.data", "game"})

    def test_notices(self):
        reply = subprocess.run([WORKER, "--licenses"], timeout=5, capture_output=True, check=True)
        self.assertEqual(reply.stderr, b"")
        self.assertEqual(reply.stdout, WORKER.with_name("ANALYSIS-WORKER-NOTICES.txt").read_bytes())
        self.assertIn(b"CPython", reply.stdout)
        self.assertIn(b"wazero", reply.stdout)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--worker", type=Path, required=True)
    options, remaining = parser.parse_known_args()
    WORKER = options.worker.resolve(strict=True)
    unittest.main(argv=[__file__, *remaining])
