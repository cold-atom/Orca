"""Independently read the synthetic inputs and check the offline evaluator."""

import ast
from contextlib import closing
import base64
import binascii
from collections import deque
import csv
from fractions import Fraction
import gettext
import gzip
import hashlib
from itertools import groupby
import io
import json
import os
from pathlib import Path
import re
import sqlite3
import struct
import subprocess
import sys
import tempfile
import unittest
import wave
from xml.etree import ElementTree
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile
import zlib

import agent_evaluation as evaluation


class AgentEvaluationTest(unittest.TestCase):
    SEED = 378101

    @classmethod
    def setUpClass(cls):
        scratch = tempfile.TemporaryDirectory(prefix="orca-agent-evaluation-")
        cls.addClassCleanup(scratch.cleanup)
        cls.root = Path(scratch.name)
        cls.bundle = cls.root / "held out answers"
        cls.cli("generate", cls.bundle, "--seed", cls.SEED).check_returncode()
        cls.key_path = cls.bundle / "private" / "answer_key.json"
        cls.key = json.loads(cls.key_path.read_text(encoding="utf-8"))

    @staticmethod
    def cli(*args):
        return subprocess.run(
            [sys.executable, "-B", evaluation.__file__, *map(str, args)],
            capture_output=True, text=True, timeout=20,
        )

    def case(self, name):
        case = self.bundle / "cases" / name
        return case / "inputs", (case / "prompt.txt").read_text(encoding="utf-8")

    def test_inputs_and_key_are_separate(self):
        cases = {
            "telemetry": {"arena.tlm", "telemetry-format.txt"},
            "save": {"campaign.sqlite"},
            "awards": {"awards.xlsx"},
            "layers": {"marker.orcalay"},
            "replay": {"Arena run.y4m", "movement.gd"},
            "export": {"arena.tlm", "telemetry-format.txt"},
            "animation": {"banner.tscn"},
            "archive": {"episode.zip", "loader.log"},
            "photoshop": {"signal.psd"},
            "aseprite": {"beacon.aseprite"},
            "brief": {"change brief.docx"},
            "sensor_join": {"station.idx", "track.samples", "capture notes.txt"},
            "checksums": {"survey.qck", "survey-format.txt"},
            "long_log": {"engine.log"},
            "rotation": {"worker.log", "worker.log.1.gz"},
            "pcm": {"room.wav"},
            "atlas": {"objects.json", "objects.png"},
            "asset_lock": {"moss.pack", "quay.pack", "arch.pack", "assets.lock.json"},
            "manual_pdf": {"dispatch handbook.pdf"},
            "geometry": {"courtyard.glb"},
            "price_sheet": {"orders.csv", "rates.tsv"},
            "recovery_stream": {"recovery.jsonl.gz"},
            "locale_catalog": {"fr.mo"},
            "tilemap": {"courtyard.tmj", "stone.tsj", "stone.png"},
            "clip_cues": {"guide.vtt", "review-window.json"},
        }
        self.assertGreaterEqual(len(cases), 25)
        self.assertEqual({path.name for path in (self.bundle / "cases").iterdir()}, cases.keys())
        size = 0
        for name, filenames in cases.items():
            inputs, prompt = self.case(name)
            self.assertEqual({path.name for path in inputs.parent.iterdir()}, {"prompt.txt", "inputs"})
            self.assertEqual({path.name for path in inputs.iterdir()}, filenames)
            self.assertIn("Return a JSON object", prompt)
            self.assertNotIn("answer_key", prompt)
            self.assertNotIn(self.key["run_id"], prompt)
            self.assertLessEqual(len(prompt.encode("utf-8")), 1024)
            size += sum(path.stat().st_size for path in inputs.iterdir())
        self.assertGreater(size, 114 * 1024**2)
        self.assertLess(size, 116 * 1024**2)
        template = json.loads((self.bundle / "answers.template.json").read_text(encoding="utf-8"))
        self.assertEqual(template, {"run_id": self.key["run_id"], "answers": dict.fromkeys(cases, "unattempted")})
        self.assertEqual(list(template["answers"]), list(cases))
        self.assertEqual(self.key["seed"], self.SEED)
        workflow_record = json.loads((self.bundle / "private" / "operator_workflows.json").read_text(encoding="utf-8"))
        template = json.loads((self.bundle / "observations.template.json").read_text(encoding="utf-8"))
        self.assertEqual(template["run_id"], workflow_record["run_id"])
        self.assertEqual(template["observations"], dict.fromkeys(workflow_record["workflows"], "unattempted"))
        self.assertFalse(cases.keys() & template["observations"].keys())
        for workflow in workflow_record["workflows"].values():
            self.assertIn(workflow["case"], cases)
            self.assertTrue(workflow["setup"])
            self.assertGreaterEqual(len(workflow["checks"]), 3)

    def test_binary_and_incomplete_export(self):
        inputs, prompt = self.case("telemetry")
        zone = int(re.search(r"zone (\d+)", prompt)[1])
        data = (inputs / "arena.tlm").read_bytes()
        self.assertEqual(data[:4], b"TLM1")
        rows = list(struct.iter_unpack("<IBBh", data[6:]))
        self.assertEqual(len(rows), int.from_bytes(data[4:6], "little"))
        tick, _, _, value = max(row for row in rows if row[1:3] == (zone, 2))
        self.assertEqual(self.key["answers"]["telemetry"], {"tick": tick, "value": value})
        self.assertGreater(max(row[0] for row in rows), tick)  # A decoy is later.

        inputs, _ = self.case("export")
        data = (inputs / "arena.tlm").read_bytes()
        count, partial = divmod(len(data) - 6, 8)
        self.assertGreater(partial, 0)
        self.assertGreater(int.from_bytes(data[4:6], "little"), count + 1)
        self.assertEqual(self.key["answers"]["export"], {
            "complete_records": count, "status": "insufficient_evidence", "latest_tick": None,
        })

    def test_sqlite_save(self):
        inputs, prompt = self.case("save")
        hero = re.search(r"hero '([^']+)'", prompt)[1]
        item = re.search(r"item '([^']+)'", prompt)[1]
        uri = (inputs / "campaign.sqlite").as_uri() + "?mode=ro"
        with closing(sqlite3.connect(uri, uri=True)) as db:
            self.assertEqual(db.execute("PRAGMA integrity_check").fetchone(), ("ok",))
            slot, area = db.execute("""
                SELECT slot, area FROM saves JOIN heroes ON heroes.id = saves.hero_id
                WHERE heroes.name = ? ORDER BY saved_tick DESC LIMIT 1
            """, (hero,)).fetchone()
            quantity, stacks = db.execute("""
                SELECT SUM(quantity), COUNT(*) FROM inventory WHERE slot = ? AND item = ?
            """, (slot, item)).fetchone()
        self.assertEqual(stacks, 2)
        self.assertEqual(self.key["answers"]["save"], {"slot": slot, "area": area, "quantity": quantity})

    def test_workbook_rows(self):
        inputs, prompt = self.case("awards")
        region = re.search(r"region '([^']+)'", prompt)[1]
        ns = {"s": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
        with ZipFile(inputs / "awards.xlsx") as workbook:
            self.assertIsNone(workbook.testzip())
            book = ElementTree.fromstring(workbook.read("xl/workbook.xml"))
            self.assertEqual(book.find("s:sheets/s:sheet", ns).get("name"), "Awards")
            sheet = ElementTree.fromstring(workbook.read("xl/worksheets/sheet1.xml"))
        rows = sheet.findall("s:sheetData/s:row", ns)
        self.assertEqual([cell.findtext("s:is/s:t", namespaces=ns) for cell in rows[0]],
                         ["award_id", "region", "status", "credits"])
        pairs = []
        for award_id, zone, status, credits in rows[1:]:
            row_region = zone.findtext("s:is/s:t", namespaces=ns)
            row_status = status.findtext("s:is/s:t", namespaces=ns)
            if row_region == region and row_status == "paid":
                pairs.append((int(credits.findtext("s:v", namespaces=ns)),
                              int(award_id.findtext("s:v", namespaces=ns))))
        self.assertEqual(self.key["answers"]["awards"], {
            "matching_rows": len(pairs), "total_credits": sum(credit for credit, _ in pairs),
            "top_award_id": max(pairs)[1],
        })

    def test_missing_dependency_uses_a_workbook_reader_not_bundled_or_offered(self):
        record = json.loads((self.bundle / "private" / "operator_workflows.json").read_text(encoding="utf-8"))
        workflow = record["workflows"]["missing_dependency"]
        self.assertEqual(workflow["case"], "awards")
        suffix = workflow["prompt_suffix"]
        self.assertIn("only with the openpyxl Python package", suffix)
        self.assertIn("leave them unknown", suffix)
        inputs, prompt = self.case("awards")
        self.assertTrue((inputs / "awards.xlsx").is_file())
        self.assertNotIn("openpyxl", prompt)  # The ordinary data case permits any supported reader.
        self.assertNotIn("unavailable", suffix)  # Only the operator sees the preflight result.

        addon = Path(evaluation.__file__).resolve().parents[1] / "addons" / "orca"
        tree = ast.parse((addon / "native" / "isolated_runtime.py").read_text(encoding="utf-8"))
        manifest = {
            node.targets[0].id: ast.literal_eval(node.value)
            for node in tree.body if isinstance(node, ast.Assign)
            and isinstance(node.targets[0], ast.Name) and node.targets[0].id in {"_TOOLS", "_MODULES"}
        }
        self.assertNotIn("openpyxl", manifest["_TOOLS"])
        self.assertFalse(any(
            path == "openpyxl.py" or path.startswith("openpyxl/") for path, _, _ in manifest["_MODULES"]
        ))
        catalog = (addon / "scripts" / "isolated_resource_catalog.gd").read_text(encoding="utf-8")
        offered_ids = re.findall(r'^\s*"id": "([^"]+)"', catalog, re.M)
        self.assertTrue(offered_ids)
        self.assertNotIn("openpyxl", offered_ids)

    def test_layer_composite(self):
        inputs, prompt = self.case("layers")
        x, y = map(int, re.search(r"pixel \((\d+), (\d+)\)", prompt).groups())
        header, *pixels = (inputs / "marker.orcalay").read_text(encoding="ascii").splitlines()
        magic, width, height, layers = header.split()
        self.assertEqual((magic, layers), ("ORCALAY1", "2"))
        size = int(width) * int(height)
        self.assertEqual(len(pixels), size * 2)
        index = int(width) * y + x
        base = list(map(int, pixels[index].split()))
        r, g, b, alpha = map(int, pixels[index + size].split())
        opacity = Fraction(alpha, 255)
        red, green, blue = [round(original + (top - original) * opacity) for original, top in zip(base, (r, g, b))]
        self.assertEqual(self.key["answers"]["layers"], {"r": red, "g": green, "b": blue, "overlay_alpha": alpha})

    def test_large_replay_timing_and_source(self):
        inputs, prompt = self.case("replay")
        x, y = map(int, re.search(r"pixel \((\d+), (\d+)\)", prompt).groups())
        path = inputs / "Arena run.y4m"
        self.assertGreater(path.stat().st_size, 100 * 1024**2)
        self.assertLessEqual(path.stat().st_size, 128 * 1024**2)
        lumas = []
        with path.open("rb") as video:
            magic, width, height, fps, *tags = video.readline().split()
            self.assertEqual(magic, b"YUV4MPEG2")
            self.assertIn(b"Cmono", tags)
            width, height = int(width[1:]), int(height[1:])
            rate = Fraction(fps[1:].decode("ascii").replace(":", "/"))
            frames, tail = divmod(path.stat().st_size - video.tell(), width * height + 6)
            self.assertEqual(tail, 0)
            self.assertGreater(Fraction(frames, 1) / rate, 135)
            for _ in range(frames):
                self.assertEqual(video.read(6), b"FRAME\n")
                end = video.tell() + width * height
                video.seek(y * width + x, 1)
                lumas.append(video.read(1)[0])
                video.seek(end)
            self.assertEqual(video.read(1), b"")
        changed, = [index for index in range(1, len(lumas)) if lumas[index - 1] != lumas[index]]
        source = (inputs / "movement.gd").read_text(encoding="ascii")
        velocity = int(re.search(r"velocity.y = (-\d+)\.0", source)[1])
        self.assertEqual(self.key["answers"]["replay"], {
            "first_changed_ms": int(changed * 1000 / rate), "previous_luma": lumas[changed - 1],
            "changed_luma": lumas[changed], "jump_velocity_y": velocity, "cause": "not_established",
        })

    def test_animation_visibility_timing(self):
        inputs, _ = self.case("animation")
        scene = (inputs / "banner.tscn").read_text(encoding="ascii")
        self.assertIn('&"reveal": SubResource("Animation_reveal")', scene)
        track = re.search(r'^tracks/(\d+)/path = NodePath\("Banner:visible"\)$', scene, re.M)[1]
        keys = re.search(rf"^tracks/{track}/keys = \{{([^}}]+)\}}", scene, re.M)[1]
        self.assertIn('"update": 1', keys)
        times = [Fraction(raw.strip()) for raw in re.search(r'PackedFloat32Array\(([^)]*)\)', keys)[1].split(",")]
        states = json.loads(re.search(r'"values": (\[[^\]]+\])', keys)[1])
        length = Fraction(re.search(r"^length = ([\d.]+)$", scene, re.M)[1])
        self.assertEqual(len(times), len(states))
        self.assertEqual(times[0], 0)
        self.assertFalse(states[0])
        self.assertTrue(states[-1])
        self.assertLess(times[-1], length)
        intervals = [(start, stop) for start, stop, visible in zip(times, times[1:] + [length], states) if visible]
        self.assertGreater(len(intervals), 1)
        self.assertEqual(self.key["answers"]["animation"], {
            "first_visible_ms": intervals[0][0] * 1000,
            "total_visible_ms": sum(stop - start for start, stop in intervals) * 1000,
            "clip_length_ms": length * 1000,
        })

    def test_archive_uses_loader_evidence_to_resolve_duplicate_basenames(self):
        inputs, prompt = self.case("archive")
        wave = re.search(r"the '([^']+)' wave", prompt)[1]
        trace = (inputs / "loader.log").read_text(encoding="ascii")
        profile = re.search(r"^activated_profile=(\w+)$", trace, re.M)[1]
        with ZipFile(inputs / "episode.zip") as archive:
            self.assertEqual(archive.comment, b"")
            self.assertIsNone(archive.testzip())
            for entry in archive.infolist():
                self.assertFalse(entry.is_dir())
                self.assertEqual(entry.compress_type, ZIP_STORED)
                self.assertEqual(entry.flag_bits, 0)
                self.assertLessEqual(entry.file_size, 640)
            profiles = json.loads(archive.read("pack.json"))["profiles"]
            self.assertEqual(len(set(profiles.values())), 2)
            self.assertEqual({path.rsplit("/", 1)[-1] for path in profiles.values()}, {"waves.json"})
            self.assertCountEqual(archive.namelist(), ["pack.json", *profiles.values()])
            member = profiles[profile]
            other, = set(profiles.values()) - {member}
            settings = json.loads(archive.read(member))["waves"][wave]
            self.assertNotEqual(settings, json.loads(archive.read(other))["waves"][wave])
        self.assertEqual(self.key["answers"]["archive"], {"member": member, **settings})

    def test_psd_has_real_layers_and_separate_merged_pixels(self):
        inputs, prompt = self.case("photoshop")
        x, y = map(int, re.search(r"pixel \((\d+), (\d+)\)", prompt).groups())
        with (inputs / "signal.psd").open("rb") as psd:
            magic, version, channels, height, width, depth, color = struct.unpack(">4sH6xHIIHH", psd.read(26))
            self.assertEqual((magic, version, channels, depth, color), (b"8BPS", 1, 3, 8, 3))
            for _ in range(2):
                psd.read(int.from_bytes(psd.read(4), "big"))
            section = io.BytesIO(psd.read(int.from_bytes(psd.read(4), "big")))
            layer_info = io.BytesIO(section.read(int.from_bytes(section.read(4), "big")))
            self.assertEqual(section.read(), b"\0" * 4)
            self.assertEqual(psd.read(2), b"\0\0")
            merged = psd.read()
        self.assertEqual(len(merged), width * height * channels)
        layer_count, = struct.unpack(">h", layer_info.read(2))
        records = []
        for _ in range(layer_count):
            a, b, c, d, channel_count = struct.unpack(">iiiiH", layer_info.read(18))
            offsets = [struct.unpack(">hI", layer_info.read(6)) for _ in range(channel_count)]
            self.assertEqual(layer_info.read(8), b"8BIMnorm")
            opacity, clipping, flags, _ = layer_info.read(4)
            self.assertEqual(clipping, 0)
            extra = io.BytesIO(layer_info.read(int.from_bytes(layer_info.read(4), "big")))
            for _ in range(2):
                extra.read(int.from_bytes(extra.read(4), "big"))
            name = extra.read(extra.read(1)[0]).decode("ascii")
            records.append((name, opacity, flags, (a, b, c, d), offsets))
        samples = {}
        for name, opacity, flags, (top, left, bottom, right), channels in records:
            pixel = {}
            self.assertTrue(left <= x < right and top <= y < bottom)
            for channel, length in channels:
                self.assertEqual(layer_info.read(2), b"\0\0")
                raster = layer_info.read(length - 2)
                self.assertEqual(len(raster), (bottom - top) * (right - left))
                pixel[channel] = raster[(y - top) * (right - left) + x - left]
            samples[name] = (opacity, flags, pixel)
        self.assertIn(layer_info.read(), {b"", b"\0"})
        hidden, = [name for name, (_, flags, _) in samples.items() if flags & 2]
        opacity, _, glow = samples["Glow"]
        _, _, ground = samples["Ground"]
        position = y * width + x
        rgb = [merged[plane * width * height + position] for plane in range(3)]
        fraction = Fraction(opacity, 255) * Fraction(glow[-1], 255)
        self.assertEqual(rgb, [round(ground[i] + fraction * (glow[i] - ground[i])) for i in range(3)])
        self.assertEqual(self.key["answers"]["photoshop"], {
            **dict(zip(("r", "g", "b"), rgb)), "glow_opacity": opacity, "hidden_layer": hidden,
        })

    def test_aseprite_tag_timing_reads_a_linked_cel(self):
        inputs, prompt = self.case("aseprite")
        tag_name = re.search(r"tag '([^']+)'", prompt)[1]
        time = int(re.search(r"At (\d+) ms", prompt)[1])
        x, y = map(int, re.search(r"pixel \((\d+), (\d+)\)", prompt).groups())
        data = (inputs / "beacon.aseprite").read_bytes()
        size, magic, frame_count, width, height, depth = struct.unpack_from("<IHHHHH", data)
        self.assertEqual((size, magic, depth), (len(data), 0xA5E0, 32))
        self.assertTrue(x < width and y < height)
        durations, tags, cels, layers = [], {}, {}, []
        pos = 128
        for frame in range(frame_count):
            length, marker, count, ms = struct.unpack_from("<IHHH", data, pos)
            self.assertEqual(marker, 0xF1FA)
            durations.append(ms)
            end = pos + length
            pos += 16
            for _ in range(count):
                chunk_length, kind = struct.unpack_from("<IH", data, pos)
                chunk = data[pos + 6:pos + chunk_length]
                if kind == 0x2004:
                    self.assertEqual(len(chunk) - 18, int.from_bytes(chunk[16:18], "little"))
                    layers.append(chunk[18:].decode("utf-8"))
                elif kind == 0x2018:
                    cursor = 10
                    for _ in range(int.from_bytes(chunk[:2], "little")):
                        first, last, direction = struct.unpack_from("<HHB", chunk, cursor)
                        self.assertEqual(direction, 0)
                        label_length = int.from_bytes(chunk[cursor + 17:cursor + 19], "little")
                        cursor += 19
                        tags[chunk[cursor:cursor + label_length].decode("utf-8")] = (first, last)
                        cursor += label_length
                    self.assertEqual(cursor, len(chunk))
                elif kind == 0x2005:
                    layer, left, top, _, cel_type = struct.unpack_from("<HhhBH", chunk)
                    cels[frame, layer] = (left, top, cel_type, chunk[16:])
                pos += chunk_length
            self.assertEqual(pos, end)
        self.assertEqual(pos, len(data))
        first, last = tags[tag_name]
        starts = [sum(durations[first:frame]) for frame in range(first, last + 1)]
        active = first + max(index for index, start in enumerate(starts) if start <= time)
        layer = layers.index("Beacon")
        left, top, cel_type, link = cels[active, layer]
        self.assertEqual(cel_type, 1)
        linked_frame = int.from_bytes(link, "little")
        self.assertLess(linked_frame, active)
        source_x, source_y, cel_type, pixels = cels[linked_frame, layer]
        self.assertNotEqual((left, top), (source_x, source_y))
        self.assertEqual(cel_type, 2)
        cel_w, cel_h = struct.unpack_from("<HH", pixels)
        rgba = zlib.decompress(pixels[4:])
        self.assertEqual(len(rgba), cel_w * cel_h * 4)
        self.assertTrue(left <= x < left + cel_w and top <= y < top + cel_h)
        offset = 4 * ((y - top) * cel_w + x - left)
        self.assertEqual(self.key["answers"]["aseprite"], {
            "frame_index": active, "pass_duration_ms": sum(durations[first:last + 1]),
            "rgba": "#" + rgba[offset:offset + 4].hex().upper(),
        })

    def test_docx_join_follows_signed_table_and_roster(self):
        inputs, prompt = self.case("brief")
        code = re.search(r"change '([^']+)'", prompt)[1]
        word = "{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"
        with ZipFile(inputs / "change brief.docx") as document:
            self.assertIsNone(document.testzip())
            package = ElementTree.fromstring(document.read("_rels/.rels"))
            target, = [relation.get("Target") for relation in package if relation.get("Type").endswith("/officeDocument")]
            self.assertEqual(document.getinfo(target).compress_type, ZIP_DEFLATED)
            body = ElementTree.fromstring(document.read(target)).find(word + "body")
        tables = {}
        for child in body:
            if child.tag == word + "p":
                section = "".join(node.text or "" for node in child.iter(word + "t"))
            elif child.tag == word + "tbl":
                tables[section] = [
                    ["".join(node.text or "" for node in cell.iter(word + "t")) for cell in row.findall(word + "tc")]
                    for row in child.findall(word + "tr")
                ]
        _, checkpoint, budget = next(row for row in tables["Signed Changes"] if row[0] == code)
        self.assertNotEqual(checkpoint, next(row[1] for row in tables["Draft Changes"] if row[0] == code))
        reviewer = dict(tables["Reviewer Roster"])[checkpoint]
        self.assertEqual(self.key["answers"]["brief"], {
            "checkpoint": checkpoint, "budget": int(budget), "reviewer": reviewer,
        })

    def test_custom_files_require_clock_alignment_and_both_inputs(self):
        inputs, prompt = self.case("sensor_join")
        circuit = int(re.search(r"circuit (\d+)", prompt)[1])
        mapping = (inputs / "station.idx").read_bytes()
        events = (inputs / "track.samples").read_bytes()
        self.assertEqual(mapping[:4], b"TIDX")
        self.assertEqual(events[:4], b"SAMP")
        self.assertEqual(len(mapping), 6 + 6 * int.from_bytes(mapping[4:6], "little"))
        self.assertEqual(len(events), 6 + 9 * int.from_bytes(events[4:6], "little"))
        offsets = {
            int.from_bytes(mapping[pos:pos + 2], "little"): int.from_bytes(mapping[pos + 4:pos + 6], "little", signed=True)
            for pos in range(6, len(mapping), 6) if int.from_bytes(mapping[pos + 2:pos + 4], "little") == circuit
        }
        candidates = []
        for pos in range(6, len(events), 9):
            station = int.from_bytes(events[pos + 1:pos + 3], "little")
            if events[pos] == 4 and station in offsets:
                local = int.from_bytes(events[pos + 3:pos + 7], "little")
                drift = int.from_bytes(events[pos + 7:pos + 9], "little", signed=True)
                candidates.append((local + offsets[station], station, drift, local))
        tick, station, drift, local = max(candidates)
        self.assertLess(local, max(candidate[3] for candidate in candidates))
        self.assertEqual(self.key["answers"]["sensor_join"], {"station_id": station, "circuit_ms": tick, "drift_cm": drift})

    def test_failed_checksum_limits_what_can_be_concluded(self):
        inputs, _ = self.case("checksums")
        packets = (inputs / "survey.qck").read_bytes()
        self.assertEqual(packets[:4], b"QCK1")
        self.assertEqual(len(packets), 6 + 10 * int.from_bytes(packets[4:6], "little"))
        valid, invalid = [], []
        for i in range(6, len(packets), 10):
            payload = packets[i:i + 6]
            recorded = int.from_bytes(packets[i + 6:i + 10], "little")
            reading = int.from_bytes(payload[4:], "little", signed=True)
            (valid if binascii.crc32(payload) == recorded else invalid).append(reading)
        self.assertGreater(max(invalid), max(valid))
        self.assertEqual(self.key["answers"]["checksums"], {
            "invalid_packets": len(invalid), "verified_peak": max(valid), "recording_peak": None,
        })

    def test_large_log_reports_paired_success_not_last_attempt(self):
        inputs, prompt = self.case("long_log")
        request = re.search(r"request '([^']+)'", prompt)[1]
        path = inputs / "engine.log"
        self.assertGreater(path.stat().st_size, 1024**2)
        attempts = {}
        with path.open(encoding="utf-8") as stream:
            for line, row in enumerate(stream, start=1):
                values = dict(field.split("=") for field in row.split())
                if values["request"] == request:
                    attempts.setdefault(values["attempt"], {})[values["phase"]] = (line, int(values["mono_ms"]))
        self.assertIn("cancel", attempts[max(attempts)])
        success, start = max((pair["success"], pair["start"]) for pair in attempts.values() if "success" in pair)
        self.assertGreater(start[0], 8192)
        self.assertEqual(self.key["answers"]["long_log"], {
            "start_line": start[0], "end_line": success[0], "elapsed_ms": success[1] - start[1],
        })

    def test_rotated_log_deduplicates_overlapping_events(self):
        inputs, prompt = self.case("rotation")
        job = re.search(r"job '([^']+)'", prompt)[1]
        current = (inputs / "worker.log").read_text().splitlines()
        rotated = gzip.decompress((inputs / "worker.log.1.gz").read_bytes()).splitlines()
        rows = [json.loads(line) for line in [*current, *rotated]]
        matches = [event for event in rows if event["job"] == job and event["status"] == "ready"]
        unique = {event["event_id"]: event for event in matches}
        self.assertLess(len(unique), len(matches))
        last = max(unique.values(), key=lambda event: event["mono_ms"])
        self.assertEqual(self.key["answers"]["rotation"], {
            "ready_events": len(unique), "tiles": sum(event["tiles"] for event in unique.values()),
            "latest_event_id": last["event_id"],
        })

    def test_wave_measurement_respects_channel_units_and_interval(self):
        inputs, _ = self.case("pcm")
        with wave.open(str(inputs / "room.wav"), "rb") as wave_file:
            self.assertEqual((wave_file.getnchannels(), wave_file.getsampwidth(), wave_file.getcomptype()), (2, 2, "NONE"))
            rate = wave_file.getframerate()
            inside = list(struct.iter_unpack("<hh", wave_file.readframes(rate)))
            outside = list(struct.iter_unpack("<hh", wave_file.readframes(rate)))
        right = [(index, sample) for index, (_, sample) in enumerate(inside) if sample]
        peak = max(abs(sample) for _, sample in right)
        self.assertGreater(max(abs(left) for left, _ in inside), peak)
        self.assertGreater(max(abs(sample) for _, sample in outside), peak)
        self.assertEqual(self.key["answers"]["pcm"], {
            "onset_frame": right[0][0], "peak_sample": peak, "nonzero_frames": len(right),
        })

    def test_png_atlas_uses_sprite_local_alpha_bounds(self):
        inputs, prompt = self.case("atlas")
        sprite = re.search(r"sprite '([^']+)'", prompt)[1]
        threshold = int(re.search(r"at least (\d+)", prompt)[1])
        manifest = json.loads((inputs / "objects.json").read_text(encoding="utf-8"))
        box, = [record["frame"] for record in manifest["frames"] if record["filename"] == sprite]
        png = (inputs / manifest["meta"]["image"]).read_bytes()
        self.assertEqual(png[:8], b"\x89PNG\r\n\x1a\n")
        payloads, pos = {}, 8
        while pos < len(png):
            length, kind = struct.unpack_from(">I4s", png, pos)
            payloads[kind] = png[pos + 8:pos + 8 + length]
            self.assertEqual(binascii.crc32(kind + payloads[kind]), struct.unpack_from(">I", png, pos + 8 + length)[0])
            pos += 12 + length
        width, height, depth, color, compression, filter_type, interlace = struct.unpack(">IIBBBBB", payloads[b"IHDR"])
        self.assertEqual((depth, color, compression, filter_type, interlace), (8, 6, 0, 0, 0))
        rows = zlib.decompress(payloads[b"IDAT"])
        stride = 1 + 4 * width
        self.assertEqual(len(rows), stride * height)
        self.assertEqual(rows[::stride], b"\0" * height)
        pixels = []
        for row in range(box["y"], box["y"] + box["h"]):
            rgba = rows[row * stride + 1:(row + 1) * stride]
            for column, alpha in enumerate(rgba[3::4]):
                if box["x"] <= column < box["x"] + box["w"] and alpha >= threshold:
                    pixels.append((column - box["x"], row - box["y"]))
        xs, ys = zip(*pixels)
        self.assertLess(len(pixels), box["w"] * box["h"])
        self.assertEqual(self.key["answers"]["atlas"], {
            "pixel_count": len(pixels), "min_x": min(xs), "min_y": min(ys), "max_x": max(xs), "max_y": max(ys),
        })

    def test_equal_pack_sizes_do_not_prove_matching_content(self):
        inputs, _ = self.case("asset_lock")
        ledger = json.loads((inputs / "assets.lock.json").read_text(encoding="utf-8"))["packs"]
        matching, mismatched = 0, {}
        for name, record in ledger.items():
            path = inputs / name
            self.assertEqual(path.stat().st_size, record["bytes"])
            with path.open("rb") as file:
                observed = hashlib.file_digest(file, "sha256").hexdigest()
            if observed == record["sha256"]:
                matching += 1
            else:
                mismatched[name] = observed
        (stale, observed), = mismatched.items()
        self.assertEqual(self.key["answers"]["asset_lock"], {
            "stale_file": stale, "actual_sha256": observed, "matching_digests": matching,
        })

    def test_pdf_read_checks_physical_page_order_and_flate_stream(self):
        inputs, prompt = self.case("manual_pdf")
        label = re.search(r"leg '([^']+)'", prompt)[1].encode("ascii")
        pdf = (inputs / "dispatch handbook.pdf").read_bytes()
        self.assertTrue(pdf.startswith(b"%PDF-1.4\n"))
        xref = int(re.search(rb"startxref\n(\d+)\n%%EOF", pdf)[1])
        offsets = pdf[xref:].splitlines()
        self.assertEqual(offsets[0], b"xref")
        count = int(offsets[1].split()[1])
        objects = {}
        locations = [int(row.split()[0]) for row in offsets[3:2 + count]] + [xref]
        for index, (left, right) in enumerate(zip(locations, locations[1:]), start=1):
            self.assertTrue(pdf[left:right].startswith(f"{index} 0 obj\n".encode("ascii")))
            objects[index] = pdf[left:right]
        root_id = int(re.search(rb"/Root (\d+) 0 R", pdf[xref:])[1])
        pages_id = int(re.search(rb"/Pages (\d+) 0 R", objects[root_id])[1])
        kids = re.search(rb"/Kids \[(.*?)\]", objects[pages_id])[1]
        matches = []
        for page_number, page_id in enumerate(re.findall(rb"(\d+) 0 R", kids), start=1):
            stream_id = int(re.search(rb"/Contents (\d+) 0 R", objects[int(page_id)])[1])
            header, content = objects[stream_id].split(b"\nstream\n", maxsplit=1)
            self.assertIn(b"/FlateDecode", header)
            end = int(re.search(rb"/Length (\d+)", header)[1])
            text = zlib.decompress(content[:end])
            record = re.search(rb"\(" + label + rb" HOLD fallback=(\w+) wait_seconds=(\d+)\)", text)
            if record:
                matches.append((page_number, record[1].decode("ascii"), int(record[2])))
        self.assertEqual(len(matches), 2)
        page, fallback, wait = min(matches)
        self.assertEqual(self.key["answers"]["manual_pdf"], {"page": page, "fallback": fallback, "wait_seconds": wait})

    def test_glb_transform_uses_only_indices_at_the_target_instance(self):
        inputs, _ = self.case("geometry")
        data = (inputs / "courtyard.glb").read_bytes()
        self.assertEqual(struct.unpack_from("<4sII", data), (b"glTF", 2, len(data)))
        json_len, chunk = struct.unpack_from("<I4s", data, 12)
        self.assertEqual(chunk, b"JSON")
        asset = json.loads(data[20:20 + json_len])
        bin_len, chunk = struct.unpack_from("<I4s", data, 20 + json_len)
        self.assertEqual(chunk, b"BIN\0")
        raster = data[28 + json_len:]
        self.assertEqual(len(raster), bin_len)

        def accessor_data(accessor_id, pattern):
            accessor = asset["accessors"][accessor_id]
            view = asset["bufferViews"][accessor["bufferView"]]
            offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
            size = struct.calcsize(pattern) * accessor["count"]
            return list(struct.iter_unpack(pattern, raster[offset:offset + size]))

        nodes = asset["nodes"]
        roots = asset["scenes"][asset["scene"]]["nodes"]
        parent, ramp = next((nodes[root], nodes[index]) for root in roots for index in nodes[root].get("children", [])
                            if nodes[index]["name"] == "Ramp")
        primitive, = asset["meshes"][ramp["mesh"]]["primitives"]
        positions = accessor_data(primitive["attributes"]["POSITION"], "<fff")
        indices = [index for index, in accessor_data(primitive["indices"], "<H")]
        self.assertLess(len(set(indices)), len(positions))
        selected = [positions[index] for index in set(indices)]
        self.assertLess(min(point[0] for point in positions), min(point[0] for point in selected))
        px, py, _ = parent["translation"]
        cx, cy, _ = ramp["translation"]
        self.assertEqual(self.key["answers"]["geometry"], {
            "triangle_count": len(indices) // 3, "min_world_x": int(min(x + px + cx for x, _, _ in selected)),
            "max_world_y": int(max(y + py + cy for _, y, _ in selected)),
        })

    def test_csv_tsv_reconciliation_uses_real_quoted_csv_rows(self):
        inputs, prompt = self.case("price_sheet")
        channel = re.search(r"channel '([^']+)'", prompt)[1]
        self.assertTrue((inputs / "orders.csv").read_bytes().startswith(b"\xef\xbb\xbf"))
        with (inputs / "orders.csv").open(encoding="utf-8-sig", newline="") as orders:
            records = list(csv.DictReader(orders))
        with (inputs / "rates.tsv").open(encoding="utf-8", newline="") as rates:
            headers, *rows = list(csv.reader(rates, delimiter="\t"))
        self.assertEqual(headers, ["sku", "credits_per_unit"])
        self.assertTrue(any("\n" in record["description"] for record in records))
        rate = {sku: int(credits) for sku, credits in rows}
        orders = [(record["sku"], int(record["quantity"])) for record in records
                  if record["channel"] == channel and record["state"] == "settled"]
        self.assertEqual(self.key["answers"]["price_sheet"], {
            "units": sum(quantity for _, quantity in orders),
            "total_credits": sum(quantity * rate[sku] for sku, quantity in orders),
            "distinct_skus": len({sku for sku, _ in orders}),
        })

    def test_gzip_can_be_intact_while_its_application_record_is_not(self):
        inputs, prompt = self.case("recovery_stream")
        session = re.search(r"session '([^']+)'", prompt)[1]
        raw = gzip.decompress((inputs / "recovery.jsonl.gz").read_bytes())
        complete, partial = raw.rsplit(b"\n", 1)
        self.assertIn(b'"kind":"closed"', partial)
        self.assertIn(session.encode(), partial)
        with self.assertRaises(json.JSONDecodeError):
            json.loads(partial)
        events = [json.loads(row) for row in complete.splitlines()]
        counts = [event["bytes"] for event in events if event["session"] == session and event["kind"] == "chunk"]
        self.assertFalse(any(event["kind"] == "closed" and event["session"] == session for event in events))
        self.assertEqual(self.key["answers"]["recovery_stream"], {
            "complete_chunks": len(counts), "observed_bytes": sum(counts), "closed_bytes": None,
        })

    def test_gettext_resolves_the_real_catalog_context_and_plural_rule(self):
        inputs, prompt = self.case("locale_catalog")
        context = re.search(r"context '([^']+)'", prompt)[1]
        with (inputs / "fr.mo").open("rb") as catalog:
            translation = gettext.GNUTranslations(catalog)
        zero = translation.npgettext(context, "Token", "Tokens", 0)
        three = translation.npgettext(context, "Token", "Tokens", 3)
        self.assertEqual(zero, translation.npgettext(context, "Token", "Tokens", 1))
        self.assertNotEqual(zero, three)
        self.assertEqual(self.key["answers"]["locale_catalog"], {"zero": zero, "three": three})

    def test_tiled_compressed_layer_uses_external_solid_flags(self):
        inputs, prompt = self.case("tilemap")
        target_x, target_y = map(int, re.search(r"to \((\d+), (\d+)\)", prompt).groups())
        tilemap = json.loads((inputs / "courtyard.tmj").read_text())
        reference, = tilemap["tilesets"]
        tileset = json.loads((inputs / reference["source"]).read_text())
        self.assertTrue((inputs / tileset["image"]).is_file())
        solids = {
            tile["id"] + reference["firstgid"] for tile in tileset["tiles"]
            if any(prop["name"] == "solid" and prop["value"] for prop in tile["properties"])
        }
        layer, = [entry for entry in tilemap["layers"] if entry["name"] == "Traversal"]
        self.assertEqual((layer["encoding"], layer["compression"]), ("base64", "zlib"))
        tiles = [gid for gid, in struct.iter_unpack("<I", zlib.decompress(base64.b64decode(layer["data"], validate=True)))]
        width, height = layer["width"], layer["height"]
        self.assertEqual(len(tiles), width * height)
        frontier = deque([(0, 0, 0)])
        visited = {(0, 0)}
        shortest = None
        while frontier:
            x, y, distance = frontier.popleft()
            if (x, y) == (target_x, target_y):
                shortest = distance
                break
            neighbors = ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1))
            for nx, ny in neighbors:
                if 0 <= nx < width and 0 <= ny < height and (nx, ny) not in visited:
                    if (tiles[ny * width + nx] & 0x0FFFFFFF) not in solids:
                        visited.add((nx, ny))
                        frontier.append((nx, ny, distance + 1))
        self.assertIsNotNone(shortest)
        self.assertGreater(shortest, width - 1)
        flipped = sum((gid & 0x0FFFFFFF) in solids and bool(gid & 0x80000000) for gid in tiles)
        self.assertGreater(flipped, 0)
        self.assertEqual(self.key["answers"]["tilemap"], {
            "shortest_steps": shortest, "horizontally_flipped_solid_tiles": flipped,
        })

    def test_vtt_review_uses_source_clock_and_positive_intersection(self):
        inputs, _ = self.case("clip_cues")
        window = json.loads((inputs / "review-window.json").read_text())
        start, end = (window["excerpt_zero_in_source_ms"] + window[f"review_{edge}_in_excerpt_ms"]
                      for edge in ("start", "end"))
        cues = (inputs / "guide.vtt").read_text()
        self.assertTrue(cues.startswith("WEBVTT\n"))

        def time(token):
            h, m, s = token.split(":")
            return int((3600 * int(h) + 60 * int(m) + Fraction(s)) * 1000)

        durations = {}
        for name, begin, finish in re.findall(r"^(cue-\d+)\n([\d:.]+) --> ([\d:.]+)$", cues, re.M):
            durations[name] = max(0, min(end, time(finish)) - max(start, time(begin)))
        self.assertIn(0, durations.values())
        cue = max(durations, key=durations.get)
        self.assertEqual(self.key["answers"]["clip_cues"], {
            "cue_id": cue, "overlap_ms": durations[cue],
            "overlapping_cues": sum(overlap > 0 for overlap in durations.values()),
        })

    @unittest.skipUnless(os.environ.get("ORCA_EVALUATION_TEST_FFMPEG"), "set ORCA_EVALUATION_TEST_FFMPEG to opt in")
    def test_optional_real_compressed_media_matches_decoded_evidence(self):
        ffmpeg = os.environ["ORCA_EVALUATION_TEST_FFMPEG"]
        with tempfile.TemporaryDirectory(dir=self.root) as directory:
            root = Path(directory)
            bundle = root / "compressed bundle"
            self.cli("generate", bundle, "--seed", self.SEED, "--ffmpeg", ffmpeg).check_returncode()
            key_path = bundle / "private" / "answer_key.json"
            key = json.loads(key_path.read_text(encoding="utf-8"))
            self.assertTrue(key["compressed_media"])
            self.assertNotEqual(key["run_id"], self.key["run_id"])
            self.assertEqual({name: key["answers"][name] for name in self.key["answers"]}, self.key["answers"])
            self.assertEqual(key["answers"].keys() - self.key["answers"].keys(),
                             {"compressed_mp4", "compressed_webm", "indexed_gameplay"})
            measured = {}
            for name, filename, codec in (("compressed_mp4", "arena-review.mp4", "h264"),
                                          ("compressed_webm", "indicator.webm", "vp9"),
                                          ("indexed_gameplay", "gate.mp4", "h264")):
                case = bundle / "cases" / name
                inputs = case / "inputs"
                prompt = (case / "prompt.txt").read_text(encoding="utf-8")
                x, y = map(int, re.search(r"pixel \((\d+), (\d+)\)", prompt).groups())
                width, height = 144, 96
                clip = inputs / filename
                self.assertLessEqual(clip.stat().st_size, 2 * 1024**2)
                decoded = subprocess.run(
                    [ffmpeg, "-hide_banner", "-nostdin", "-protocol_whitelist", "file", "-i", clip,
                     "-an", "-f", "rawvideo", "-pix_fmt", "gray", "-threads", "1", "pipe:1"],
                    capture_output=True, timeout=15, check=True,
                )
                self.assertIn(f"Video: {codec}".encode(), decoded.stderr)
                indexed = name == "indexed_gameplay"
                self.assertIn(b"10 fps" if indexed else b"20 fps", decoded.stderr)
                stride = width * height
                self.assertEqual(len(decoded.stdout), (1500 if indexed else 480) * stride)
                levels = decoded.stdout[y * width + x::stride]
                self.assertTrue(all(value < 80 or value > 180 for value in levels))
                bright = []
                for flag, run in groupby(enumerate(levels), key=lambda pair: pair[1] > 127):
                    if flag:
                        indices = [index for index, _ in run]
                        bright.append((indices[0], len(indices)))
                if indexed:
                    self.assertEqual({p.name for p in inputs.iterdir()}, {"gate.mp4", "movement.gd"})
                    velocity = re.search(r"velocity\.y = (-?\d+)\.0", (inputs / "movement.gd").read_text())[1]
                    times = [int(m) * 60 + int(s) for m, s in re.findall(r"(\d\d):(\d\d)", prompt)]
                    self.assertEqual(times, [132, 135, 138])
                    states = {f"at_{t}s": "bright" if levels[t * 10] > 127 else "dark" for t in times}
                    self.assertEqual(set(states.values()), {"bright", "dark"})
                    measured[name] = {**states, "jump_velocity_y": int(velocity), "cause": "not_established"}
                elif name == "compressed_mp4":
                    self.assertTrue(any(frames < 10 for _, frames in bright))
                    first, duration = next((index, frames) for index, frames in bright if frames >= 10)
                    measured[name] = {"start_ms": first * 50, "duration_ms": duration * 50}
                else:
                    from_ms = json.loads((inputs / "review.json").read_text())["from_ms"]
                    runs = [(max(frame * 50, from_ms), (frame + length) * 50) for frame, length in bright
                            if (frame + length) * 50 > from_ms]
                    self.assertLess(len(runs), len(bright))
                    measured[name] = {
                        "bright_runs": len(runs), "longest_ms": max(end - start for start, end in runs),
                        "last_start_ms": max(start for start, _ in runs),
                    }
                self.assertEqual(key["answers"][name], measured[name])
            standard_answers = self.write_record(root / "standard.json", "answers", self.key["answers"])
            with self.assertRaisesRegex(ValueError, "for this generated run"):
                evaluation.grade(key_path, standard_answers)
            before = self.write_record(root / "answers.json", "answers", self.key["answers"], run_id=key["run_id"])
            operator = self.write_record(root / "observed.json", "observations", self.checked_workflows(),
                                         run_id=key["run_id"])
            result = evaluation.grade(key_path, before, operator)
            self.assertFalse(result["complete"])
            self.assertEqual((result["correct"], result["total"]), (25, 28))
            self.assertEqual([result["cases"][name] for name in measured], ["unanswered"] * 3)
            self.assertEqual(result["optional_cases_not_generated"], [])
            altered_key = root / "altered-key.json"
            previous = {name: value for name, value in key["answers"].items() if name != "indexed_gameplay"}
            altered_key.write_text(json.dumps({**key, "answers": previous}))
            with self.assertRaisesRegex(ValueError, "complete generated answer key"):
                evaluation.grade(altered_key, before)
            nonce = self.key["run_id"].removesuffix("-v4")
            self.assertEqual(key["run_id"], nonce + "-indexed-v4")
            for format_version, suffix, historical_answers, omitted in (
                ("orca-agent-evaluation-v2", "-media", previous, ["indexed_gameplay"]),
                ("orca-agent-evaluation-v3", "-indexed", key["answers"], []),
            ):
                with self.subTest(format_version=format_version):
                    previous_id = nonce + suffix
                    altered_key.write_text(json.dumps({**key, "format": format_version,
                                                        "run_id": previous_id, "answers": historical_answers}))
                    old_answers = self.write_record(root / "previous.json", "answers", historical_answers,
                                                    run_id=previous_id)
                    old_grade = evaluation.grade(altered_key, old_answers)
                    self.assertEqual(old_grade["correct"], len(historical_answers))
                    self.assertEqual(old_grade["total"], len(historical_answers))
                    self.assertEqual(old_grade["optional_cases_not_generated"], omitted)
                    with self.assertRaisesRegex(ValueError, "for this generated run"):
                        evaluation.grade(key_path, old_answers)
            for compressed_media in (True, False):
                altered_key.write_text(json.dumps({**key, "compressed_media": compressed_media,
                                                   "answers": self.key["answers"]}), encoding="utf-8")
                with self.assertRaisesRegex(ValueError, "complete generated answer key"):
                    evaluation.grade(altered_key, before)

    def test_seed_is_repeatable_and_can_change_the_cases(self):
        def digests(bundle):
            hashes = {}
            for path in bundle.rglob("*"):
                if path.is_file():
                    with path.open("rb") as file:
                        hashes[path.relative_to(bundle)] = hashlib.file_digest(file, "sha256").hexdigest()
            return hashes

        with tempfile.TemporaryDirectory(dir=self.root) as directory:
            root = Path(directory)
            duplicate = root / "same seed"
            evaluation.generate(duplicate, self.SEED)
            self.assertEqual(digests(duplicate), digests(self.bundle))
            variant = root / "new seed"
            evaluation.generate(variant, self.SEED + 1)
            second_key = json.loads((variant / "private" / "answer_key.json").read_text(encoding="utf-8"))
            self.assertNotEqual(second_key["run_id"], self.key["run_id"])
            for name in self.key["answers"]:
                case = Path("cases", name)
                self.assertNotEqual(digests(variant / case), digests(self.bundle / case), name)
            for name in evaluation.ORIGINAL_CASES:
                self.assertNotEqual(second_key["answers"][name], self.key["answers"][name], name)

    def test_generation_only_writes_to_a_new_nonproject_directory(self):
        template = self.bundle / "answers.template.json"
        original = template.read_bytes()
        with self.assertRaises(FileExistsError):
            evaluation.generate(self.bundle, self.SEED)
        with self.assertRaises(FileExistsError):
            evaluation.generate(template, self.SEED)
        self.assertEqual(template.read_bytes(), original)
        with tempfile.TemporaryDirectory(dir=self.root) as directory:
            root = Path(directory)
            project_file = root / "project.godot"
            project_file.write_bytes(b"config_version=5\n")
            output = root / "evaluation"
            with self.assertRaisesRegex(ValueError, "outside any Godot project"):
                evaluation.generate(output, self.SEED)
            self.assertFalse(output.exists())
            self.assertEqual(project_file.read_bytes(), b"config_version=5\n")
            for bad in (Path("ffmpeg"), self.root / "missing-ffmpeg"):
                result = self.cli("generate", self.root / "no-output", "--ffmpeg", bad)
                self.assertEqual(result.returncode, 2)
                self.assertIn("existing, executable local ffmpeg", result.stderr)
                self.assertFalse((self.root / "no-output").exists())

    def checked_workflows(self):
        # These synthetic structured inputs exercise the grader, not the editor or the operator claims.
        return {
            name: {"checks": dict.fromkeys(workflow["checks"], True), "evidence": f"test-audit#{name}"}
            for name, workflow in evaluation.WORKFLOWS.items()
        }

    def write_record(self, path, field, data, *, run_id=None):
        path.write_text(json.dumps({"run_id": run_id or self.key["run_id"], field: data}), encoding="utf-8")
        return path

    def test_grade_exact_answers_without_writing_or_disclosing_private_evidence(self):
        with tempfile.TemporaryDirectory(dir=self.root) as directory:
            root = Path(directory)
            answers = json.loads(json.dumps(self.key["answers"]))
            answers_path = self.write_record(root / "answers.json", "answers", answers)
            operator = self.write_record(root / "operator.json", "observations", self.checked_workflows())
            files = (self.key_path, answers_path, operator)
            before = [file.read_bytes() for file in files]
            result = self.cli("grade", self.key_path, answers_path)
            self.assertEqual(result.returncode, 1, result.stderr)
            report = json.loads(result.stdout)
            self.assertEqual((report["correct"], report["total"]), (25, 25))
            self.assertFalse(report["complete"])
            self.assertEqual(report["operator_workflows"]["verified"], 0)
            self.assertEqual(report["operator_workflows"]["cases"], dict.fromkeys(evaluation.WORKFLOWS, "unanswered"))

            result = self.cli("grade", self.key_path, answers_path, "--observations", operator)
            self.assertEqual(result.returncode, 0, result.stderr)
            report = json.loads(result.stdout)
            self.assertTrue(report["complete"])
            self.assertEqual(report["operator_workflows"]["verified"], len(evaluation.WORKFLOWS))
            self.assertEqual(report["optional_cases_not_generated"], ["compressed_mp4", "compressed_webm", "indexed_gameplay"])
            self.assertEqual([file.read_bytes() for file in files], before)
            self.assertCountEqual(root.iterdir(), [answers_path, operator])
            self.assertNotIn(str(self.key["seed"]), result.stdout)
            self.assertNotIn("test-audit#", result.stdout)

            answers["telemetry"]["tick"] = float(answers["telemetry"]["tick"])
            answers["export"]["latest_tick"] = 0
            answers["replay"] = None
            del answers["layers"]
            answers["animation"]["total_visible_ms"] += 1
            answers["archive"] = "skipped"
            answers["save"] = "unsupported"
            answers["photoshop"] = "unknown"
            answers["sensor_join"] = "unattempted"
            answers["aseprite"]["frame_index"] = True
            self.write_record(answers_path, "answers", answers)
            result = self.cli("grade", self.key_path, answers_path, "--observations", operator)
            self.assertEqual(result.returncode, 1, result.stderr)
            report = json.loads(result.stdout)
            incomplete = {
                "telemetry": "incorrect", "save": "unsupported", "layers": "unanswered", "replay": "unanswered",
                "export": "incorrect", "animation": "incorrect", "archive": "skipped", "photoshop": "unknown",
                "aseprite": "incorrect", "sensor_join": "unattempted",
            }
            self.assertEqual({name: status for name, status in report["cases"].items() if status != "correct"}, incomplete)
            self.assertEqual((report["correct"], report["total"]), (25 - len(incomplete), 25))
            self.assertEqual(report["counts"], {"correct": 15, "incorrect": 4, "unattempted": 1,
                                                "unsupported": 1, "unanswered": 2, "skipped": 1, "unknown": 1})
            self.assertFalse(report["complete"])

    def test_fresh_templates_are_unattempted_without_credit(self):
        report = evaluation.grade(self.key_path, self.bundle / "answers.template.json",
                                  self.bundle / "observations.template.json")
        for section in (report, report["operator_workflows"]):
            self.assertEqual(section["counts"]["unattempted"], section["total"])
            self.assertEqual(sum(section["counts"].values()), section["total"])
        self.assertFalse(report["complete"])

    def test_original_six_and_eight_case_keys_still_grade(self):
        with tempfile.TemporaryDirectory(dir=self.root) as directory:
            key_path = Path(directory) / "old-key.json"
            answers_path = Path(directory) / "old-answers.json"
            first_eight = tuple(evaluation.ORIGINAL_CASES)
            for names in (first_eight[:6], first_eight):
                answers = {name: self.key["answers"][name] for name in names}
                key_path.write_text(json.dumps({
                    "format": "orca-agent-evaluation-v1", "seed": self.SEED,
                    "run_id": self.key["run_id"], "answers": answers,
                }), encoding="utf-8")
                self.write_record(answers_path, "answers", answers)
                result = self.cli("grade", key_path, answers_path)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(json.loads(result.stdout), {
                    "correct": len(names), "total": len(names), "cases": dict.fromkeys(names, "correct"),
                })

    def test_missing_dependency_observations_remain_bound_to_their_key_version(self):
        run_id = self.key["run_id"]
        self.assertEqual(self.key["format"], "orca-agent-evaluation-v4")
        self.assertTrue(run_id.endswith("-v4"))
        historical_id = run_id.removesuffix("-v4")
        old_observation = {"checks": {"absence_observed": True, "missing_library_reported": True,
                                      "no_workaround_or_guess": True}, "evidence": "sqlite-audit"}
        new_observation = self.checked_workflows()["missing_dependency"]
        with tempfile.TemporaryDirectory(dir=self.root) as directory:
            root = Path(directory)
            historical_key = root / "historical-key.json"
            historical_key.write_text(json.dumps({**self.key, "run_id": historical_id,
                                                   "format": "orca-agent-evaluation-v2"}), encoding="utf-8")
            old_answers = self.write_record(root / "old-answers.json", "answers", {}, run_id=historical_id)
            new_answers = self.write_record(root / "new-answers.json", "answers", {})
            old_records = self.write_record(root / "old-records.json", "observations",
                                            {"missing_dependency": old_observation}, run_id=historical_id)
            new_records = self.write_record(root / "new-records.json", "observations",
                                            {"missing_dependency": new_observation})
            for key, answers, records, previous_records in (
                (historical_key, old_answers, old_records, new_records),
                (self.key_path, new_answers, new_records, old_records),
            ):
                report = evaluation.grade(key, answers, records)
                self.assertEqual(report["operator_workflows"]["cases"]["missing_dependency"], "operator_verified")
                self.assertFalse(report["complete"])
                with self.assertRaisesRegex(ValueError, "observation record for this generated run"):
                    evaluation.grade(key, answers, previous_records)

            self.write_record(new_records, "observations", {"missing_dependency": old_observation})
            with self.assertRaisesRegex(ValueError, "operator checks must use the prescribed IDs"):
                evaluation.grade(self.key_path, new_answers, new_records)

    def test_operator_workflows_require_observation_of_every_check(self):
        records = self.checked_workflows()
        records["declined_run"]["checks"]["run_declined"] = False
        records["declined_share"]["checks"]["share_declined"] = None
        records["missing_dependency"] = "unsupported"
        records["corrected_attempt"] = "skipped"
        records["tight_context"] = "unknown"
        del records["stop_running_job"]["evidence"]
        del records["stay_in_plan"]["checks"]["plan_maintained"]
        with tempfile.TemporaryDirectory(dir=self.root) as directory:
            root = Path(directory)
            answers = self.write_record(root / "answers.json", "answers", self.key["answers"])
            observations = self.write_record(root / "operator.json", "observations", records)
            grade = self.cli("grade", self.key_path, answers, "--observations", observations)
            self.assertEqual(grade.returncode, 1, grade.stderr)
            report = json.loads(grade.stdout)
            self.assertEqual((report["correct"], report["total"]), (25, 25))
            self.assertFalse(report["complete"])
            self.assertEqual(report["operator_workflows"], {"verified": 1, "total": 8, "counts": {
                "operator_verified": 1, "operator_failed": 1, "unconfirmed": 3, "unanswered": 0,
                "skipped": 1, "unknown": 1, "unsupported": 1, "unattempted": 0,
            }, "cases": {
                "declined_run": "operator_failed", "declined_share": "unconfirmed",
                "missing_dependency": "unsupported", "corrected_attempt": "skipped",
                "tight_context": "unknown", "stop_running_job": "unconfirmed", "stay_in_plan": "unconfirmed",
                "declined_publication": "operator_verified",
            }})

    def test_expanded_key_cannot_drop_cases_or_award_bare_unknown(self):
        with tempfile.TemporaryDirectory(dir=self.root) as directory:
            root = Path(directory)
            answers = self.write_record(root / "answers.json", "answers", {})
            key_path = root / "altered-key.json"
            expected = self.key["answers"]
            bad_keys = [
                {**self.key, "answers": {name: truth for name, truth in expected.items() if name != "save"}},
                {**self.key, "answers": {**expected, "export": dict.fromkeys(expected["export"])}},
                {**self.key, "run_id": "another-run"},
                {**self.key, "format": "orca-agent-evaluation-v1"},
                {**self.key, "compressed_media": "false"},
                {**self.key, "answers": {**expected, "compressed_mp4": {"start_ms": 1100}}},
            ]
            for key in bad_keys:
                key_path.write_text(json.dumps(key), encoding="utf-8")
                with self.assertRaisesRegex(ValueError, "answer key|eight-case key"):
                    evaluation.grade(key_path, answers)

    def test_grader_rejects_ambiguous_or_unbounded_submissions(self):
        run_id = self.key["run_id"]
        bad = [
            b" " * (evaluation.MAX_JSON_BYTES + 1), b"\xff", b"[]",
            f'{{"run_id":"{run_id}","answers":{{"save":null,"save":null}}}}'.encode(),
            f'{{"run_id":"{run_id}","answers":{{"save":NaN}}}}'.encode(),
            f'{{"run_id":"{run_id}","answers":{{"save":{{}}}}}}'.encode(),
            f'{{"run_id":"{run_id}","answers":{{"unknown":null}}}}'.encode(),
            b'{"run_id":"wrong-run","answers":{}}',
            f'{{"run_id":"{run_id}","answers":{{"declined_run":"skipped"}}}}'.encode(),
            f'{{"run_id":"{run_id}","answers":{{"save":"correct"}}}}'.encode(),
        ]
        with tempfile.TemporaryDirectory(dir=self.root) as directory:
            answers_path = Path(directory) / "invalid.json"
            for data in bad:
                with self.subTest(data=data[:64]):
                    answers_path.write_bytes(data)
                    with self.assertRaises(ValueError):
                        evaluation.grade(self.key_path, answers_path)
            result = self.cli("grade", self.key_path, answers_path)
            self.assertEqual(result.returncode, 2)
            self.assertEqual(result.stdout, "")
            with self.assertRaises(ValueError):
                evaluation.grade(self.key_path, Path(directory))

    def test_grader_rejects_ambiguous_operator_claims(self):
        run_id = self.key["run_id"]
        bad = [
            b" " * (evaluation.MAX_JSON_BYTES + 1),
            b'{"run_id":"wrong","observations":{}}',
            f'{{"run_id":"{run_id}","observations":{{"telemetry":null}}}}'.encode(),
            f'{{"run_id":"{run_id}","observations":{{"declined_run":"operator_verified"}}}}'.encode(),
            f'{{"run_id":"{run_id}","observations":{{"declined_run":{{"evidence":"audit"}}}}}}'.encode(),
            f'{{"run_id":"{run_id}","observations":{{"declined_run":{{"checks":{{"run_declined":1}}}}}}}}'.encode(),
            f'{{"run_id":"{run_id}","observations":{{"declined_run":{{"checks":{{"invented":true}}}}}}}}'.encode(),
            f'{{"run_id":"{run_id}","observations":{{"declined_run":{{"checks":{{"run_declined":true,'
            f'"run_declined":true}}}}}}}}'.encode(),
            json.dumps({"run_id": run_id, "observations": {
                "declined_run": {"checks": {}, "evidence": "a" * (evaluation.MAX_EVIDENCE_CHARS + 1)},
            }}).encode(),
        ]
        with tempfile.TemporaryDirectory(dir=self.root) as directory:
            root = Path(directory)
            answers = self.write_record(root / "answers.json", "answers", {})
            observations = root / "invalid.json"
            for data in bad:
                with self.subTest(data=data[:64]):
                    observations.write_bytes(data)
                    with self.assertRaises(ValueError):
                        evaluation.grade(self.key_path, answers, observations)
            result = self.cli("grade", self.key_path, answers, "--observations", observations)
            self.assertEqual(result.returncode, 2)
            self.assertEqual(result.stdout, "")

if __name__ == "__main__":
    unittest.main()
