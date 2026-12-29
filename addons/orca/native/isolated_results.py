"""Validate the python3 job's declared files after its process domain is empty."""

import base64
from decimal import Decimal, InvalidOperation
import hashlib
import json
import os
import stat
import struct
import unicodedata
import zlib


# Keep these bounds and the wire budget in sync with isolated_job_preview.gd.
SUMMARY_FILE_BYTES = 16 * 1024
PREVIEW_FILE_BYTES = 96 * 1024
PREVIEW_EDGE = 256
MAX_SHARE_BYTES = 4096
MAX_DATA_DEPTH = 6
MAX_DATA_NODES = 256
MAX_KEY_BYTES = 128
MAX_SAFE_INTEGER = 2**53 - 1
MAX_DECIMAL_DIGITS = 12
MIN_MAGNITUDE = Decimal("1e-12")
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
READ_FLAGS = os.O_RDONLY | os.O_CLOEXEC | os.O_NOFOLLOW | os.O_NONBLOCK


def _identity(info):
    return (info.st_dev, info.st_ino, info.st_mode, info.st_nlink, info.st_size,
            info.st_mtime_ns, info.st_ctime_ns)


def _read_file(directory_fd, name, limit):
    before = os.stat(name, dir_fd=directory_fd, follow_symlinks=False)
    if not stat.S_ISREG(before.st_mode) or before.st_nlink != 1 or not 0 < before.st_size <= limit:
        raise ValueError("Expected a bounded, single-link regular artifact")
    expected = _identity(before)
    fd = os.open(name, READ_FLAGS, dir_fd=directory_fd)
    try:
        if _identity(os.fstat(fd)) != expected:
            raise ValueError("Artifact changed before open")
        data = os.pread(fd, limit + 1, 0)
        if (len(data) != before.st_size or _identity(os.fstat(fd)) != expected
                or _identity(os.stat(name, dir_fd=directory_fd, follow_symlinks=False)) != expected):
            raise ValueError("Artifact changed during read")
        return data
    finally:
        os.close(fd)


def _unique_object(pairs):
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError("Duplicate JSON key")
    return result


def _number(token):
    if len(token) > 64:
        raise ValueError("Oversized JSON number")
    try:
        exact = Decimal(token)
    except InvalidOperation as error:
        raise ValueError("Invalid JSON number") from error
    if not exact.is_finite() or (exact.is_zero() and exact.is_signed()):
        raise ValueError("Expected a finite JSON number without signed zero")
    if exact.is_zero():
        return 0
    magnitude = exact.copy_abs()
    if not MIN_MAGNITUDE <= magnitude <= MAX_SAFE_INTEGER:
        raise ValueError("JSON number outside lossless bounds")
    if exact == exact.to_integral_value():
        return int(exact)
    value = float(exact)
    canonical = Decimal(repr(value))
    _, digits, exponent = canonical.as_tuple()
    if canonical != exact or len(digits) > MAX_DECIMAL_DIGITS or exponent < -MAX_DECIMAL_DIGITS:
        raise ValueError("JSON decimal outside lossless bounds; use a string")
    return value


def _check_text(text, limit):
    if any(char == "\ufffd" or unicodedata.category(char) in ("Cc", "Cf", "Cs", "Zl", "Zp")
           for char in text):
        raise ValueError("JSON text contains a control or invalid code point")
    if len(text.encode("utf-8")) > limit:
        raise ValueError("JSON text too large")


def _check_data(value, depth, remaining):
    if depth > MAX_DATA_DEPTH or remaining < 1:
        raise ValueError("JSON data exceeds depth or node limits")
    remaining -= 1
    if isinstance(value, dict):
        for key, item in value.items():
            _check_text(key, MAX_KEY_BYTES)
            remaining = _check_data(item, depth + 1, remaining - 1)
    elif isinstance(value, list):
        for item in value:
            remaining = _check_data(item, depth + 1, remaining)
    elif isinstance(value, str):
        _check_text(value, MAX_SHARE_BYTES)
    return remaining


def _json(value):
    return json.dumps(value, ensure_ascii=False, allow_nan=False, separators=(",", ":"), sort_keys=True)


def _read_summary(contents):
    fixed_decimal_growth = 0

    def parse_number(token):
        nonlocal fixed_decimal_growth
        value = _number(token)
        if type(value) is float:
            # Godot displays these bounded numbers in fixed decimal notation.
            # Digits do not change when the excerpt and receipt are escaped.
            shortest = repr(value)
            fixed_decimal_growth += max(0, len(format(Decimal(shortest), "f")) - len(shortest))
        return value

    try:
        summary = json.loads(contents.decode("utf-8"), object_pairs_hook=_unique_object,
                             parse_int=parse_number, parse_float=parse_number, parse_constant=_number)
    except RecursionError as error:
        raise ValueError("JSON data is too deeply nested") from error
    if (not isinstance(summary, dict) or summary.keys() != {"coverage", "data"}
            or summary["coverage"] not in ("partial", "complete", "unknown")):
        raise ValueError("Expected exactly coverage and data in the JSON summary")
    data = summary["data"]
    if not isinstance(data, (str, dict, list)) or not data or (isinstance(data, str) and not data.strip()):
        raise ValueError("Expected nonblank text or a nonempty JSON object or array")
    _check_data(data, 1, MAX_DATA_NODES)
    receipt = _json({"job_id": "orca_job_" + "0" * 32, "status": "shared",
                     "image_follows_tool_batch": True, "excerpt": _json(summary)})
    if len(_json({"content": receipt}).encode("utf-8")) + fixed_decimal_growth > MAX_SHARE_BYTES:
        raise ValueError("JSON summary exceeds the encoded Share limit")
    return summary


def _read_preview(png):
    if len(png) <= 57 or png[:8] != PNG_SIGNATURE or png[8:16] != b"\x00\x00\x00\rIHDR":
        raise ValueError("Invalid PNG signature or header")
    width, height = struct.unpack_from(">II", png, 16)
    if not (1 <= width <= PREVIEW_EDGE and 1 <= height <= PREVIEW_EDGE
            and png[24:29] == b"\x08\x02\x00\x00\x00"):
        raise ValueError("Expected a bounded, non-interlaced 8-bit RGB PNG")
    if zlib.crc32(png[12:29]) != struct.unpack_from(">I", png, 29)[0]:
        raise ValueError("Invalid PNG header checksum")
    if png[-12:] != b"\x00\x00\x00\x00IEND\xaeB`\x82":
        raise ValueError("Invalid or nonterminal PNG end")
    pos, end = 33, len(png) - 12
    sections = []
    while pos + 12 < end:
        length, kind = struct.unpack_from(">I4s", png, pos)
        checksum_at = pos + 8 + length
        if kind != b"IDAT" or length == 0 or checksum_at + 4 > end:
            raise ValueError("Expected only nonempty PNG image data chunks")
        if zlib.crc32(png[pos + 4:checksum_at]) != struct.unpack_from(">I", png, checksum_at)[0]:
            raise ValueError("Invalid PNG data checksum")
        sections.append(png[pos + 8:checksum_at])
        pos = checksum_at + 4
    if pos != end or not sections:
        raise ValueError("Incomplete PNG image data")
    stream = b"".join(sections)
    stride = 1 + width * 3
    expected = stride * height
    inflater = zlib.decompressobj()
    try:
        scanlines = inflater.decompress(stream, expected + 1)
    except zlib.error as error:
        raise ValueError("Invalid PNG compressed data") from error
    if (len(scanlines) != expected or not inflater.eof or inflater.unused_data or inflater.unconsumed_tail
            or any(scanlines[offset] > 4 for offset in range(0, expected, stride))):
        raise ValueError("Invalid bounded PNG raster")
    if len(sections) == 1:
        return png
    # Godot's preview reader accepts a single IDAT. Merge validated segments
    # without decoding/re-encoding the pixels or retaining any metadata.
    body = b"IDAT" + stream
    return (png[:33] + struct.pack(">I", len(stream)) + body
            + struct.pack(">I", zlib.crc32(body)) + png[end:])


def read_artifacts(directory_fd: int, kind: str) -> dict:
    """Return validated evidence from a retained scratch dir fd; never reopen its path."""
    if kind not in ("json", "png"):
        raise ValueError("Unsupported artifact kind")
    before = os.fstat(directory_fd)
    if not stat.S_ISDIR(before.st_mode):
        raise ValueError("Expected a scratch directory descriptor")
    names = {"summary.json", "preview.png"} if kind == "png" else {"summary.json"}
    with os.scandir(directory_fd) as entries:
        for entry in entries:
            if entry.name not in names:
                raise ValueError("Undeclared scratch contents")
            names.remove(entry.name)
    if names:
        raise ValueError("Missing declared artifact")
    result = {"summary": _read_summary(_read_file(directory_fd, "summary.json", SUMMARY_FILE_BYTES))}
    if kind == "png":
        preview = _read_preview(_read_file(directory_fd, "preview.png", PREVIEW_FILE_BYTES))
        result["preview_png"] = base64.b64encode(preview).decode("ascii")
        result["preview_sha256"] = hashlib.sha256(preview).hexdigest()
    if _identity(os.fstat(directory_fd)) != _identity(before):
        raise ValueError("Scratch contents changed during validation")
    return result
