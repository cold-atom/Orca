"""Offline tests for the production python3 artifact contract."""

import base64
import hashlib
import json
import os
from pathlib import Path
import struct
import tempfile
import unittest
from unittest.mock import patch
import zlib

from addons.orca.native import isolated_results as results


def chunk(kind, contents):
    body = kind + contents
    return struct.pack(">I", len(contents)) + body + struct.pack(">I", zlib.crc32(body))


def rgb_png(width=256, height=256, *, stream=None, split=False, extra=b"", pixel_format=2):
    if stream is None:
        row = b"\x00" + b"\x4b\x8f\x12" * width
        stream = zlib.compress(row * height)
    header = struct.pack(">IIBBBBB", width, height, 8, pixel_format, 0, 0, 0)
    chunks = chunk(b"IDAT", stream)
    if split:
        chunks = chunk(b"IDAT", stream[:5]) + chunk(b"IDAT", stream[5:])
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + extra + chunks + chunk(b"IEND", b"")


def serialized(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def encoded_receipt(summary):
    return serialized({"content": serialized({
        "job_id": "orca_job_" + "1" * 32, "status": "shared",
        "excerpt": serialized(summary), "image_follows_tool_batch": True,
    })}).encode("utf-8")


class ResultContractTest(unittest.TestCase):
    def setUp(self):
        parent = tempfile.TemporaryDirectory(prefix="orca-isolated-results-")
        self.addCleanup(parent.cleanup)
        self.scratch = Path(parent.name) / "work"
        self.scratch.mkdir()
        self.summary = self.scratch / "summary.json"
        self.preview = self.scratch / "preview.png"
        self.directory_fd = os.open(self.scratch, os.O_RDONLY | os.O_DIRECTORY)
        self.addCleanup(os.close, self.directory_fd)

    def write_summary(self, data, coverage="partial"):
        summary = {"coverage": coverage, "data": data}
        self.summary.write_text(serialized(summary), encoding="utf-8")
        return summary

    def read(self, kind="json"):
        return results.read_artifacts(self.directory_fd, kind)

    def test_preserves_text_structured_table_and_coverage(self):
        text = self.write_summary("Échantillon 40 — 測定 🔎", "unknown")
        self.assertEqual(self.read(), {"summary": text})
        data = {"columns": ["name", "position", "available"], "rows": [
            ["Start", 0.125, True], ["Finish", 9007199254740991, None], ["Empty", -0.35, False],
        ]}
        table = self.write_summary(data, "partial")
        self.assertEqual(self.read(), {"summary": table})
        parsed = self.read()["summary"]["data"]["rows"]
        self.assertIs(type(parsed[1][1]), int)
        complete = self.write_summary([1e-12, -9007199254740991], "complete")
        self.assertEqual(self.read(), {"summary": complete})

    def test_exact_shape_and_safe_text(self):
        bad = [
            b'{"coverage":"partial","coverage":"complete","data":"x"}',
            br'{"coverage":"partial","data":{"key":1,"\u006bey":2}}',
            br'{"coverage":"verified","data":"x"}',
            br'{"coverage":"PARTIAL","data":"x"}',
            br'{"coverage":["partial"],"data":"x"}',
            br'{"coverage":"partial","data":"x","kind":"grid"}',
            br'{"coverage":"partial"}',
            br'{"count":3,"frame":17,"max_value":9}',
            br'{"coverage":"partial","data":42}',
            br'{"coverage":"partial","data":true}',
            br'{"coverage":"partial","data":null}',
            br'{"coverage":"partial","data":[]}',
            br'{"coverage":"partial","data":{}}',
            br'{"coverage":"partial","data":""}',
            br'{"coverage":"partial","data":" \u2003 "}',
            br'{"coverage":"partial","data":"line\nbreak"}',
            br'{"coverage":"partial","data":{"null\u0000key":1}}',
            br'{"coverage":"partial","data":["escape\u001bcode"]}',
            br'{"coverage":"partial","data":"delete\u007fcontrol"}',
            br'{"coverage":"partial","data":"next\u0085line"}',
            br'{"coverage":"partial","data":"arabic\u061cmark"}',
            br'{"coverage":"partial","data":"override\u202espoof"}',
            br'{"coverage":"partial","data":"iso\u2066late"}',
            br'{"coverage":"partial","data":"separator\u2028text"}',
            br'{"coverage":"partial","data":"stray\ud800"}',
            br'{"coverage":"partial","data":"replaced\ufffd"}',
            b'{"coverage":"partial","data":"\xff"}',
        ]
        for data in bad:
            with self.subTest(data=data):
                self.summary.write_bytes(data)
                with self.assertRaises(ValueError):
                    self.read()

    def test_numeric_loss_and_overflow(self):
        for number in ("NaN", "Infinity", "-Infinity", "1e309", "1e-999", "9007199254740992",
                       "-9007199254740992", "9007199254740990.5", "1.0000000000000001",
                       "0.1234567890123", "0.10000000000000001", "2e-13", "-0", "-0.0", "8" * 1024):
            with self.subTest(number=number):
                self.summary.write_text('{"coverage":"partial","data":[' + number + ']}', encoding="utf-8")
                with self.assertRaises(ValueError):
                    self.read()

    def test_node_depth_and_key_bounds(self):
        data = "leaf"
        for _ in range(results.MAX_DATA_DEPTH - 1):
            data = [data]
        at_depth = self.write_summary(data)
        self.assertEqual(self.read(), {"summary": at_depth})
        self.write_summary([data])
        with self.assertRaises(ValueError):
            self.read()
        data = [None] * (results.MAX_DATA_NODES - 1)
        at_nodes = self.write_summary(data)
        self.assertEqual(self.read(), {"summary": at_nodes})
        for too_many in (data + [None], {str(index): None for index in range(results.MAX_DATA_NODES // 2)}):
            self.write_summary(too_many)
            with self.assertRaises(ValueError):
                self.read()
        self.write_summary({"中" * 43: True})
        with self.assertRaises(ValueError):
            self.read()
        self.summary.write_bytes(b'{"coverage":"partial","data":' + b"[" * 2000 + b"]" * 2000 + b"}")
        with self.assertRaises(ValueError):
            self.read()

    def test_limits_canonical_wire_size_after_nested_escaping(self):
        escaped = {"coverage": "complete", "data": '\\"' * 100 + "漢" * 100}
        free_bytes = results.MAX_SHARE_BYTES - len(encoded_receipt(escaped))
        exact = self.write_summary(escaped["data"] + "x" * free_bytes, "complete")
        self.assertEqual(len(encoded_receipt(exact)), results.MAX_SHARE_BYTES)
        self.assertEqual(self.read(), {"summary": exact})
        self.write_summary(exact["data"] + "x", "complete")
        with self.assertRaises(ValueError):
            self.read()
        # Python's exponent notation is shorter than Godot's fixed rendering.
        values = [1e-12] * 80
        budget = results.MAX_SHARE_BYTES - len(encoded_receipt({"coverage": "partial", "data": values + [""]}))
        self.write_summary(values + ["x" * budget])
        with self.assertRaises(ValueError):
            self.read()
        summary = self.write_summary("x")
        self.summary.write_bytes(self.summary.read_bytes().ljust(results.SUMMARY_FILE_BYTES, b" "))
        self.assertEqual(self.read(), {"summary": summary})
        self.summary.write_bytes(self.summary.read_bytes() + b" ")
        with self.assertRaises(ValueError):
            self.read()

    def test_reads_only_declared_nonlinked_regular_files(self):
        with self.assertRaises(ValueError):
            self.read("bad kind")
        with self.assertRaises(ValueError):
            self.read()
        outside = self.scratch.parent / "outside"
        outside.write_text('{"coverage":"complete","data":"outside"}', encoding="utf-8")
        for link in (os.symlink, os.link):
            link(outside, self.summary)
            with self.assertRaises(ValueError):
                self.read()
            self.summary.unlink()
        os.mkfifo(self.summary)
        with self.assertRaises(ValueError):
            self.read()
        self.summary.unlink()
        self.summary.mkdir()
        with self.assertRaises(ValueError):
            self.read()
        self.summary.rmdir()
        self.preview.write_bytes(rgb_png())
        self.write_summary("x")
        with self.assertRaises(ValueError):
            self.read()
        self.preview.unlink()
        with self.assertRaises(ValueError):
            self.read("png")
        with self.summary.open("rb") as summary:
            with self.assertRaises(ValueError):
                results.read_artifacts(summary.fileno(), "json")

    def test_directory_fd_identity_and_read_drift(self):
        original = self.write_summary("from the held directory")
        old_path = self.scratch
        self.scratch = self.scratch.rename(self.scratch.parent / "held")
        self.summary = self.scratch / "summary.json"
        old_path.mkdir()
        (old_path / "summary.json").write_text('{"coverage":"partial","data":"replacement"}', encoding="utf-8")
        self.assertEqual(self.read(), {"summary": original})

        pread = os.pread

        def change_after_read(fd, size, offset):
            data = pread(fd, size, offset)
            self.summary.rename(self.scratch / "displaced")
            self.write_summary("replacement")
            return data

        with patch.object(os, "pread", side_effect=change_after_read):
            with self.assertRaises(ValueError):
                self.read()

    def test_validates_exact_rgb_and_canonicalizes_idat(self):
        summary = self.write_summary({"frames": [5, 20], "source_size": [1920, 1080]})
        exact = rgb_png()
        for png in (exact, rgb_png(split=True)):
            self.preview.write_bytes(png)
            result = self.read("png")
            self.assertEqual(result["summary"], summary)
            self.assertEqual(base64.b64decode(result["preview_png"], validate=True), exact)
            self.assertEqual(result["preview_sha256"], hashlib.sha256(exact).hexdigest())

        row = b"\x00" + b"\x4b\x8f\x12" * 256
        near_cap = rgb_png(256, 127, stream=zlib.compress(row * 127, level=0))
        self.assertGreater(len(near_cap), 95 * 1024)
        self.assertLessEqual(len(near_cap), results.PREVIEW_FILE_BYTES)
        self.preview.write_bytes(near_cap)
        self.assertEqual(base64.b64decode(self.read("png")["preview_png"]), near_cap)
        self.preview.write_bytes(rgb_png(256, 128, stream=zlib.compress(row * 128, level=0)))
        with self.assertRaises(ValueError):
            self.read("png")

    def test_refuses_nonbare_wrong_size_or_malformed_png(self):
        self.write_summary("pixels")
        valid = rgb_png(1, 1)
        bad_crc = valid[:30] + bytes([valid[30] ^ 1]) + valid[31:]
        for png in (
                rgb_png(257, 1), rgb_png(1, 0), rgb_png(1, 1, pixel_format=6),
                rgb_png(1, 1, extra=chunk(b"tEXt", b"hidden")), valid + b"trailing", bad_crc,
                rgb_png(1, 1, stream=zlib.compress(b"\x05\x00\x00\x00")),
                rgb_png(1, 1, stream=zlib.compress(bytes(1024**2))),
                rgb_png(1, 1, stream=zlib.compress(bytes(4)) + b"extra"),
                rgb_png(1, 1, stream=zlib.compress(bytes(4))[:-1]),
                rgb_png(1, 1, stream=b"not zlib"),
                valid.ljust(results.PREVIEW_FILE_BYTES + 1, b"\0")):
            with self.subTest(size=len(png)):
                self.preview.write_bytes(png)
                with self.assertRaises(ValueError):
                    self.read("png")


if __name__ == "__main__":
    unittest.main()
