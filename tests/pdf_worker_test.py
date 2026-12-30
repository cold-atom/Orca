"""Exercise the exact compiled PDF worker without Godot or a provider."""

from __future__ import annotations

import argparse
import json
import struct
import subprocess
import sys
import time
import unittest
from pathlib import Path

from fixtures.pdf_fixture import dense_handover_pages, encrypted_pdf, sample_pdf, text_pdf

HEADER = struct.Struct("<4sII")
WATCHDOG_TEST_TIMEOUT = 15  # Native 13 s hard limit plus process startup/exit slack.


class PdfWorkerTest(unittest.TestCase):
    def invoke(self, args: dict, source: bytes | None = None) -> tuple[dict, bytes]:
        source = sample_pdf() if source is None else source
        request = json.dumps(args).encode("utf-8")
        frame = HEADER.pack(b"OPD1", len(request), len(source)) + request + source
        if args.get("action") == "render":
            return self.exchange(frame, timeout=WATCHDOG_TEST_TIMEOUT)
        return self.exchange(frame)

    def exchange(self, frame: bytes, *, timeout: int = 12) -> tuple[dict, bytes]:
        result = subprocess.run([WORKER, "--inspect-pdf-v1"], input=frame,
                                capture_output=True, timeout=timeout, check=True)
        self.assertEqual(result.stderr, b"")
        magic, size, pixels = HEADER.unpack_from(result.stdout)
        self.assertEqual(magic, b"OPD1")
        self.assertLessEqual(size, 3584)
        self.assertLessEqual(pixels, 1 << 20)
        self.assertEqual(HEADER.size + size + pixels, len(result.stdout))
        data = result.stdout[HEADER.size:]
        return json.loads(data[:size]), data[size:]

    def test_metadata_and_scanned_or_blank_pages(self) -> None:
        report, pixels = self.invoke({"action": "info"})
        self.assertEqual(pixels, b"")
        self.assertEqual(report["page_count"], 20)
        self.assertEqual(report["pdf_version"], "1.7")
        self.assertEqual(report["metadata"]["Title"], "Orca design – 界")
        report, pixels = self.invoke({"action": "read", "start_page": 2, "end_page": 3})
        self.assertEqual(report["no_text_pages"], [2, 3])
        self.assertEqual(report["rows"], [])
        self.assertIs(report["ocr_available"], False)
        self.assertIs(report["incomplete"], True)
        self.assertEqual(pixels, b"")

    def test_range_and_literal_search_with_coverage(self) -> None:
        report, _ = self.invoke({"action": "read", "start_page": 8, "end_page": 12})
        self.assertEqual([r["page"] for r in report["rows"]], list(range(8, 13)))
        self.assertEqual(report["rows"][1]["text"], "Inventory slot rules")
        self.assertEqual(report["through_page"], 12)
        self.assertIs(report["incomplete"], False)
        report, _ = self.invoke({"action": "search", "query": "CRITICAL [E347]"})
        self.assertEqual(report["through_page"], 16)
        self.assertEqual(report["rows"], [])
        self.assertEqual(report["next_page"], 17)
        self.assertEqual(report["text_limit_pages"], [4])
        self.assertIs(report["incomplete"], True)
        report, _ = self.invoke({"action": "search", "start_page": 17, "query": "CRITICAL [E347]"})
        self.assertEqual([r["page"] for r in report["rows"]], [18])
        self.assertEqual(report["rows"][0]["match_offset"], 2)
        self.assertIs(report["incomplete"], False)
        unicode_hit, _ = self.invoke({"action": "search", "query": "é", "start_page": 17, "end_page": 17})
        self.assertEqual(unicode_hit["rows"], [{"page": 17, "match_offset": 2, "offset": 1, "text": "Résumé"}])
        first, _ = self.invoke({"action": "read", "start_page": 4})
        offset = first["next_offset"]
        self.assertEqual(first["next_page"], 4)
        self.assertEqual(offset, len(first["rows"][0]["text"]) + 1)
        second, _ = self.invoke({"action": "read", "start_page": 4, "offset": offset})
        self.assertEqual(second["rows"][0]["offset"], offset)
        self.assertEqual(second["text_limit_pages"], [4])

    def test_render_only_selected_page(self) -> None:
        start = time.monotonic()
        report, pixels = self.invoke({"action": "render", "start_page": 2})
        print(f"PDF render including worker startup: {time.monotonic() - start:.3f}s", flush=True)
        self.assertNotIn("error", report)
        self.assertEqual((report["page"], report["width"], report["height"]), (2, 1200, 800))
        self.assertTrue(pixels.startswith(b"\x89PNG\r\n\x1a\n"))
        self.assertEqual(struct.unpack_from(">II", pixels, 16), (report["width"], report["height"]))
        blank, other = self.invoke({"action": "render", "start_page": 3})
        self.assertEqual(blank["page"], 3)
        self.assertNotEqual(pixels, other)

    def test_literal_page_whitespace_and_fragment_offsets(self) -> None:
        # The encoded row must fit even when characters expand to JSON escapes.
        text = " wordhere " + "é<&>\\\" " * 130 + "final phrase "
        source = text_pdf([text, "   "])
        first, _ = self.invoke({"action": "read", "start_page": 1}, source)
        offset = first["next_offset"]
        second, _ = self.invoke({"action": "read", "start_page": 1, "offset": offset}, source)
        with self.subTest("exact split fragments"):
            self.assertGreater(offset, 385)
            self.assertLessEqual(offset, len(text))
            self.assertEqual(first["rows"], [{"page": 1, "text": text[:offset - 1], "offset": 1, "next_offset": offset}])
            self.assertEqual((first["through_page"], first["next_page"]), (0, 1))
            self.assertEqual(second["rows"], [{"page": 1, "text": text[offset - 1:], "offset": offset}])
            self.assertIs(second["incomplete"], False)
        for query in (" wordhere ", " final phrase "):
            with self.subTest(query=query):
                found, _ = self.invoke({"action": "search", "query": query, "end_page": 1}, source)
                hit = text.index(query)
                start = max(0, hit - 40)
                self.assertEqual(found["rows"], [{"page": 1, "offset": start + 1, "match_offset": hit + 1, "text": text[start:start + 192]}])
                self.assertIs(found["incomplete"], False)
        blank, _ = self.invoke({"action": "search", "query": " ", "start_page": 2}, source)
        self.assertEqual(blank["rows"], [])
        self.assertEqual(blank["no_text_pages"], [2])
        self.assertIs(blank["incomplete"], True)

    def test_dense_handover_fits_in_a_few_reads(self) -> None:
        pages = dense_handover_pages()
        source = text_pdf(pages)
        report, _ = self.invoke({"action": "info"}, source)
        self.assertEqual(report["page_count"], len(pages))
        request = {"action": "read", "start_page": 1, "end_page": len(pages)}
        received = [""] * len(pages)
        for _ in range(4):
            report, _ = self.invoke(request, source)
            for row in report["rows"]:
                index = row["page"] - 1
                self.assertEqual(row["offset"], len(received[index]) + 1)
                received[index] += row["text"]
            if "next_page" not in report:
                break
            request.update(start_page=report["next_page"], offset=report.get("next_offset", 1))
        self.assertEqual(report["through_page"], len(pages))
        self.assertIs(report["incomplete"], False)
        self.assertEqual(received, pages)

    def test_limits_and_failures(self) -> None:
        cases = [
            ({"action": "info"}, b"%PDF-1.7\nnot a PDF", "invalid_pdf"),
            ({"action": "info"}, encrypted_pdf(b"password"), "encrypted"),
            ({"action": "info"}, encrypted_pdf(b""), "encrypted"),
            ({"action": "info"}, sample_pdf(501), "page_limit"),
            ({"action": "read", "start_page": 9, "offset": 9000}, sample_pdf(), "offset"),
            ({"action": "info", "path": "not allowed"}, sample_pdf(), "request"),
            ({"action": "search", "query": "line\nbreak"}, sample_pdf(), "request"),
        ]
        for args, source, expected in cases:
            with self.subTest(args=args, expected=expected):
                self.assertEqual(self.invoke(args, source), ({"error": expected}, b""))
        for args in [{"action": "read", "start_page": 21},
                     {"action": "read", "start_page": 1, "end_page": 21},
                     {"action": "render", "start_page": 21}]:
            with self.subTest(args=args):
                self.assertEqual(self.invoke(args), ({"error": "page_range", "page_count": 20}, b""))
        self.assertEqual(self.exchange(HEADER.pack(b"OPD1", 16, 1 + (8 << 20))), ({"error": "request"}, b""))
        self.assertEqual(self.exchange(HEADER.pack(b"OPD1", 4, 100) + b"{}"), ({"error": "request"}, b""))

    def test_accessible_licenses(self) -> None:
        notices = subprocess.check_output([WORKER, "--licenses"], timeout=5)
        for name in [b"PDFium", b"FreeType", b"Independent JPEG Group", b"Emscripten",
                     b"musl", b"github.com/tetratelabs/wazero", b"Go: LICENSE"]:
            with self.subTest(name=name):
                self.assertIn(name, notices)

    def test_idle_process_has_a_wall_clock_deadline(self) -> None:
        # Keep the input pipe open without completing the request. The worker
        # must exit on its watchdog even if no Godot process is there to stop it.
        with subprocess.Popen([WORKER, "--inspect-pdf-v1"], stdin=subprocess.PIPE,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as proc:
            try:
                self.assertEqual(proc.wait(timeout=WATCHDOG_TEST_TIMEOUT), 3)
            finally:
                if proc.poll() is None:
                    proc.kill()


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--worker", required=True, type=Path)
    args, rest = cli.parse_known_args()
    WORKER = str(args.worker.resolve())
    unittest.main(argv=[sys.argv[0], *rest])
