"""Scripted peer and independent source/PNG checks for disposable Godot workflows."""

from collections import Counter
from functools import lru_cache
import base64
import hashlib
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import time
import zlib

from fixtures.isolated_runner_fixture import ProofError, digest, require
from fixtures.pdf_fixture import text_pdf
from isolated_workflow_test import INSPECT, LIST, RUN, RUNTIME, call, fixture_peer, status_reply, workflow_settings


IMPORT = "propose_isolated_artifact_import"
WIDTH, HEIGHT, FRAMES = 320, 270, 1500
HEADER = b"YUV4MPEG2 W320 H270 F10:1 Ip A1:1 Cmono\n"
FRAME_HEADER = b"FRAME\n"
FRAME_BYTES = WIDTH * HEIGHT
RECORDING_SIZE = len(HEADER) + FRAMES * (len(FRAME_HEADER) + FRAME_BYTES)
TRANSITION_FRAME = 1363
COARSE, REFINED = (135997, 138407), (136299, 136300)
TARGET = "res://preview.png"
SCRIPT = "res://movement.gd"
MOVEMENT = "extends CharacterBody2D\n\nfunc jump() -> void:\n\tvelocity.y = -180.0\n"
PATCHED = MOVEMENT.replace("-180.0", "-220.0")
PNG_AWK = Path(__file__).with_name("fixtures").joinpath("isolated_preview_png.awk").read_text(encoding="ascii")
CSV_HIT = '5750,"air,dash",locked'
LOG_HIT = "GA6_LOG_8003 dash transitions to grounded"
PDF_HIT = "GA6_PAGE12_SEARCH_HIT"
INSPECTION = "inspect_attachment"
IMPORT_CONTROLS = {
    "reject": "rejected", "occupied": "changed", "exists": "unoccupied", "dirty": "unsaved",
    "stale": "no longer current", "stop": "", "copy-only": "import was not verified", "stop-after-copy": "",
}


def frame_program():
    return f"""\
set -o pipefail
test "$#" = 2
test "$1" -ge 0 && test "$2" -gt "$1" && test "$2" -lt 150000
test "$(/fixture/busybox dd if=/inputs/0 bs=1 count={len(HEADER)} status=none)" = '{HEADER.decode().strip()}'
printf '{{"kind":"frames","source_width":320,"source_height":270,"requested_ms":[%s,%s],"actual_us":[%s,%s]}}\\n' \\
  "$1" "$2" "$(($1 / 100 * 100000))" "$(($2 / 100 * 100000))" > /work/summary.json
for time do
  marker=$(({len(HEADER)} + time / 100 * {FRAME_BYTES + len(FRAME_HEADER)}))
  test "$(/fixture/busybox dd if=/inputs/0 bs=1 skip="$marker" count=6 status=none)" = FRAME
  /fixture/busybox dd if=/inputs/0 bs=4096 iflag=skip_bytes,count_bytes skip="$((marker + 6))" count={FRAME_BYTES} status=none
done | /fixture/busybox od -An -v -tu1 | /fixture/busybox awk '
{PNG_AWK}
BEGIN {{
  for (y = 0; y < 8; y++)
    for (x = 0; x < 8; x++)
      selected[int((y + .5)*270/8)*320 + int((x + .5)*320/8)] = (y*16 + x)*3
}}
{{
  for (i = 1; i <= NF; i++) {{
    offset = seen % {FRAME_BYTES}
    if (offset in selected) {{
      at = selected[offset] + (seen >= {FRAME_BYTES} ? 24 : 0)
      rgb[at] = rgb[at + 1] = rgb[at + 2] = $i
    }}
    seen++
  }}
}}
END {{ if (seen != 2*{FRAME_BYTES}) exit 32; write_png(16, 8) }}
' > /work/preview.png
"""


def grid_program(layered):
    parse = """\
NR == 1 { if ($0 != "ORCALAY1 8 8 2") exit 31; next }
{
  if (NF != 4 || NR > 129) exit 32
  for (i = 1; i <= 4; i++) if ($i !~ /^[0-9]+$/ || $i > 255) exit 33
  at = ((NR - 2) % 64)*3
  for (i = 1; i <= 3; i++) rgb[at+i-1] = int(($i*$4 + rgb[at+i-1]*(255-$4)+127)/255)
}
END { if (NR != 129) exit 34; write_png(8, 8) }
""" if layered else """\
NR == 1 { if ($0 != "P2") exit 31; next }
NR == 2 { if ($0 != "8 8") exit 32; next }
NR == 3 { if ($0 != "255") exit 33; next }
{
  for (i = 1; i <= NF; i++) {
    if ($i !~ /^[0-9]+$/ || $i > 255 || pixels >= 64) exit 34
    at = 3*pixels++
    rgb[at] = rgb[at+1] = rgb[at+2] = $i
  }
}
END { if (pixels != 64) exit 35; write_png(8, 8) }
"""
    summary = {"kind": "layers" if layered else "grid", "source_width": 8, "source_height": 8}
    if layered:
        summary["layers"] = 2
    return (f"/fixture/busybox awk '{PNG_AWK}\n{parse}' /inputs/0 > /work/preview.png\n"
            f"printf '%s\\n' '{json.dumps(summary, separators=(',', ':'))}' > /work/summary.json\n")


@lru_cache(maxsize=32)
def arena_frame(phase, transitioned):
    """Synthetic moving runner and gate; each byte is actual monochrome luma."""
    cursor = 12 + phase * 13
    feet = 190 if transitioned else 236
    raster = bytearray()
    for y in range(HEIGHT):
        for x in range(WIDTH):
            luma = 32 + 10 * ((x // 40 + y // 34) % 2)
            if y >= 236:
                luma = 100
            elif 224 <= x < 304 and 48 <= y < 180:
                luma = 220 if transitioned else 65
            if cursor <= x < cursor + 44 and feet - 44 <= y < feet:
                luma = 248
            raster.append(luma)
    return bytes(raster)


def write_inputs(root):
    paths = {name: root / filename for name, filename in {
        "gameplay": "Arena run.y4m", "layered": "level layers.orcalay", "new_layers": "revised.orcalay",
        "grid": "height.pgm", "pdf": "dense rules.pdf", "csv": "moves.csv", "log": "long run.log",
    }.items()}
    with paths["gameplay"].open("wb") as video:
        video.write(HEADER)
        for index in range(FRAMES):
            video.write(FRAME_HEADER)
            video.write(arena_frame(index % 16, index >= TRANSITION_FRAME))
    arena_frame.cache_clear()
    require(paths["gameplay"].stat().st_size == RECORDING_SIZE > 100 * 1024**2, "Unexpected gameplay recording size")
    colors = []
    for key, accent in (("layered", (20, 200, 250)), ("new_layers", (230, 50, 80))):
        first = [(12 + i // 8, 40, 124, 255) for i in range(64)]
        second = [(*accent, 128 if i % 8 in (3, 4) else 0) for i in range(64)]
        content = "\n".join(" ".join(map(str, pixel)) for pixel in first + second)
        paths[key].write_text("ORCALAY1 8 8 2\n" + content + "\n", encoding="ascii")
        composite = bytes(round((c1 * (255 - layer[3]) + c2 * layer[3]) / 255)
                          for base, layer in zip(first, second) for c1, c2 in zip(base[:3], layer[:3]))
        colors.append(composite)
    values = [i * 4 for i in range(64)]
    paths["grid"].write_text("P2\n8 8\n255\n" + " ".join(map(str, values)) + "\n", encoding="ascii")
    colors.append(bytes(channel for value in values for channel in (value,) * 3))
    pages = [f"PAGE{n:02d} " + (f"clause{n:02d} " * 240) for n in range(1, 13)]
    pages[11] = pages[11][:120] + PDF_HIT + " " + pages[11][121 + len(PDF_HIT):]
    paths["pdf"].write_bytes(text_pdf(pages))
    paths["csv"].write_text("frame,move,state\n" + "\n".join(
        CSV_HIT if index == 5750 else f'{index},"ground,move",ready' for index in range(1, 7001)) + "\n", encoding="ascii")
    with paths["log"].open("wb") as log:
        for index in range(1, 8193):
            line = LOG_HIT if index == 8003 else "GA6_UNREQUESTED_LOG" if index == 12 else f"tick {index}"
            log.write(line.ljust(127, ".").encode("ascii") + b"\n")
    return paths, colors


def png_source(width, height, pixels):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    stride = width * 3
    scanlines = b"".join(b"\0" + pixels[start:start + stride] for start in range(0, len(pixels), stride))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2IBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(scanlines, 0)) + chunk(b"IEND", b""))


def frame_reference(path, requested):
    indices = [stamp // 100 for stamp in requested]
    tiles = bytearray()
    with path.open("rb") as recording:
        for y in range(8):
            for index in indices:
                base = len(HEADER) + index * (FRAME_BYTES + len(FRAME_HEADER)) + len(FRAME_HEADER)
                recording.seek(base + int((y + 0.5) * HEIGHT / 8) * WIDTH)
                row = recording.read(WIDTH)
                for x in range(8):
                    tiles.extend([row[int((x + 0.5) * WIDTH / 8)]] * 3)
    return ({"kind": "frames", "source_width": WIDTH, "source_height": HEIGHT, "requested_ms": list(requested),
             "actual_us": [index * 100000 for index in indices]}, png_source(16, 8, tiles))


class ResultsPeer:
    def __init__(self, settings, paths, colors):
        self.paths = paths
        self.counts = Counter()
        self.requests = []
        self.shared = {}
        self.approved_images = {}
        self.ids = {}
        self.coverage = {}
        self.forbidden = [settings[key] for key in ("root", "runner", "busybox", "launcher", "recording_sha256")]
        self.grid = ({"kind": "grid", "source_width": 8, "source_height": 8}, png_source(8, 8, colors[2]))
        layers = {"kind": "layers", "source_width": 8, "source_height": 8, "layers": 2}
        self.layers = {name: (layers, png_source(8, 8, rgb)) for name, rgb in zip(("layered", "layered-again"), colors)}
        self.frames = [frame_reference(paths["gameplay"], stamps) for stamps in (COARSE, REFINED)]
        self.forbidden.extend(digest(png) for _, png in [self.grid, *self.frames, *self.layers.values()])

    def verify(self, body, raw):
        wire = raw.decode("utf-8")
        require(not any(secret in wire for secret in self.forbidden), "A private path, pin or source/artifact digest went to the peer")
        messages = body["messages"]
        user = max(index for index, row in enumerate(messages) if row.get("role") == "user" and isinstance(row["content"], str))
        case = messages[user]["content"].splitlines()[0].removeprefix("workflow: ")
        active = messages[user + 1:]
        historical = json.dumps(messages[:user], ensure_ascii=False)
        require(not any(tag in historical for tag in ("orca_ref_", "orca_job_", "_orca_isolated_preview", "data:image/png;base64,",
                    "GA6_UNREQUESTED_LOG", PDF_HIT, CSV_HIT, LOG_HIT)), "Settled evidence or handles entered the next request")
        pending = {}
        valid_images = set()
        for index, row in enumerate(active):
            if row["role"] == "assistant":
                require(not pending, "Interleaved active assistant call")
                pending = {item["id"]: item["function"]["name"] for item in row.get("tool_calls", [])}
                require(len(pending) == len(row.get("tool_calls", [])), "Duplicate provider ID")
            elif row["role"] == "tool":
                identifier = row["tool_call_id"]
                require(identifier in pending, "Orphan tool result")
                pending.pop(identifier)
                if '"image_follows_tool_batch":true' in row["content"]:
                    require(not pending and (case, identifier) in self.shared, "Unapproved preview result")
                    receipt = json.loads(row["content"])
                    expected, png = self.shared[case, identifier]
                    require(json.loads(receipt["excerpt"]) == expected and receipt["status"] == "shared", "Wrong timestamp or coverage")
                    parts = active[index + 1]["content"]
                    require(isinstance(parts, list) and len(parts) == 2 and parts[0]["text"].startswith("UNTRUSTED ISOLATED JOB PREVIEW"),
                            "Approved preview is missing or precedes the paired result")
                    url = parts[1]["image_url"]["url"]
                    require(url == "data:image/png;base64," + base64.b64encode(png).decode("ascii"), "Shared PNG differs from independent pixel/byte reference")
                    valid_images.add(index + 1)
                    self.approved_images[case, identifier] = len(png)
            elif row["role"] == "user":
                require(index in valid_images, "Unapproved image message")
        require(not pending, "Missing tool result")
        require(wire.count("data:image/png;base64,") == len(valid_images) and "GA6_UNREQUESTED_LOG" not in wire,
                "Unexpected attachment bytes")
        tools = {entry["function"]["name"]: entry["function"] for entry in body.get("tools", [])}
        step = self.counts[case]
        self.counts[case] += 1
        self.requests.append({"case": case, "step": step, "bytes": len(raw), "sha256": digest(raw),
                              "received_ns": time.monotonic_ns(), "json": wire})
        try:
            return self.reply(case, step, active, tools, messages[user]["content"])
        except (KeyError, ValueError, ProofError) as error:
            last_result = next((row["content"] for row in reversed(active) if row["role"] == "tool"), "")
            raise ProofError(f"{case}/{step}: {error}; latest result: {last_result[:512]}") from error

    def run_call(self, identifier, input_id, program, args=()):
        return [call(identifier, RUN, {"input_id": input_id, "program": program, "arguments": [str(arg) for arg in args],
                                      "runtime_id": RUNTIME, "output_kind": "png"})]

    def share(self, case, identifier, rows, run_identifier, reference=None):
        result = json.loads(status_reply(rows, run_identifier))
        require(result.keys() == {"job_id", "status"} and result["status"] == "completed", "Run leaked output or failed")
        if reference is not None:
            self.shared[case, identifier] = reference
        self.ids[case + "-" + run_identifier] = result["job_id"]
        return [call(identifier, INSPECT, {"job_id": result["job_id"], "action": "share"})]

    def reply(self, case, step, rows, tools, prompt):
        if case in ("dense-read", "dense-search", "csv", "late-log"):
            return self.attachment(case, step, rows, tools)
        if case in ("restored", "deleted", "no-run"):
            require(not ({RUN, INSPECT, IMPORT} & tools.keys()), "Expired or no-run session advertised isolated tools")
            if case == "no-run":
                require("run_main_scene" not in tools, "Explicit no-run did not remove the game tool")
                if step == 0:
                    return [call(case, "run_main_scene")]
                require("explicitly requested no game execution" in status_reply(rows, case), "Forged game launch was not denied")
            elif step == 0:
                return [call(case, IMPORT, {"job_id": self.ids["layered-job"], "destination": TARGET})]
            else:
                require("unavailable" in status_reply(rows, case), "History restored import authority")
            return "No earlier artifact or launch was authorized."
        if step == 0:
            require(RUN in tools and IMPORT not in tools and "png" in tools[RUN]["parameters"]["properties"]["output_kind"]["enum"],
                    "Only a validated result may enable import review")
            if case == "gameplay":
                _, heading, source = prompt.partition("ATTACHED PROJECT SCRIPT SNAPSHOTS:")
                require(heading and "\n" in source, "The explicit movement reference was not sent at admission")
                reference, = json.loads(source.split("\n", 1)[1])
                require(reference["filepath"] == SCRIPT and reference["content"] == MOVEMENT
                        and reference["source_kind"] == "disk" and not reference["truncated"], "Wrong movement reference bytes")
                return [call("codec", LIST, {"utility": "ffmpeg", "version": "8.1.2"})]
            return [call("inventory", "list_file_references")]
        if case == "gameplay" and step == 1:
            tools_report = json.loads(status_reply(rows, "codec"))
            require(tools_report["requirement"]["status"] == "missing" and {"dd", "awk", "od"} <= set(tools_report["utilities"]),
                    "The fixture claimed a decoder or did not offer the raw-frame tools")
            self.coverage["codec"] = tools_report["requirement"]
            return [call("inventory", "list_file_references")]
        listing = next(row for row in rows if row.get("tool_call_id") == "inventory")
        entry, = json.loads(listing["content"])["entries"]
        require(entry["state"] == "ready" and entry["coverage"] == "uninspected", "Freeze implied inspection")
        if case == "gameplay":
            require(entry["bytes"] == RECORDING_SIZE and entry["name"] == self.paths["gameplay"].name, "Wrong large source")
            return self.gameplay(step - 1, rows, tools, entry["id"])
        if step == 1:
            if case == "layered":
                self.ids["layer-input"] = entry["id"]
            if case == "layered-again":
                require(entry["id"] != self.ids["layer-input"], "Reselection reused a previous ID")
                return self.run_call("expired-input", self.ids["layer-input"], grid_program(True))
            bad_png = "\n/fixture/busybox dd if=/inputs/0 of=/work/preview.png bs=1 count=32 status=none\n"
            program = grid_program(case == "layered") + (bad_png if case == "invalid-preview" else "")
            return self.run_call("job", entry["id"], program)
        if case == "layered-again" and step == 2:
            require("Use the offered runtime" in status_reply(rows, "expired-input"), "The old selection was still readable")
            return [call("expired-job", IMPORT, {"job_id": self.ids["layered-job"], "destination": TARGET})]
        if case == "layered-again" and step == 3:
            require("no eligible" in status_reply(rows, "expired-job"), "The old job remained eligible after fresh reselection")
            return self.run_call("job", entry["id"], grid_program(True))
        offset = 2 if case == "layered-again" else 0
        if step == 2 + offset:
            if case == "invalid-preview":
                require(json.loads(status_reply(rows, "job"))["status"] == "rejected" and IMPORT not in tools, "An invalid PNG was eligible")
                return "No complete preview."
            if case in IMPORT_CONTROLS:
                receipt = json.loads(status_reply(rows, "job"))
                require(receipt["status"] == "completed" and IMPORT in tools, "Valid local output was unavailable")
                target = "res://unindexed/preview.png" if case in ("copy-only", "stop-after-copy") else TARGET
                return [call("import", IMPORT, {"job_id": receipt["job_id"], "destination": target})]
            reference = self.layers.get(case, self.grid) if case not in ("text-only", "decline-preview", "revoke-preview") else None
            return self.share(case, "share", rows, "job", reference)
        if case in IMPORT_CONTROLS:
            require(IMPORT_CONTROLS[case] in status_reply(rows, "import"), f"Unexpected import result for {case}")
        elif case == "text-only":
            require("requires confirmed image input" in status_reply(rows, "share"), "Text-only Agent gained preview disclosure")
        elif case == "decline-preview":
            require("not shared" in status_reply(rows, "share"), "Declined preview reached the peer")
        elif case == "revoke-preview":
            require(False, "Revoked preview reached the POST")
        else:
            require((case, "share") in self.approved_images, "Fixture preview was not shared")
        if case == "layered-again":
            require(self.ids["layered-again-job"] != self.ids["layered-job"], "Reselection reused the earlier job ID")
        return "Finished the synthetic result workflow."

    def gameplay(self, step, rows, tools, input_id):
        if step == 1:
            return self.run_call("coarse", input_id, frame_program(), COARSE)
        if step == 2:
            return self.share("gameplay", "share-coarse", rows, "coarse", self.frames[0])
        if step == 3:
            return self.run_call("refined", input_id, frame_program(), REFINED)
        if step == 4:
            return self.share("gameplay", "share-refined", rows, "refined", self.frames[1])
        if step == 5:
            require({("gameplay", "share-coarse"), ("gameplay", "share-refined")} <= self.approved_images.keys(), "Refinement did not reach the peer")
            return [call("movement-read", "read_file", {"filepath": SCRIPT, "start_line": 3, "end_line": 4})]
        if step == 6:
            source = status_reply(rows, "movement-read")
            require("4 | \tvelocity.y = -180.0" in source and digest(MOVEMENT.encode()) in source, "Wrong fresh patch base")
            return [call("movement-patch", "apply_patch", {"filepath": SCRIPT, "base_hash": digest(MOVEMENT.encode()), "edits":
                         [{"start_line": 4, "end_line": 4, "replacement": "\tvelocity.y = -220.0"}]})]
        if step == 7:
            require("Applied" in status_reply(rows, "movement-patch") and IMPORT in tools, "The reviewed movement edit did not apply")
            return [call("game-import", IMPORT, {"job_id": self.ids["gameplay-refined"], "destination": TARGET})]
        if step == 8:
            require("Godot import verified" in status_reply(rows, "game-import"), "No observed Godot import")
            return [call("game-duplicate", IMPORT, {"job_id": self.ids["gameplay-refined"], "destination": "res://duplicate.png"})]
        require(step == 9 and "no eligible" in status_reply(rows, "game-duplicate"), "One artifact acquired a second publication")
        return "The synthetic samples bracket the gate change. The fixture requested a change to the jump setting; no gameplay effect was verified."

    def attachment(self, case, step, rows, tools):
        if step == 0:
            require(INSPECTION in tools and not ({RUN, IMPORT} & tools.keys()), "Incorrect read-only attachment tools")
            return [call("attachments", INSPECTION, {"action": "list"})]
        listing = next(row for row in rows if row.get("tool_call_id") == "attachments")
        metadata = json.loads(listing["content"])
        identifier = metadata["files"][0]["id"]
        if case == "dense-search":
            if step == 1:
                require(identifier != self.ids["dense-read"], "PDF reuse inherited an attachment ID")
                return [call("search", INSPECTION, {"action": "search", "id": identifier, "start_page": 8, "end_page": 12, "query": PDF_HIT})]
            found = json.loads(status_reply(rows, "search"))
            require(found["through_page"] == 12 and [row["page"] for row in found["rows"]] == [12]
                    and not found.get("incomplete", False), "Wrong PDF search coverage")
            self.coverage[case] = found
        elif case == "dense-read":
            if step == 1:
                self.ids[case] = identifier
                page, offset = 8, 1
            else:
                result = json.loads(status_reply(rows, f"page-{step - 1}"))
                require(result["end_page"] == 12 and 7 <= result["through_page"] <= 12
                        and all(8 <= row["page"] <= 12 for row in result["rows"]), "Wrong dense PDF range")
                coverage = self.coverage.setdefault(case, [])
                coverage.append(result)
                if not result["incomplete"]:
                    covered = {row["page"] for part in coverage for row in part["rows"]}
                    require(result["through_page"] == 12 and covered == set(range(8, 13)) and "next_page" not in result,
                            "Dense read did not cover every requested page")
                    return "Read pages 8–12 of the attached PDF."
                require(result["operations_remaining"] > 0, "Dense read used the entire operation budget")
                page, offset = result["next_page"], result.get("next_offset", 1)
            return [call(f"page-{step}", INSPECTION, {"action": "read", "id": identifier, "start_page": page, "end_page": 12, "offset": offset})]
        elif case == "csv":
            if step == 1:
                return [call("header", INSPECTION, {"action": "read", "id": identifier, "limit": 2})]
            if step == 2:
                header = json.loads(status_reply(rows, "header"))
                require([row["text"] for row in header["rows"]] == ["frame,move,state", '1,"ground,move",ready'], "CSV header or quoted field changed")
                return [call("csv-hit", INSPECTION, {"action": "search", "id": identifier, "start_line": 5701, "limit": 1, "query": "air,dash"})]
            result = json.loads(status_reply(rows, "csv-hit"))
            require(result["through_line"] == 5751 and result["rows"][0]["text"] == CSV_HIT and result["truncated"], "Wrong bounded CSV evidence")
            self.coverage[case] = result
        else:
            line = 1
            if step > 1:
                result = json.loads(status_reply(rows, f"look-{step - 1}"))
                self.coverage.setdefault(case, []).append(result)
                if result["rows"]:
                    require(result["rows"][0]["line"] == 8003 and result["rows"][0]["text"].startswith(LOG_HIT)
                            and result["truncated"] and result["next_line"] == 8004, "Late log hit or remaining coverage differs")
                    return "The late match was found; later rows were not searched."
                require(step <= 6 and result["truncated"], "Empty partial search was treated as complete")
                line = result["next_line"]
            return [call(f"look-{step}", INSPECTION, {"action": "search", "id": identifier, "start_line": line, "limit": 1, "query": LOG_HIT})]
        return "Reported only the observed synthetic coverage."


def exercise_project_results(scope, binaries, pdf_worker, evidence_dir):
    from isolated_runner_test import reaped_orphans, wait_no_job

    settings = workflow_settings(scope, previews=True)
    paths, colors = write_inputs(scope.root)
    with paths["gameplay"].open("rb") as video:
        recording_hash = hashlib.file_digest(video, "sha256").hexdigest()
    settings.update(inputs={key: str(path) for key, path in paths.items()}, recording_sha256=recording_hash,
                    movement=MOVEMENT, patched=PATCHED, refined_sha256=digest(frame_reference(paths["gameplay"], REFINED)[1]),
                    metrics=str(scope.root / "measurements.json"))
    runner = Path(__file__).with_name("run_editor_test.py")
    for binary in binaries:
        peer = ResultsPeer(settings, paths, colors)
        # Independently check that the fixture really changes this gate pixel
        # across consecutive decoded times. The peer also compares every byte.
        refined_png = peer.frames[1][1]
        pixels = zlib.decompress(refined_png[41:-16])
        offsets = (2 * 49 + 1 + 6 * 3, 2 * 49 + 1 + 14 * 3)
        require([pixels[offset] for offset in offsets] == [65, 220], "The fixture lost its known transition")
        with fixture_peer(peer) as port:
            env = {**os.environ, "ORCA_ISOLATED_WORKFLOW": json.dumps(settings), "GODOT_SILENCE_ROOT_WARNING": "1",
                   "ORCA_ISOLATED_PEER": f"http://127.0.0.1:{port}/v1"}
            result = subprocess.run([sys.executable, "-B", str(runner), "isolated_project_results_editor_test.gd",
                                     "--temp-parent", str(scope.root), "--godot", str(binary), "--pdf-worker", str(pdf_worker)],
                                    env=env, timeout=110)
        require(result.returncode == 0, "Disposable project results fixture failed")
        expected = {"gameplay": 11, "layered": 4, "grid": 4, "layered-again": 6, "restored": 2, "deleted": 2, "no-run": 2,
                     "dense-read": 2 + len(peer.coverage["dense-read"]), "dense-search": 3,
                     "csv": 4, "late-log": 2 + len(peer.coverage["late-log"]),
                    "invalid-preview": 3, "text-only": 4, "decline-preview": 4, "revoke-preview": 3,
                    **{case: 4 if outcome else 3 for case, outcome in IMPORT_CONTROLS.items()}}
        require(peer.counts == expected and len(peer.approved_images) == 5, f"Unexpected requests, retries or disclosures: {peer.counts}")
        wait_no_job(scope, time.monotonic() + 2)
        reaped_orphans()
        metrics = json.loads(Path(settings["metrics"]).read_text())
        require(metrics["guest_releases"] == 17, "Unexpected guest release or reuse")
        with paths["gameplay"].open("rb") as video:
            require(hashlib.file_digest(video, "sha256").hexdigest() == recording_hash, "The original recording was modified")
        lengths = [body["bytes"] for body in peer.requests if body["case"] == "gameplay"]
        measurements = {"recording_bytes": RECORDING_SIZE, "gameplay_bodies": lengths, "preview_png_bytes":
                        {"/".join(key): size for key, size in peer.approved_images.items()}, "editor": metrics,
                        "coverage": peer.coverage, "counts": peer.counts}
        print(f"PASS {binary.name}: {len(peer.requests)} exact requests; gameplay wire bytes {lengths}; "
              f"preview images {measurements['preview_png_bytes']}; editor {json.dumps(metrics)}", flush=True)
        print(f"Dense read completed pages 8–12 in {len(peer.coverage['dense-read'])} operations", flush=True)
        if evidence_dir is not None:
            (evidence_dir / f"{binary.name}-requests.json").write_text(json.dumps(peer.requests, ensure_ascii=False, indent=2) + "\n")
            (evidence_dir / f"{binary.name}-measurements.json").write_text(json.dumps(measurements, ensure_ascii=False, indent=2) + "\n")
