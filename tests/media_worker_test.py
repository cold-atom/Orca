#!/usr/bin/env python3
"""Generate synthetic fixtures and exercise the real offline media worker."""
import argparse
import json
import math
import os
import signal
import struct
import subprocess
import tempfile
import time
import unittest
import wave
from pathlib import Path

CONTAINERS = {"mp4": 1, "mov": 2, "webm": 3, "ogv": 4, "wav": 5, "mp3": 6, "ogg": 7, "flac": 8}
CLIP = "Arena replay.mp4"
FRAME_MS = [0, 200, 400, 600, 800, 1000, 1200, 1400, 1475, 1550, 1625, 1700, 1850, 2000, 2200, 2400, 2600, 2800]
CHANGE_MS = 1475
AUDIO = "Engine tone.wav"


def ffmpeg(*args, data=None):
    return subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-nostdin", "-y",
                           "-filter_threads", "1", *map(str, args)], input=data, stdout=subprocess.PIPE,
                          check=True).stdout


def gameplay_frame(index, changed):
    width, height = 192, 108
    pixels = bytearray()
    for y in range(height):
        for x in range(width):
            color = (22, 31, 51) if (x // 12 + y // 12) % 2 else (26, 37, 62)
            if y >= 90 or x in (4, 187) or y in (12, 86):
                color = (47, 73, 105)
            if 9 <= x < 60 and 4 <= y <= 9:
                color = (105, 225, 125) if x < 52 - index else (61, 77, 95)
            if 22 + 6 * index <= x < 34 + 6 * index and 67 <= y < 79:
                color = (72, 200, 250)
            if 78 <= x < 117 and 30 <= y < 65:
                color = (18, 210, 52) if changed else (225, 29, 35)
            pixels.extend(color)
    return f"P6\n{width} {height}\n255\n".encode() + pixels


def generate_fixtures(root, matrix=False):
    root.mkdir(parents=True, exist_ok=True)
    entries = ["ffconcat version 1.0"]
    with tempfile.TemporaryDirectory(dir=root) as work:
        work = Path(work)
        for index, (start, end) in enumerate(zip(FRAME_MS, FRAME_MS[1:] + [3000])):
            name = f"arena-{index}.ppm"
            (work / name).write_bytes(gameplay_frame(index, start >= CHANGE_MS))
            entries.extend([f"file {name}", "option framerate 1000", f"duration {(end - start) / 1000:.3f}"])
        entries.extend([f"file arena-{len(FRAME_MS) - 1}.ppm", "option framerate 1000"])
        timeline = work / "arena.ffconcat"
        timeline.write_text("\n".join(entries) + "\n")
        ffmpeg("-f", "concat", "-safe", "0", "-i", timeline,
               "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=3",
               "-t", "3", "-fps_mode", "vfr", "-c:v", "libx264", "-pix_fmt", "yuv420p",
               "-enc_time_base:v", "1/1000", "-c:a", "aac", root / CLIP)
    (root / "Broken.mp4").write_bytes(b"\x00\x00\x00\x18ftypisom\x00\x00\x02\x00")
    with wave.open(str(root / AUDIO), "wb") as audio:
        audio.setparams((2, 2, 48000, 0, "NONE", "not compressed"))
        samples = bytearray()
        for i in range(96000):
            scale = 0 if i < 24000 else 1 if i < 72000 else 0.5
            frequency = math.sin(2 * math.pi * (i % 48) / 48) * scale
            samples.extend(struct.pack("<hh", round(frequency * 16384), round(frequency * 4096)))
        audio.writeframes(samples)
    if matrix:
        for ext, codec in [("mov", "mpeg4"), ("webm", "libvpx-vp9"), ("ogv", "libtheora")]:
            ffmpeg("-i", root / CLIP, "-an", "-vf", "fps=20", "-c:v", codec, root / f"arena.{ext}")
        ffmpeg("-i", root / CLIP, "-an", "-vf", "fps=20", "-c:v", "libvpx", root / "arena-vp8.webm")
        for name, codec in [("tone.mp3", "libmp3lame"), ("tone.ogg", "libvorbis"),
                            ("tone-opus.ogg", "libopus"), ("tone.flac", "flac")]:
            ffmpeg("-i", root / AUDIO, "-c:a", codec, root / name)
        ffmpeg("-i", root / CLIP, "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=1",
               "-map", "0:v", "-map", "1:a", "-c:v", "copy", "-c:a", "aac", root / "short-track.mp4")


def request(worker, path, op=1, stream=0, start=0, end=0, container=None):
    snapshot = path.read_bytes()
    args = struct.pack("<4BII", op, container or CONTAINERS[path.suffix[1:].lower()], stream, 0, start, end)
    packet = struct.pack("<4sII", b"OMD1", len(args), len(snapshot)) + args + snapshot
    child = subprocess.run([worker, "--inspect-media-v1"], input=packet, capture_output=True, timeout=12, check=True)
    magic, report_size, image_size = struct.unpack_from("<4sII", child.stdout)
    assert magic == b"OMD1" and not child.stderr and 2 <= report_size <= 3072
    assert image_size <= 1024 * 1024 and len(child.stdout) == 12 + report_size + image_size
    return json.loads(child.stdout[12:12 + report_size]), child.stdout[12 + report_size:]


def insert_theora_repeat(source):
    # Older FFmpeg encoders can omit duplicate packets. Insert an explicit
    # zero-byte repeat at the start of the second video page and update its CRC.
    offset = 0
    for _ in range(3):
        segment_count = source[offset + 26]
        payload = offset + 27 + segment_count
        offset = payload + sum(source[offset + 27:payload])
    header = bytearray(source[offset:offset + 27])
    assert header[:4] == b"OggS" and header[5] == 0 and header[26] < 255
    payload = offset + 27 + header[26]
    end = payload + sum(source[offset + 27:payload])
    header[26] += 1
    header[22:26] = bytes(4)
    page = header + b"\0" + source[offset + 27:end]
    crc = 0
    for byte in page:
        crc ^= byte << 24
        for _ in range(8):
            crc = ((crc << 1) ^ (0x04C11DB7 if crc & 0x80000000 else 0)) & 0xFFFFFFFF
    page[22:26] = crc.to_bytes(4, "little")
    return source[:offset] + page + source[end:]


class MediaTest(unittest.TestCase):
    def test_gameplay_vfr_and_end(self):
        path = self.root / CLIP
        info, png = request(self.worker, path)
        self.assertFalse(png)
        self.assertAlmostEqual(info["duration_us"], 3_000_000, delta=1000)
        self.assertEqual([(x["type"], x["codec"]) for x in info["streams"]], [("video", "h264"), ("audio", "aac")])
        for requested, actual in [(250, 200), (1300, 1200), (2000, 2000), (1474, 1400), (1475, 1475), (2999, 2800)]:
            with self.subTest(requested=requested):
                report, png = request(self.worker, path, op=2, start=requested)
                self.assertEqual(report, dict(stream_index=0, requested_ms=requested, actual_us=actual * 1000,
                                              width=192, height=108))
                rgb = ffmpeg("-i", "pipe:0", "-f", "rawvideo", "-pix_fmt", "rgb24", "-threads", "1", "pipe:1", data=png)
                red, green, _ = rgb[(42 * 192 + 96) * 3:][:3]
                self.assertEqual(green > red, actual >= CHANGE_MS)
        self.assertEqual(request(self.worker, path, op=2, start=3000), ({"error": "range"}, b""))

    def test_video_matrix(self):
        for file, codec in [("arena.mov", "mpeg4"), ("arena.webm", "vp9"),
                            ("arena-vp8.webm", "vp8"), ("arena.ogv", "theora")]:
            with self.subTest(file=file):
                path = self.root / file
                info, png = request(self.worker, path)
                self.assertEqual(info["streams"][0]["codec"], codec)
                self.assertFalse(png)
                report, png = request(self.worker, path, op=2, start=1531)
                self.assertEqual(report.get("actual_us"), 1_500_000, report)
                self.assertTrue(png.startswith(b"\x89PNG\r\n\x1a\n"))

    def test_theora_empty_repeat_packet_preserves_decoded_timestamp(self):
        source = self.root / "arena.ogv"
        repeated = self.root / "arena-with-repeat.ogv"
        repeated.write_bytes(insert_theora_repeat(source.read_bytes()))
        actual, png = request(self.worker, repeated, op=2, start=1531)
        expected, original_png = request(self.worker, source, op=2, start=1531)
        self.assertEqual(actual.get("actual_us"), 1_500_000, actual)
        self.assertEqual((actual, png), (expected, original_png))

    def test_malformed_and_wrong_stream(self):
        self.assertEqual(request(self.worker, self.root / "Broken.mp4"), ({"error": "invalid_media"}, b""))
        self.assertEqual(request(self.worker, self.root / CLIP, container=3), ({"error": "invalid_media"}, b""))
        self.assertEqual(request(self.worker, self.root / CLIP, op=2, stream=1), ({"error": "stream"}, b""))
        self.assertEqual(request(self.worker, self.root / CLIP, op=3, stream=0, end=250), ({"error": "stream"}, b""))
        self.assertEqual(request(self.worker, self.root / AUDIO, op=3, start=1999, end=2001), ({"error": "range"}, b""))

    def test_limits_and_idle_worker(self):
        header = struct.pack("<4sII", b"OMD1", 12, 16 * 1024 * 1024 + 1)
        oversized = subprocess.run([self.worker, "--inspect-media-v1"], input=header, capture_output=True, timeout=3)
        self.assertEqual((oversized.returncode, oversized.stdout, oversized.stderr), (1, b"", b""))
        inherited = dict(entry.split(":", 1) for entry in Path("/proc/self/status").read_text().splitlines())
        with subprocess.Popen([self.worker, "--inspect-media-v1"], stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE) as child:
            proc = Path(f"/proc/{child.pid}")
            until = time.monotonic() + 2
            while time.monotonic() < until:
                status = dict(entry.split(":", 1) for entry in (proc / "status").read_text().splitlines())
                if int(status["Seccomp_filters"]) > int(inherited["Seccomp_filters"]):
                    break
                time.sleep(0.01)
            self.assertEqual(int(status["Seccomp"]), 2)
            self.assertEqual(int(status["Seccomp_filters"]), int(inherited["Seccomp_filters"]) + 1)
            self.assertEqual(int(status["NoNewPrivs"]), 1)
            self.assertEqual({path.name for path in (proc / "fd").iterdir()}, {"0", "1"})
            self.assertTrue(os.readlink(proc / "fd/0").startswith("pipe:"))
            self.assertTrue(os.readlink(proc / "fd/1").startswith("pipe:"))
            self.assertEqual(child.wait(timeout=10), -signal.SIGALRM)
            self.assertEqual((child.stdout.read(), child.stderr.read()), (b"", b""))

    def test_audio_matrix(self):
        for file, codec in [(AUDIO, "pcm_s16le"), ("tone.mp3", "mp3"), ("tone.ogg", "vorbis"),
                            ("tone-opus.ogg", "opus"), ("tone.flac", "flac")]:
            with self.subTest(file=file):
                path = self.root / file
                info, png = request(self.worker, path)
                self.assertFalse(png)
                self.assertAlmostEqual(info["duration_us"], 2_000_000, delta=100_000)
                stream = info["streams"][0]
                self.assertEqual((stream["type"], stream["codec"], stream["channels"], stream["sample_rate"]),
                                 ("audio", codec, 2, 48000))
                levels, png = request(self.worker, path, op=3, start=750, end=1250)
                self.assertFalse(png)
                self.assertEqual((levels["start_ms"], levels["end_ms"], levels["first_us"], levels["end_us"],
                                  levels["sample_count"], levels["complete"]), (750, 1250, 750000, 1250000, 24000, True))
                for row, peak, rms in zip(levels["channels"], (500000, 125000), (353553, 88388)):
                    self.assertAlmostEqual(row["peak_ppm"], peak, delta=peak // 8)
                    self.assertAlmostEqual(row["rms_ppm"], rms, delta=rms // 8)

    def test_requested_audio_ranges_and_embedded_track(self):
        path = self.root / AUDIO
        silence, image = request(self.worker, path, op=3, start=125, end=375)
        self.assertFalse(image)
        self.assertEqual(silence["sample_count"], 12000)
        self.assertEqual(silence["channels"], [dict(index=i, peak_ppm=0, rms_ppm=0) for i in range(2)])
        end, _ = request(self.worker, path, op=3, start=1750, end=2000)
        self.assertTrue(end["complete"])
        self.assertEqual([level["peak_ppm"] for level in end["channels"]], [250000, 62500])
        aac, image = request(self.worker, self.root / CLIP, op=3, stream=1, start=400, end=800)
        self.assertFalse(image)
        self.assertEqual((aac["stream_index"], aac["sample_count"], aac["complete"]), (1, 19200, True))
        self.assertTrue(110000 <= aac["channels"][0]["peak_ppm"] <= 140000)
        short, image = request(self.worker, self.root / "short-track.mp4", op=3, stream=1, start=750, end=1250)
        self.assertFalse(image)
        self.assertFalse(short["complete"])
        self.assertEqual(short["first_us"], 750000)
        self.assertTrue(1_000_000 <= short["end_us"] < 1_030_000)
        self.assertTrue(12000 <= short["sample_count"] < 13000)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--worker", type=Path)
    parser.add_argument("--fixtures", type=Path, help="Only generate the gameplay and tone fixtures")
    options = parser.parse_args()
    if options.fixtures:
        generate_fixtures(options.fixtures)
    else:
        if not options.worker:
            parser.error("--worker is required unless generating fixtures")
        with tempfile.TemporaryDirectory(prefix="orca-media-") as temp:
            MediaTest.root = Path(temp)
            MediaTest.worker = options.worker.resolve()
            generate_fixtures(MediaTest.root, matrix=True)
            unittest.main(argv=[__file__])
