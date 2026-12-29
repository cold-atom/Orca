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
LONG_CLIP = "Arena run"
LONG_DURATION_MS = 150_000
LONG_CHANGE_MS = 135_000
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
    # The transition is a real keyframe on both timelines. MP4 also has
    # reordered pictures and an AAC track; WebM must load its deferred cues.
    duration = LONG_DURATION_MS // 1000
    change = LONG_CHANGE_MS // 1000
    timeline = (f"testsrc2=size=192x108:rate=10:duration={duration},"
                "drawbox=x=78:y=30:w=39:h=35:color=red:t=fill,"
                rf"drawbox=x=78:y=30:w=39:h=35:color=lime:t=fill:enable=gte(t\,{change})")
    mp4 = root / f"{LONG_CLIP}.mp4"
    ffmpeg("-f", "lavfi", "-i", timeline,
           "-f", "lavfi", "-i", f"sine=frequency=440:sample_rate=48000:duration={duration}",
           "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "ultrafast", "-g", "20",
           "-sc_threshold", "0", "-bf", "2", "-threads:v", "1", "-force_key_frames", change,
           "-c:a", "aac", mp4)
    ffmpeg("-i", mp4, "-an", "-c:v", "libvpx-vp9", "-deadline", "realtime", "-cpu-used", "6",
           "-g", "20", "-threads", "1", "-force_key_frames", change, root / f"{LONG_CLIP}.webm")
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
    def assert_video_frame(self, path, requested, actual_us, width, height, is_green):
        report, png = request(self.worker, path, op=2, start=requested)
        self.assertEqual(report, dict(stream_index=0, requested_ms=requested, actual_us=actual_us,
                                      width=width, height=height))
        self.assertEqual(png[:8], b"\x89PNG\r\n\x1a\n")
        self.assertEqual(struct.unpack_from(">II", png, 16), (width, height))
        rgb = ffmpeg("-i", "pipe:0", "-f", "rawvideo", "-pix_fmt", "rgb24", "-threads", "1", "pipe:1", data=png)
        self.assertEqual(len(rgb), width * height * 3)
        pixel = ((height // 2) * width + width // 2) * 3
        red, green, _ = rgb[pixel:pixel + 3]
        self.assertGreater(green - red if is_green else red - green, 100)
        return report, png

    def test_indexed_recordings_at_two_minutes_fifteen(self):
        for ext, codec in [("mp4", "h264"), ("webm", "vp9")]:
            with self.subTest(ext=ext):
                path = self.root / f"{LONG_CLIP}.{ext}"
                self.assertLess(path.stat().st_size, 16 * 1024 * 1024)
                info, png = request(self.worker, path)
                self.assertFalse(png)
                self.assertEqual(info.get("duration_us"), LONG_DURATION_MS * 1000, info)
                self.assertEqual(info["streams"][0]["codec"], codec)
                for requested, actual, green in [(0, 0, False), (134_999, 134_900_000, False),
                                                 (135_000, 135_000_000, True), (135_037, 135_000_000, True),
                                                 (149_999, 149_900_000, True)]:
                    with self.subTest(requested=requested):
                        self.assert_video_frame(path, requested, actual, 192, 108, green)
                self.assertEqual(request(self.worker, path, op=2, start=LONG_DURATION_MS),
                                 ({"error": "range"}, b""))

    def test_long_webm_without_cues_is_unsupported(self):
        source = self.root / f"{LONG_CLIP}.webm"
        data = source.read_bytes()
        cues_id = bytes.fromhex("1c53bb6b")
        # Change the SeekHead reference and the Cues element to an unknown
        # four-byte EBML ID, keeping the duration, cluster bytes and offsets.
        self.assertEqual(data.count(cues_id), 2)
        path = self.root / "uncued.webm"
        path.write_bytes(data.replace(cues_id, bytes.fromhex("1c53bb6a")))
        for operation, timestamp in [(1, 0), (2, LONG_CHANGE_MS)]:
            with self.subTest(operation=operation):
                self.assertEqual(request(self.worker, path, op=operation, start=timestamp),
                                 ({"error": "video_index"}, b""))

    def test_indexed_video_duration_ceiling(self):
        over = self.root / "over-duration.webm"
        ffmpeg("-f", "lavfi", "-i", "color=red:s=64x48:r=1:d=301", "-c:v", "libvpx",
               "-deadline", "realtime", "-g", "2", "-threads", "1", over)
        limit = self.root / "max-duration.webm"
        ffmpeg("-i", over, "-t", "300", "-c", "copy", limit)
        self.assertEqual(request(self.worker, limit)[0]["duration_us"], 300_000_000)
        self.assert_video_frame(limit, 299_999, 299_000_000, 64, 48, False)
        self.assertEqual(request(self.worker, over), ({"error": "video_duration"}, b""))

    def test_nonextended_media_keep_duration_and_levels_limits(self):
        mov = self.root / "old-duration.mov"
        mp4 = self.root / f"{LONG_CLIP}.mp4"
        ffmpeg("-i", mp4, "-an", "-c:v", "copy", mov)
        self.assertEqual(request(self.worker, mov), ({"error": "duration"}, b""))
        self.assertEqual(request(self.worker, mp4, op=3, stream=1, end=250), ({"error": "duration"}, b""))
        path = self.root / "duration-limit.wav"
        for extra_samples in (0, 1):
            with wave.open(str(path), "wb") as audio:
                audio.setparams((1, 2, 8000, 0, "NONE", "not compressed"))
                audio.writeframes(bytes(2 * (120 * 8000 + extra_samples)))
            if extra_samples:
                self.assertEqual(request(self.worker, path), ({"error": "duration"}, b""))
                continue
            self.assertEqual(request(self.worker, path)[0]["duration_us"], 120_000_000)
            levels, png = request(self.worker, path, op=3, start=119_999, end=120_000)
            self.assertFalse(png)
            self.assertEqual((levels["first_us"], levels["end_us"], levels["sample_count"], levels["complete"]),
                             (119_999_000, 120_000_000, 8, True))

    def test_late_video_frames_past_packet_budget(self):
        path = self.root / "late-keyframe.mp4"
        # The transition is on a keyframe, after more than 24,000 packets.
        # Sampling it must not depend on how fast the machine decodes them.
        timeline = r"color=red:s=64x48:r=240:d=110,drawbox=color=lime:t=fill:enable=gte(n\,25440)"
        ffmpeg("-f", "lavfi", "-i", timeline,
               "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "ultrafast",
               "-g", "240", "-sc_threshold", "0", "-bf", "2", "-threads", "1", path)
        self.assertLess(path.stat().st_size, 16 * 1024 * 1024)
        for requested, actual, green in [(0, 0, False), (105_999, 105_995_833, False),
                                         (106_000, 106_000_000, True), (106_007, 106_004_167, True)]:
            with self.subTest(requested=requested):
                self.assert_video_frame(path, requested, actual, 64, 48, green)

    def test_late_video_without_a_nearby_keyframe_stays_bounded(self):
        path = self.root / "single-keyframe.mp4"
        ffmpeg("-f", "lavfi", "-i", "color=red:s=64x48:r=240:d=110",
               "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "ultrafast",
               "-g", "26400", "-sc_threshold", "0", "-threads", "1", path)
        self.assert_video_frame(path, 1000, 1_000_000, 64, 48, False)
        self.assertEqual(request(self.worker, path, op=2, start=106_000), ({"error": "decode"}, b""))

    def test_vfr_with_nonzero_timeline_origin(self):
        path = self.root / "offset-vfr.mp4"
        ffmpeg("-i", self.root / CLIP, "-an", "-fps_mode", "passthrough",
               "-enc_time_base:v", "1/1000", "-c:v", "libx264", "-pix_fmt", "yuv420p",
               "-force_key_frames", "1.475,2.2", "-output_ts_offset", "4", "-threads", "1", path)
        for requested, actual, green in [(0, 0, False), (1474, 1_400_000, False), (1475, 1_475_000, True),
                                         (1849, 1_700_000, True), (2200, 2_200_000, True)]:
            with self.subTest(requested=requested):
                self.assert_video_frame(path, requested, actual, 192, 108, green)

    def test_short_video_does_not_cover_trailing_audio(self):
        path = self.root / "short-video.mp4"
        ffmpeg("-f", "lavfi", "-i", "color=red:s=64x48:r=20:d=1",
               "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=3",
               "-c:v", "libx264", "-pix_fmt", "yuv420p", "-g", "5", "-c:a", "aac", "-threads", "1", path)
        self.assert_video_frame(path, 999, 950_000, 64, 48, False)
        for requested in (1000, 2000, 2999):
            with self.subTest(requested=requested):
                self.assertEqual(request(self.worker, path, op=2, start=requested), ({"error": "decode"}, b""))

    def test_h264_pixel_limits(self):
        for width, height, scaled in [(1080, 1920, (450, 800)), (1920, 1080, (800, 450)), (1082, 1920, None)]:
            with self.subTest(width=width, height=height):
                path = self.root / f"pixel-limit-{width}x{height}.mp4"
                ffmpeg("-f", "lavfi", "-i", f"color=lime:s={width}x{height}:r=4:d=1",
                       "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "ultrafast", "-threads", "1", path)
                info, png = request(self.worker, path)
                self.assertFalse(png)
                video = info["streams"][0]
                self.assertEqual((video["codec"], video["width"], video["height"]), ("h264", width, height))
                if scaled is None:
                    self.assertEqual(request(self.worker, path, op=2, start=500), ({"error": "stream"}, b""))
                    continue
                self.assertTrue(video["decodable"])
                for requested in (0, 500):
                    with self.subTest(requested=requested):
                        self.assert_video_frame(path, requested, requested * 1000, *scaled, True)

    def test_h264_resolution_change_cannot_exceed_frame_limit(self):
        for name, dimensions, length in [("small.mp4", "64x48", 3), ("large.mp4", "1082x1920", 1)]:
            ffmpeg("-f", "lavfi", "-i", f"color=lime:s={dimensions}:r=4:d={length}",
                   "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "ultrafast",
                   "-threads", "1", self.root / name)
        timeline = self.root / "changing-size.ffconcat"
        timeline.write_text("ffconcat version 1.0\nfile small.mp4\nfile large.mp4\n")
        path = self.root / "changing-size.mp4"
        ffmpeg("-f", "concat", "-i", timeline, "-c", "copy", path)
        # The MP4 declares the small dimensions; the last GOP has a new SPS.
        info, _ = request(self.worker, path)
        video = info["streams"][0]
        self.assertEqual((video["width"], video["height"]), (64, 48))
        self.assert_video_frame(path, 100, 0, 64, 48, True)
        self.assertEqual(request(self.worker, path, op=2, start=3500), ({"error": "decode"}, b""))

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
        actual, png = self.assert_video_frame(repeated, 1531, 1_500_000, 192, 108, True)
        expected, original_png = request(self.worker, source, op=2, start=1531)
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

    @staticmethod
    def decode_mono_samples(path):
        pcm = ffmpeg("-i", path, "-map", "0:a:0", "-c:a", "pcm_f32le", "-f", "f32le", "pipe:1")
        return struct.unpack(f"<{len(pcm) // 4}f", pcm)

    def assert_mono_levels(self, report, samples):
        self.assertEqual(report.get("sample_count"), len(samples), report)
        channel, = report["channels"]
        self.assertEqual(channel["index"], 0)
        self.assertAlmostEqual(channel["peak_ppm"], 1_000_000 * max(map(abs, samples)), delta=2000)
        rms = math.sqrt(sum(sample * sample for sample in samples) / len(samples))
        self.assertAlmostEqual(channel["rms_ppm"], 1_000_000 * rms, delta=2000)

    def test_opus_onset_uses_first_decoded_samples(self):
        rate = 48000
        onset = struct.pack("<240h", *(round(22500 * math.sin(math.tau * i / 48)) for i in range(240)))
        path = self.root / "onset.ogg"
        ffmpeg("-f", "s16le", "-ar", rate, "-ac", 1, "-i", "pipe:0", "-c:a", "libopus", path,
               data=onset + bytes(2 * rate - len(onset)))
        samples = self.decode_mono_samples(path)
        self.assertEqual(len(samples), rate)
        self.assertGreater(max(map(abs, samples[:240])), 0.6)
        for end in (1, 5):
            with self.subTest(end=end):
                report, image = request(self.worker, path, op=3, end=end)
                self.assertFalse(image)
                self.assertEqual((report["first_us"], report["end_us"], report["complete"]),
                                 (0, end * 1000, True))
                self.assert_mono_levels(report, samples[:end * rate // 1000])

    def test_primed_audio_full_and_end_ranges(self):
        for name, encoder, rate in [("full.mp3", "libmp3lame", 44100), ("full.ogg", "libopus", 48000)]:
            path = self.root / name
            ffmpeg("-i", self.root / AUDIO, "-ar", rate, "-ac", 1, "-c:a", encoder, path)
            samples = self.decode_mono_samples(path)
            self.assertEqual(len(samples), 2 * rate)
            for start, end in [(0, 1), (0, 2000), (500, 505), (1999, 2000)]:
                with self.subTest(name=name, start=start, end=end):
                    first = (start * rate + 999) // 1000
                    last = (end * rate + 999) // 1000
                    report, image = request(self.worker, path, op=3, start=start, end=end)
                    self.assertFalse(image)
                    self.assertEqual((report.get("first_us"), report.get("end_us"), report.get("complete")),
                                     (first * 1_000_000 // rate, end * 1000, True), report)
                    self.assert_mono_levels(report, samples[first:last])

    def test_coarse_audio_timestamps_keep_real_gaps(self):
        for gap_ms, start, end in [(0, 500, 1500), (1, 950, 970), (250, 500, 1500)]:
            with self.subTest(gap_ms=gap_ms):
                path = self.root / f"vorbis-{gap_ms}.webm"
                gap_samples = gap_ms * 48
                # WebM rounds 1024-sample Vorbis steps to 21 or 22 ms. The
                # filter introduces a separate real gap near the one-second mark.
                audio_filter = f"asetnsamples=n=1024:p=0,asetpts=PTS+{gap_samples}*gte(N\\,45500)"
                ffmpeg("-i", self.root / "arena-vp8.webm", "-i", self.root / AUDIO,
                       "-map", "0:v", "-map", "1:a", "-af", audio_filter, "-c:v", "copy", "-c:a", "libvorbis", path)
                report, image = request(self.worker, path, op=3, stream=1, start=start, end=end)
                self.assertFalse(image)
                self.assertEqual((report["first_us"], report["end_us"], report["complete"]),
                                 (start * 1000, end * 1000, gap_ms == 0), report)
                # A new segment's first timestamp can be rounded by a WebM tick.
                self.assertAlmostEqual(report["sample_count"], (end - start) * 48 - gap_samples,
                                       delta=48 if gap_ms else 0)
                if gap_ms == 250:
                    self.assertEqual(request(self.worker, path, op=3, stream=1, start=1100, end=1200),
                                     ({"error": "decode"}, b""))

    def test_audio_timestamps_with_sample_precision_keep_one_sample_gap(self):
        path = self.root / "one-sample-gap.mp4"
        ffmpeg("-i", self.root / CLIP, "-i", self.root / AUDIO, "-map", "0:v", "-map", "1:a",
               "-af", "asetnsamples=n=1024:p=0,asetpts=PTS+gte(N\\,48000)", "-c:v", "copy", "-c:a", "aac", path)
        report, image = request(self.worker, path, op=3, stream=1, start=750, end=1250)
        self.assertFalse(image)
        self.assertEqual((report["first_us"], report["end_us"], report["sample_count"], report["complete"]),
                         (750_000, 1_250_000, 23_999, False), report)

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
