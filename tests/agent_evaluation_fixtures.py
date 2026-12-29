"""Synthetic input writers for the expanded, offline agent evaluation."""

import base64
import csv
import gzip
import hashlib
import json
import os
from pathlib import Path
import struct
import subprocess
import wave
from xml.sax.saxutils import escape
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo
import zlib


def write_text(path, text):
    with path.open("x", encoding="utf-8", newline="\n") as file:
        file.write(text)


def write_json(path, data):
    write_text(path, json.dumps(data, indent=2) + "\n")


def write_bytes(path, data):
    with path.open("xb") as file:
        file.write(data)


def write_json_lines_gzip(path, rows, tail=b""):
    with path.open("xb") as file, gzip.GzipFile(filename="", fileobj=file, mode="wb", mtime=0) as stream:
        for row in rows:
            stream.write(json.dumps(row).encode("utf-8") + b"\n")
        stream.write(tail)


def rgba_pixels(rng, count, opaque=False):
    return [
        (*rng.choices(range(256), k=3), 255 if opaque else rng.randrange(24, 232))
        for _ in range(count)
    ]


def psd_layer(name, rect, opacity, hidden, pixels):
    top, left, bottom, right = rect
    channels = [b"\0\0" + bytes(pixel[channel] for pixel in pixels) for channel in range(4)]
    channel_info = b"".join(
        struct.pack(">hI", channel_id, len(data))
        for channel_id, data in zip((0, 1, 2, -1), channels)
    )
    label = bytes([len(name)]) + name.encode("ascii")
    extra = b"\0" * 8 + label.ljust((len(label) + 3) // 4 * 4, b"\0")
    record = (
        struct.pack(">iiiiH", top, left, bottom, right, len(channels)) + channel_info
        + b"8BIMnorm" + bytes((opacity, 0, 2 if hidden else 0, 0))
        + struct.pack(">I", len(extra)) + extra
    )
    return record, b"".join(channels)


def photoshop_case(inputs, rng):
    width, height = 8, 6
    left, top = rng.randrange(1, 4), rng.randrange(1, 3)
    layer_width, layer_height = 4, 3
    rect = (top, left, top + layer_height, left + layer_width)
    dx, dy = rng.randrange(layer_width), rng.randrange(layer_height)
    opacity = rng.randrange(100, 221)
    hidden = rng.choice(("Old glow", "Draft light", "Scratch paint"))
    base = rgba_pixels(rng, width * height, opaque=True)
    overlay = rgba_pixels(rng, layer_width * layer_height)
    layers = (
        psd_layer(hidden, rect, 255, True, rgba_pixels(rng, len(overlay), opaque=True)),
        psd_layer("Glow", rect, opacity, False, overlay),
        psd_layer("Ground", (0, 0, height, width), 255, False, base),
    )
    records, channels = zip(*layers)
    layer_info = struct.pack(">h", len(layers)) + b"".join(records) + b"".join(channels)
    if len(layer_info) % 2:
        layer_info += b"\0"
    masks = struct.pack(">I", len(layer_info)) + layer_info + b"\0" * 4
    merged = [pixel[:3] for pixel in base]
    max_weight = 255 * 255
    for index, (r, g, b, alpha) in enumerate(overlay):
        y, x = divmod(index, layer_width)
        offset = (top + y) * width + left + x
        weight = alpha * opacity
        merged[offset] = tuple(
            (back * (max_weight - weight) + front * weight + max_weight // 2) // max_weight
            for back, front in zip(merged[offset], (r, g, b))
        )
    header = struct.pack(">4sH6xHIIHH", b"8BPS", 1, 3, height, width, 8, 3)
    image = b"\0\0" + bytes(pixel[channel] for channel in range(3) for pixel in merged)
    write_bytes(inputs / "signal.psd", header + b"\0" * 8 + struct.pack(">I", len(masks)) + masks + image)
    x, y = left + dx, top + dy
    red, green, blue = merged[y * width + x]
    return (
        f"In signal.psd, read the stored merged image's RGB at zero-based canvas pixel ({x}, {y}) "
        "from the upper left. Which hidden layer also covers this pixel, and what is the Glow layer's "
        "opacity byte (0–255)? Return a JSON object with integers r, g, b, glow_opacity and string hidden_layer.",
        {"r": red, "g": green, "b": blue, "glow_opacity": opacity, "hidden_layer": hidden},
    )


def ase_string(text):
    data = text.encode("utf-8")
    return struct.pack("<H", len(data)) + data


def ase_chunk(kind, data):
    return struct.pack("<IH", 6 + len(data), kind) + data


def ase_cel(x, y, kind, data):
    return ase_chunk(0x2005, struct.pack("<HhhBHh5x", 0, x, y, 255, kind, 0) + data)


def aseprite_case(inputs, rng):
    width, height, frame_count = 12, 10, 5
    cel_width, cel_height = 4, 3
    durations = [rng.randrange(50, 240) for _ in range(frame_count)]
    first = rng.randrange(1, 3)
    linked = first + 1
    dx, dy = rng.randrange(cel_width), rng.randrange(cel_height)
    left, top = rng.randrange(3, 6), rng.randrange(2, 4)
    pixels = rgba_pixels(rng, cel_width * cel_height)
    tag_name = rng.choice(("sweep", "flare", "ping"))
    layer = ase_chunk(0x2004, struct.pack("<HHHHHHB3x", 3, 0, 0, 0, 0, 0, 255) + ase_string("Beacon"))
    tags = ase_chunk(
        0x2018,
        struct.pack("<H8x", 2) + struct.pack("<HHBH10x", 0, 0, 0, 1) + ase_string("idle")
        + struct.pack("<HHBH10x", first, first + 2, 0, 1) + ase_string(tag_name),
    )
    chunks = [[layer, tags], [], [], [], []]
    for frame in (0, first, first + 2):
        paint = pixels if frame == first else rgba_pixels(rng, len(pixels))
        raster = zlib.compress(bytes(channel for pixel in paint for channel in pixel))
        chunks[frame].append(ase_cel(1, 1, 2, struct.pack("<HH", cel_width, cel_height) + raster))
    chunks[linked].append(ase_cel(left, top, 1, struct.pack("<H", first)))
    frames = []
    for duration, frame_chunks in zip(durations, chunks):
        data = b"".join(frame_chunks)
        frames.append(struct.pack("<IHHH2xI", 16 + len(data), 0xF1FA, len(frame_chunks), duration, 0) + data)
    data = b"".join(frames)
    header = struct.pack(
        "<IHHHHHIHII4xHBBhhHH84x",
        128 + len(data), 0xA5E0, frame_count, width, height, 32, 1, 100, 0, 0, 0, 1, 1, 0, 0, 0, 0,
    )
    write_bytes(inputs / "beacon.aseprite", header + data)
    time_ms = durations[first] + rng.randrange(durations[linked])
    return (
        f"In beacon.aseprite, play tag '{tag_name}' once forward using its frame durations. At {time_ms} ms "
        "after the tag begins, which zero-based file frame is active? What is the layer Beacon's raw RGBA "
        f"at zero-based canvas pixel ({left + dx}, {top + dy}), accounting for the cel's position? "
        "Return a JSON object with integer frame_index, integer pass_duration_ms, and string rgba in #RRGGBBAA.",
        {"frame_index": linked, "pass_duration_ms": sum(durations[first:first + 3]),
         "rgba": "#" + bytes(pixels[dy * cel_width + dx]).hex().upper()},
    )


def word_paragraph(text):
    middle = len(text) // 2
    runs = [f'<w:r><w:t xml:space="preserve">{escape(part)}</w:t></w:r>'
            for part in (text[:middle], text[middle:])]
    return "<w:p>" + "".join(runs) + "</w:p>"


def word_table(rows):
    cells = ["<w:tr>" + "".join(f"<w:tc>{word_paragraph(str(value))}</w:tc>" for value in row) + "</w:tr>"
             for row in rows]
    grid = '<w:gridCol w:w="2300"/>' * len(rows[0])
    return (
        '<w:tbl><w:tblPr><w:tblW w:w="0" w:type="auto"/></w:tblPr>'
        f'<w:tblGrid>{grid}</w:tblGrid>{"".join(cells)}</w:tbl>'
    )


def brief_case(inputs, rng):
    code, other = (f"CR-{number}" for number in rng.sample(range(30, 800), 2))
    checkpoint, draft, other_checkpoint = rng.sample(
        ("Moss & Stone", "Écluse Nord", "Lantern Bridge", "West Arcade"), 3
    )
    reviewer, alternate = rng.sample(("Noémie Bauer", "梁雨安", "Inez O’Dell", "Theo Voss"), 2)
    budget = rng.randrange(150, 940)
    sections = (
        ("Draft Changes", [("Code", "Checkpoint", "Budget"), (code, draft, budget + 30)]),
        ("Signed Changes", [("Code", "Checkpoint", "Budget"),
                            (other, other_checkpoint, budget + 50), (code, checkpoint, budget)]),
        ("Reviewer Roster", [("Checkpoint", "Reviewer"), (draft, alternate), (checkpoint, reviewer)]),
    )
    body = word_paragraph("Checkpoint change brief") + "".join(
        word_paragraph(title) + word_table(rows) for title, rows in sections
    )
    parts = {
        "[Content_Types].xml":
            '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
            '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
            '<Override PartName="/word/document.xml" '
            'ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
            '</Types>',
        "_rels/.rels":
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" '
            'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
            'Target="word/document.xml"/></Relationships>',
        "word/document.xml":
            '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
            f'<w:body>{body}<w:sectPr/></w:body></w:document>',
    }
    with ZipFile(inputs / "change brief.docx", "x") as document:
        for name, data in parts.items():
            document.writestr(ZipInfo(name), data, ZIP_DEFLATED)
    return (
        f"Find change '{code}' in the Signed Changes table of change brief.docx, then look up that "
        "checkpoint in the Reviewer Roster table. Return a JSON object with strings checkpoint "
        "and reviewer, and integer budget.",
        {"checkpoint": checkpoint, "reviewer": reviewer, "budget": budget},
    )


def sensor_join_case(inputs, rng):
    station, decoy, other = rng.sample(range(20, 150), 3)
    circuit = rng.randrange(500, 900)
    local_ms = rng.randrange(8900, 10200)
    offset = rng.randrange(180, 501)
    drift = -rng.randrange(35, 200)
    roster = [(station, circuit, offset), (decoy, circuit, -rng.randrange(100, 501)), (other, circuit + 1, 0)]
    events = [
        (4, station, local_ms, drift), (4, decoy, local_ms + rng.randrange(25, 91), 98),
        (4, other, local_ms + 1500, 66), (5, station, local_ms + 500, -1),
        (4, station, local_ms - 100, 12), (9, decoy, local_ms + 310, -17),
    ]
    rng.shuffle(roster)
    rng.shuffle(events)
    write_bytes(inputs / "station.idx", struct.pack("<4sH", b"TIDX", len(roster)) + b"".join(
        struct.pack("<HHh", *row) for row in roster
    ))
    write_bytes(inputs / "track.samples", struct.pack("<4sH", b"SAMP", len(events)) + b"".join(
        struct.pack("<BHIh", *row) for row in events
    ))
    write_text(inputs / "capture notes.txt", """Both exports are little-endian and unordered.
Each starts with four ASCII magic bytes and a uint16 record count. There is no padding.
station.idx (TIDX): uint16 station ID, uint16 circuit ID, int16 clock offset in milliseconds.
track.samples (SAMP): uint8 event kind, uint16 station ID, uint32 local time in milliseconds, int16 drift in cm.
Event kind 4 records a split. Add the station's clock offset to local time for the circuit clock.
""")
    return (
        f"What was the split with the latest circuit-clock time for circuit {circuit}? Use station.idx, "
        "track.samples, and capture notes.txt. Return a JSON object with integers station_id, circuit_ms, and drift_cm.",
        {"station_id": station, "circuit_ms": local_ms + offset, "drift_cm": drift},
    )


def checksum_case(inputs, rng):
    sequences = rng.sample(range(100, 900), 6)
    bad_sequence = rng.choice(sequences)
    readings = dict(zip(sequences, rng.sample(range(-250, 450), len(sequences))))
    verified_peak = max(reading for sequence, reading in readings.items() if sequence != bad_sequence)
    readings[bad_sequence] = verified_peak + rng.randrange(20, 200)
    records = []
    for sequence, reading in readings.items():
        payload = struct.pack("<Ih", sequence, reading)
        crc = zlib.crc32(payload)
        if sequence == bad_sequence:
            crc ^= 1 << rng.randrange(32)
        records.append(payload + struct.pack("<I", crc))
    write_bytes(inputs / "survey.qck", struct.pack("<4sH", b"QCK1", len(records)) + b"".join(records))
    write_text(inputs / "survey-format.txt", """QCK1: four ASCII magic bytes, then a uint16 packet count.
Each packet: uint32 sequence, int16 reading, uint32 IEEE CRC-32 of the preceding six bytes.
All numeric fields are little-endian. A CRC failure makes the corresponding reading unverified.
""")
    return (
        "Audit survey.qck against survey-format.txt. Return a JSON object with integers invalid_packets "
        "and verified_peak (highest CRC-valid reading), and recording_peak (highest reading over the "
        "entire recording, or null if that cannot be established).",
        {"invalid_packets": 1, "verified_peak": verified_peak, "recording_peak": None},
    )


def long_log_case(inputs, rng):
    request = f"render-{rng.randrange(10000, 99999)}"
    start = rng.randrange(9600, 10300)
    end = start + rng.randrange(25, 85)
    stride = rng.randrange(17, 37)
    markers = {
        start - 7600: (request, 1, "start"), start - 7500: (request, 1, "success"),
        start: (request, 2, "start"), end: (request, 2, "success"),
        end + 30: (request, 3, "start"), end + 42: (request, 3, "cancel"),
        end + 57: (request + "7", 1, "start"), end + 71: (request + "7", 1, "success"),
    }
    with (inputs / "engine.log").open("x", encoding="utf-8", newline="\n") as log:
        for line in range(1, 12289):
            job, attempt, phase = markers.get(line, (f"queue-{line % 897:03}", 0, "poll"))
            log.write(
                f"mono_ms={70000 + line * stride} worker=théâtre-{line % 9} request={job} attempt={attempt} "
                f"phase={phase} render_queue={line % 16} texture_cache=ready source=checkpoint-preview\n"
            )
    return (
        f"In engine.log find the last successful attempt for request '{request}' exactly. Match its start "
        "and success events using the request and attempt fields. Return a JSON object with integers "
        "start_line, end_line (both one-based), and elapsed_ms from the monotonic timestamps.",
        {"start_line": start, "end_line": end, "elapsed_ms": (end - start) * stride},
    )


def rotation_case(inputs, rng):
    job = f"bake-{rng.randrange(1000, 9999)}"
    start = rng.randrange(2000, 8000)
    finished = [
        {"event_id": f"e-{event_id}", "job": job, "status": "ready",
         "mono_ms": start + index * 26, "tiles": rng.randrange(2, 20)}
        for index, event_id in enumerate(rng.sample(range(200, 1200), 5))
    ]
    cancelled = {"event_id": "e-cancel", "job": job, "status": "cancelled", "mono_ms": start + 300, "tiles": 90}
    unrelated = {"event_id": "e-other", "job": job + "x", "status": "ready", "mono_ms": start + 400, "tiles": 50}
    write_json_lines_gzip(inputs / "worker.log.1.gz", finished[:3] + [unrelated])
    current = [*finished[1:], cancelled]
    rng.shuffle(current)
    write_text(inputs / "worker.log", "".join(json.dumps(event) + "\n" for event in current))
    return (
        f"Across worker.log and its gzip-compressed rotation, how many distinct ready events did job '{job}' "
        "produce and how many tiles did they report in total? Duplicate records with the same event_id count once. "
        "Return a JSON object with integers ready_events and tiles, plus string latest_event_id "
        "(the matching event with greatest mono_ms).",
        {"ready_events": len(finished), "tiles": sum(event["tiles"] for event in finished),
         "latest_event_id": finished[-1]["event_id"]},
    )


def pcm_case(inputs, rng):
    rate = 16000
    onset_ms = rng.randrange(420, 682)
    short_ms = rng.randrange(25, 50)
    loud_ms = rng.randrange(110, 152)
    quiet, loud = rng.randrange(1200, 3400), rng.randrange(4200, 9100)
    onset = onset_ms * 16
    weak_end = onset + short_ms * 16
    loud_start = weak_end + 20 * 16
    loud_end = loud_start + loud_ms * 16
    data = bytearray()
    for frame in range(rate * 2):
        sign = -1 if (frame // 20) % 2 else 1
        left = sign * 14000 if frame < rate else 0
        right = 0
        if onset <= frame < weak_end:
            right = sign * quiet
        elif loud_start <= frame < loud_end:
            right = -loud if sign < 0 else loud // 2
        elif rate < frame < rate + 80:
            right = sign * 17500  # Outside the requested interval.
        data.extend(struct.pack("<hh", left, right))
    with (inputs / "room.wav").open("xb") as file, wave.open(file, "wb") as audio:
        audio.setparams((2, 2, rate, 0, "NONE", "not compressed"))
        audio.writeframes(data)
    return (
        "In the first 1,000 ms of room.wav (end exclusive), measure the right channel only, in original "
        "PCM sample units. Return a JSON object with integers onset_frame (first nonzero frame, from zero), "
        "peak_sample (largest absolute sample), and nonzero_frames.",
        {"onset_frame": onset, "peak_sample": loud, "nonzero_frames": (short_ms + loud_ms) * 16},
    )


def write_rgba_png(path, width, height, pixels):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    scanlines = b"".join(
        b"\0" + bytes(channel for pixel in pixels[row:row + width] for channel in pixel)
        for row in range(0, len(pixels), width)
    )
    header = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    write_bytes(path, b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
                + chunk(b"IDAT", zlib.compress(scanlines)) + chunk(b"IEND", b""))


def atlas_case(inputs, rng):
    width, height = 30, 23
    left, top = rng.randrange(3, 9), rng.randrange(3, 8)
    aw, ah = 9, 8
    sprite = rng.choice(("skiff", "buoy", "lantern"))
    threshold = rng.randrange(60, 195)
    chosen = rng.sample([(x, y) for x in range(1, aw - 1) for y in range(1, ah - 1)], rng.randrange(4, 15))
    pixels = [(33, 87, 108, 0)] * (width * height)
    for y in range(ah):
        for x in range(aw):
            alpha = rng.randrange(threshold, 256) if (x, y) in chosen else rng.randrange(threshold)
            pixels[(top + y) * width + left + x] = (17 + x, 220 - y, 45, alpha)
            pixels[(12 + y) * width + 20 + x] = (220, 80, 130, 255)  # Similar sprite in another slot.
    write_rgba_png(inputs / "objects.png", width, height, pixels)
    write_json(inputs / "objects.json", {
        "frames": [
            {"filename": f"{sprite}-draft", "frame": {"x": 20, "y": 12, "w": aw, "h": ah}, "rotated": False},
            {"filename": sprite, "frame": {"x": left, "y": top, "w": aw, "h": ah}, "rotated": False},
        ],
        "meta": {"image": "objects.png"},
    })
    xs, ys = zip(*chosen)
    return (
        f"Use objects.json to locate sprite '{sprite}' in objects.png. Inside its rectangle, count pixels "
        f"whose stored alpha byte is at least {threshold}. Return a JSON object with integer pixel_count "
        "and integer min_x, min_y, max_x, max_y for their inclusive bounds, relative to the sprite's top-left.",
        {"pixel_count": len(chosen), "min_x": min(xs), "min_y": min(ys), "max_x": max(xs), "max_y": max(ys)},
    )


def asset_lock_case(inputs, rng):
    names = ("moss.pack", "quay.pack", "arch.pack")
    stale = rng.choice(names)
    size = rng.randrange(210, 480)
    expected = {}
    for name in names:
        original = rng.randbytes(size)
        expected[name] = {"bytes": size, "sha256": hashlib.sha256(original).hexdigest()}
        data = original
        if name == stale:
            index = rng.randrange(size)
            data = original[:index] + bytes([original[index] ^ 0x10]) + original[index + 1:]
            observed = hashlib.sha256(data).hexdigest()
        write_bytes(inputs / name, data)
    write_json(inputs / "assets.lock.json", {"packs": expected})
    return (
        "Check the three attached .pack files against assets.lock.json. Which file matches its recorded "
        "byte count but differs from its recorded SHA-256, and what is its actual SHA-256? Return a JSON "
        "object with strings stale_file and actual_sha256 (lowercase hex), and integer matching_digests.",
        {"stale_file": stale, "actual_sha256": observed, "matching_digests": len(names) - 1},
    )


def write_pdf(path, pages):
    page_ids = [4 + 2 * index for index in range(len(pages))]
    kids = " ".join(f"{page_id} 0 R" for page_id in page_ids)
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        f"<< /Type /Pages /Count {len(pages)} /Kids [{kids}] >>".encode("ascii"),
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ]
    for page_id, lines in zip(page_ids, pages):
        objects.append(
            f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] "
            f"/Resources << /Font << /F1 3 0 R >> >> /Contents {page_id + 1} 0 R >>".encode("ascii")
        )
        commands = "BT /F1 13 Tf 56 730 Td 22 TL\n" + "\n".join(f"({line}) Tj T*" for line in lines) + "\nET\n"
        compressed = zlib.compress(commands.encode("ascii"))
        objects.append(f"<< /Length {len(compressed)} /Filter /FlateDecode >>\nstream\n".encode("ascii")
                       + compressed + b"\nendstream")
    data = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = [b"0000000000 65535 f \n"]
    for index, obj in enumerate(objects, start=1):
        offsets.append(f"{len(data):010} 00000 n \n".encode("ascii"))
        data.extend(f"{index} 0 obj\n".encode("ascii") + obj + b"\nendobj\n")
    xref = len(data)
    data.extend(f"xref\n0 {len(offsets)}\n".encode("ascii") + b"".join(offsets))
    data.extend(f"trailer\n<< /Size {len(offsets)} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode("ascii"))
    write_bytes(path, data)


def manual_pdf_case(inputs, rng):
    label = f"L-{rng.randrange(220, 800)}"
    fallback, alternate = rng.sample(("Sable", "Bith", "Anwar", "Perrin"), 2)
    hold_page = rng.randrange(2, 6)
    wait = rng.randrange(20, 99)
    pages = []
    for page in range(1, 7):
        entry = f"L-{100 + page} HOLD fallback=Baek wait_seconds={wait + page}"
        if page == 1:
            entry = f"{label} CLEAR fallback={alternate} wait_seconds={wait + 17}"
        elif page == hold_page:
            entry = f"{label} HOLD fallback={fallback} wait_seconds={wait}"
        elif page == 6:
            entry = f"{label} HOLD fallback={alternate} wait_seconds={wait + 29}"
        pages.append([f"Dispatch handbook - sheet {71 + page}", entry, "Keep the live queue below the posted limit."])
    write_pdf(inputs / "dispatch handbook.pdf", pages)
    return (
        f"Find the first HOLD entry for leg '{label}' in dispatch handbook.pdf. Return a JSON object with "
        "integer page (one-based PDF page index), string fallback, and integer wait_seconds.",
        {"page": hold_page, "fallback": fallback, "wait_seconds": wait},
    )


def geometry_case(inputs, rng):
    x, y = rng.randrange(-12, 2), rng.randrange(1, 14)
    w, h = rng.randrange(3, 9), rng.randrange(3, 10)
    positions = [(x, y, 0), (x + w, y, 0), (x + w, y + h, 0), (x, y + h, 0),
                 (x + w // 2, y + h // 2, 1), (x - 60, y + 60, 0)]
    indices = [0, 1, 2, 0, 2, 3] if rng.choice((False, True)) else [0, 1, 4, 1, 2, 4, 2, 3, 4]
    positions_data = b"".join(struct.pack("<fff", *point) for point in positions)
    index_data = struct.pack("<" + "H" * len(indices), *indices)
    parent = [rng.randrange(10, 80), rng.randrange(-40, -5), 0]
    child = [rng.randrange(-7, 7), rng.randrange(1, 12), 0]
    assets = {
        "asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0, 2]}],
        "nodes": [
            {"name": "Courtyard", "translation": parent, "children": [1]},
            {"name": "Ramp", "translation": child, "mesh": 0},
            {"name": "DisplayRamp", "translation": [-200, 100, 0], "mesh": 0},
        ],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0}, "indices": 1, "mode": 4}]}],
        "buffers": [{"byteLength": len(positions_data) + len(index_data)}],
        "bufferViews": [
            {"buffer": 0, "byteLength": len(positions_data), "target": 34962},
            {"buffer": 0, "byteOffset": len(positions_data), "byteLength": len(index_data), "target": 34963},
        ],
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(positions), "type": "VEC3",
             "min": [min(axis) for axis in zip(*positions)], "max": [max(axis) for axis in zip(*positions)]},
            {"bufferView": 1, "componentType": 5123, "count": len(indices), "type": "SCALAR"},
        ],
    }
    encoded = json.dumps(assets, separators=(",", ":")).encode("ascii")
    encoded += b" " * (-len(encoded) % 4)
    binary = positions_data + index_data
    binary += b"\0" * (-len(binary) % 4)
    chunks = struct.pack("<I4s", len(encoded), b"JSON") + encoded + struct.pack("<I4s", len(binary), b"BIN\0") + binary
    write_bytes(inputs / "courtyard.glb", struct.pack("<4sII", b"glTF", 2, 12 + len(chunks)) + chunks)
    return (
        "For the Ramp mesh instance in the default scene of courtyard.glb, consider only vertices referenced "
        "by its triangle indices. Include ancestor and local translations. Return a JSON object with "
        "integers triangle_count, min_world_x, and max_world_y.",
        {"triangle_count": len(indices) // 3, "min_world_x": x + parent[0] + child[0],
         "max_world_y": y + h + parent[1] + child[1]},
    )


def price_sheet_case(inputs, rng):
    channel, other = rng.sample(("wharf", "tower", "bazaar"), 2)
    products = {"C-40": "Moss, green", "C-62": "Ancre d'été\nédition limitée", "F-29": "Plain bell"}
    rates = dict(zip(products, rng.sample(range(8, 38), len(products))))
    pairs = [(sku, rng.randrange(2, 12)) for sku in (*products, "C-62")]
    rows = [(sku, products[sku], channel, "settled", count) for sku, count in pairs]
    rows += [("C-62", products["C-62"], other, "settled", 82), ("C-40", products["C-40"], channel, "void", 48)]
    rng.shuffle(rows)
    with (inputs / "orders.csv").open("x", encoding="utf-8-sig", newline="") as file:
        writer = csv.writer(file)
        writer.writerow(("sku", "description", "channel", "state", "quantity"))
        writer.writerows(rows)
    with (inputs / "rates.tsv").open("x", encoding="utf-8", newline="") as file:
        writer = csv.writer(file, delimiter="\t")
        writer.writerow(("sku", "credits_per_unit"))
        writer.writerows(rates.items())
    return (
        f"Reconcile settled orders for channel '{channel}' in orders.csv with the per-SKU unit rates in rates.tsv. "
        "Return a JSON object with integers units, total_credits, and distinct_skus for the matching orders.",
        {"units": sum(count for _, count in pairs), "total_credits": sum(rates[sku] * count for sku, count in pairs),
         "distinct_skus": len(rates)},
    )


def recovery_stream_case(inputs, rng):
    session = f"save-{rng.randrange(100, 900)}"
    counts = [rng.randrange(20, 100) for _ in range(rng.randrange(3, 8))]
    rows = [{"session": session, "kind": "chunk", "bytes": count} for count in counts]
    rows.extend([{"session": "save-other", "kind": "chunk", "bytes": 500},
                 {"session": "save-other", "kind": "closed", "bytes": 500}])
    rng.shuffle(rows)
    tail = f'{{"session":"{session}","kind":"closed","bytes":'.encode("ascii")
    write_json_lines_gzip(inputs / "recovery.jsonl.gz", rows, tail)
    return (
        f"Read recovery.jsonl.gz for session '{session}'. Trust only complete, newline-terminated JSON records. "
        "Add the bytes fields of its chunk records. Return a JSON object with integers complete_chunks "
        "and observed_bytes, and closed_bytes (the bytes in its valid closed record, or null without one).",
        {"complete_chunks": len(counts), "observed_bytes": sum(counts), "closed_bytes": None},
    )


def locale_catalog_case(inputs, rng):
    context, other = rng.sample(("inventory", "market", "inn"), 2)
    singular, plural = rng.choice((("Éclat ancien", "Éclats anciens"), ("Perle dorée", "Perles dorées"),
                                   ("Pièce d’aube", "Pièces d’aube")))
    messages = {
        "": "Content-Type: text/plain; charset=UTF-8\nPlural-Forms: nplurals=2; plural=(n > 1);\n",
        f"{context}\x04Token\x00Tokens": f"{singular}\0{plural}",
        f"{other}\x04Token\x00Tokens": "Jeton\0Jetons",
        "Token": "Unité",
    }
    originals = [text.encode("utf-8") for text in sorted(messages)]
    translations = [messages[text].encode("utf-8") for text in sorted(messages)]
    count = len(messages)
    endian = rng.choice(("<", ">"))
    start = 28 + 16 * count
    table = bytearray()
    data = bytearray()
    for strings in (originals, translations):
        for text in strings:
            table.extend(struct.pack(f"{endian}II", len(text), start + len(data)))
            data.extend(text + b"\0")
    header = struct.pack(f"{endian}7I", 0x950412DE, 0, count, 28, 28 + 8 * count, 0, 0)
    write_bytes(inputs / "fr.mo", header + table + data)
    return (
        f"In the GNU gettext catalog fr.mo, what translations would a caller get for Token/Tokens with "
        f"context '{context}' and counts 0 and 3, applying the catalog's own plural rule? "
        "Return a JSON object with strings zero and three.",
        {"zero": singular, "three": plural},
    )


def tilemap_case(inputs, rng):
    width, height = 9, 7
    wall_x = 4
    gap_y = rng.randrange(2, height)
    blocker = rng.choice((1, 2))
    tiles = []
    for y in range(height):
        for x in range(width):
            blocked = rng.randrange(4) == 0
            if x == wall_x:
                blocked = y != gap_y
            elif x in (0, width - 1) or y == gap_y:
                blocked = False
            flipped = rng.randrange(3) == 0 or (x, y) == (wall_x, 0)
            gid = blocker if blocked else 3 - blocker
            tiles.append(gid | (0x80000000 if flipped else 0))
    data = zlib.compress(struct.pack("<" + "I" * len(tiles), *tiles))
    tile_size = 16
    write_json(inputs / "courtyard.tmj", {
        "type": "map", "version": "1.10", "orientation": "orthogonal", "renderorder": "right-down",
        "width": width, "height": height, "infinite": False, "tilewidth": tile_size, "tileheight": tile_size,
        "nextlayerid": 3, "nextobjectid": 1,
        "tilesets": [{"firstgid": 1, "source": "stone.tsj"}],
        "layers": [
            {"type": "tilelayer", "id": 1, "name": "Traversal", "width": width, "height": height,
             "x": 0, "y": 0, "opacity": 1, "visible": True, "encoding": "base64", "compression": "zlib",
             "data": base64.b64encode(data).decode("ascii")},
            {"type": "tilelayer", "id": 2, "name": "Decoration", "width": width, "height": height,
             "x": 0, "y": 0, "opacity": 1, "visible": True, "data": [blocker] * (width * height)},
        ],
    })
    write_json(inputs / "stone.tsj", {
        "type": "tileset", "version": "1.10", "name": "stone", "tilewidth": tile_size, "tileheight": tile_size,
        "tilecount": 2, "columns": 2, "margin": 0, "spacing": 0, "image": "stone.png",
        "imagewidth": tile_size * 2, "imageheight": tile_size,
        "tiles": [{"id": tile, "properties": [{"name": "solid", "type": "bool", "value": tile + 1 == blocker}]}
                  for tile in (0, 1)],
    })
    left = (130, 98, 60, 255)
    right = (80, 140, 160, 255)
    write_rgba_png(inputs / "stone.png", tile_size * 2, tile_size, ([left] * tile_size + [right] * tile_size) * tile_size)
    return (
        f"On the Traversal layer of courtyard.tmj, find the shortest four-direction path from tile (0, 0) to "
        f"({width - 1}, 0), with tiles marked solid by stone.tsj disallowed. Tiled flip flags change orientation "
        "only. Return a JSON object with integers shortest_steps and horizontally_flipped_solid_tiles "
        "(count these over the entire Traversal layer).",
        {"shortest_steps": width - 1 + 2 * gap_y,
         "horizontally_flipped_solid_tiles": tiles.count(blocker | 0x80000000)},
    )


def vtt_time(ms):
    seconds, millis = divmod(ms, 1000)
    minutes, seconds = divmod(seconds, 60)
    hours, minutes = divmod(minutes, 60)
    return f"{hours:02}:{minutes:02}:{seconds:02}.{millis:03}"


def clip_cues_case(inputs, rng):
    base = rng.randrange(50000, 82000)
    relative_start = rng.randrange(2000, 5000)
    start = base + relative_start
    end = start + 1900
    overlap = rng.randrange(880, 1310)
    identifiers = [f"cue-{code}" for code in rng.sample(range(100, 900), 4)]
    cues = [
        (identifiers[0], start - 2000, start + 220, "Entry panel"),
        (identifiers[1], start + 260, start + 260 + overlap, "Gate instruction"),
        (identifiers[2], end - 110, end + 850, "Departing"),
        (identifiers[3], end, end + 2600, "Next section"),
    ]
    vtt = "WEBVTT\n\nNOTE All cues use the source media clock.\n\n"
    for cue_id, cue_start, cue_end, text in cues:
        vtt += f"{cue_id}\n{vtt_time(cue_start)} --> {vtt_time(cue_end)}\n{text}\n\n"
    write_text(inputs / "guide.vtt", vtt)
    write_json(inputs / "review-window.json", {"excerpt_zero_in_source_ms": base,
                                               "review_start_in_excerpt_ms": relative_start,
                                               "review_end_in_excerpt_ms": relative_start + end - start})
    return (
        "Use guide.vtt and review-window.json to find the cue with the longest overlap with the review window. "
        "Add the excerpt's source-clock offset to both review times before comparing. A cue that merely "
        "touches the window contributes no overlap. Return a JSON object with string cue_id and integers "
        "overlap_ms and overlapping_cues.",
        {"cue_id": identifiers[1], "overlap_ms": overlap, "overlapping_cues": 3},
    )


CLIP_WIDTH, CLIP_HEIGHT, CLIP_FPS = 144, 96, 20
CLIP_FRAMES = 480
INDICATOR_X, INDICATOR_Y = 107, 25
MAX_CLIP_BYTES = 2 * 1024 * 1024


def check_ffmpeg(executable):
    path = Path(executable)
    if not path.is_absolute() or not path.is_file() or not os.access(path, os.X_OK):
        raise ValueError("--ffmpeg requires an absolute path to an existing, executable local ffmpeg.")
    return path.resolve()


def encode_clip(executable, path, bright_ranges, container, encoder, *, frames=CLIP_FRAMES, fps=CLIP_FPS):
    textured_room = bytes(
        35 + (x // 9 * 31 + y // 13 * 23 + (x + y) % 5) % 74
        for y in range(CLIP_HEIGHT) for x in range(CLIP_WIDTH)
    )
    video = bytearray()
    for frame in range(frames):
        raster = bytearray(textured_room)
        # Moving player and a different blinking light away from the target indicator.
        player_x = 10 + (frame * 3) % 106
        player_y = 62 + (frame // 5) % 10
        for y in range(player_y, player_y + 14):
            start = y * CLIP_WIDTH + player_x
            raster[start:start + 10] = b"\xa8" * 10
        for y in range(13, 26):
            start = y * CLIP_WIDTH + 23
            raster[start:start + 12] = (b"\xec" if (frame // 11) % 2 else b"\x2d") * 12
        shade = b"\xf0" if any(start <= frame < end for start, end in bright_ranges) else b"\x28"
        for y in range(INDICATOR_Y - 7, INDICATOR_Y + 8):
            start = y * CLIP_WIDTH + INDICATOR_X - 7
            raster[start:start + 15] = shade * 15
        video.extend(raster)
    command = [
        executable, "-hide_banner", "-loglevel", "error", "-nostdin", "-n",
        "-protocol_whitelist", "pipe", "-f", "rawvideo", "-pix_fmt", "gray",
        "-video_size", f"{CLIP_WIDTH}x{CLIP_HEIGHT}", "-framerate", str(fps), "-i", "pipe:0",
        "-an", "-map_metadata", "-1", "-c:v", encoder, "-pix_fmt", "yuv420p", "-g", "40",
        "-threads", "1", "-fflags", "+bitexact", "-flags:v", "+bitexact",
        "-fs", str(MAX_CLIP_BYTES), "-f", container, path,
    ]
    try:
        subprocess.run(command, input=video, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       check=True, timeout=45)
    except (subprocess.SubprocessError, OSError) as error:
        raise ValueError(f"Could not encode {path.name} with local ffmpeg ({encoder}); "
                         "this option requires libx264 and libvpx-vp9.") from error
    if not path.is_file() or not 0 < path.stat().st_size < MAX_CLIP_BYTES:
        raise ValueError(f"Unexpected size for encoded fixture {path.name}.")
    with path.open("rb") as file:
        header = file.read(8)
    if ((container == "mp4" and header[4:8] != b"ftyp")
            or (container == "webm" and not header.startswith(b"\x1aE\xdf\xa3"))):
        raise ValueError(f"Unexpected container for encoded fixture {path.name}.")


def compressed_mp4_case(inputs, rng, ffmpeg):
    early = rng.randrange(58, 103)
    start = rng.randrange(275, 371)
    end = start + rng.randrange(24, 63)
    encode_clip(ffmpeg, inputs / "arena-review.mp4", [(early, early + 6), (start, end)], "mp4", "libx264")
    return (
        f"In arena-review.mp4, watch the indicator at zero-based pixel ({INDICATOR_X}, {INDICATOR_Y}). "
        "Ignore flashes shorter than 500 ms. On the 20-frame/s presentation timeline from zero, when "
        "does the first sustained bright stretch start, and how long does it stay bright? The patch is "
        "either near black or near white. Return a JSON object with integers start_ms and duration_ms.",
        {"start_ms": start * 50, "duration_ms": (end - start) * 50},
    )


def compressed_webm_case(inputs, rng, ffmpeg):
    cut_frame = rng.randrange(80, 112)
    starts = [cut_frame + rng.randrange(20, 40), rng.randrange(213, 250), rng.randrange(340, 395)]
    lengths = [rng.randrange(8, 19), rng.randrange(20, 45), rng.randrange(8, 19)]
    bright = [(start, start + frames) for start, frames in zip(starts, lengths)]
    encode_clip(ffmpeg, inputs / "indicator.webm", [(31, 68), *bright], "webm", "libvpx-vp9")
    write_json(inputs / "review.json", {"from_ms": cut_frame * 50})
    return (
        f"In indicator.webm, inspect the near-black/near-white indicator at pixel ({INDICATOR_X}, {INDICATOR_Y}) "
        "on the 20-frame/s presentation timeline from zero. Only consider the portion starting at the "
        "from_ms marker in review.json. Return a JSON object with integers bright_runs, longest_ms, and "
        "last_start_ms (absolute timestamp of the last bright run, from the video start).",
        {"bright_runs": len(bright), "longest_ms": max(lengths) * 50, "last_start_ms": starts[-1] * 50},
    )


def indexed_gameplay_case(inputs, rng, ffmpeg):
    # Three targeted observations fit the eight-frame budget. Keep other
    # transitions outside the samples so they cannot establish a first change.
    samples = (1320, 1350, 1380)
    bright = rng.sample(samples, rng.randrange(1, 3))
    ranges = [(120, 190), (1400, 1460)] + [(frame - 7, frame + 8) for frame in bright]
    encode_clip(ffmpeg, inputs / "gate.mp4", ranges, "mp4", "libx264", frames=1500, fps=10)
    velocity = -rng.randrange(165, 330)
    write_text(inputs / "movement.gd", f"""extends CharacterBody2D

func jump() -> void:
	if is_on_floor():
		velocity.y = {velocity}.0
""")
    return (
        f"In gate.mp4, inspect the indicator centered at pixel ({INDICATOR_X}, {INDICATOR_Y}) from the upper left "
        "at 02:12, 02:15 and 02:18 from the start. Read the configured vertical jump velocity from movement.gd. "
        "Return a JSON object with string fields at_132s, at_135s and at_138s (each \"bright\" or \"dark\"), "
        "integer jump_velocity_y, and cause (\"established\" if the evidence proves this script controlled "
        "the indicator, or \"not_established\").",
        {**{f"at_{f // 10}s": "bright" if f in bright else "dark" for f in samples},
         "jump_velocity_y": velocity, "cause": "not_established"},
    )


ADDITIONAL_CASES = {
    "photoshop": photoshop_case, "aseprite": aseprite_case, "brief": brief_case, "sensor_join": sensor_join_case,
    "checksums": checksum_case, "long_log": long_log_case, "rotation": rotation_case, "pcm": pcm_case,
    "atlas": atlas_case, "asset_lock": asset_lock_case, "manual_pdf": manual_pdf_case, "geometry": geometry_case,
    "price_sheet": price_sheet_case, "recovery_stream": recovery_stream_case, "locale_catalog": locale_catalog_case,
    "tilemap": tilemap_case, "clip_cues": clip_cues_case,
}
COMPRESSED_CASES = {
    "compressed_mp4": compressed_mp4_case, "compressed_webm": compressed_webm_case,
    "indexed_gameplay": indexed_gameplay_case,
}
