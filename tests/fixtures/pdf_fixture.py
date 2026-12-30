"""Generate small, license-free PDFs with searchable, scanned and blank pages."""

from __future__ import annotations

import hashlib
import zlib


def assemble(objects: list[bytes], trailer: bytes = b"") -> bytes:
    output = bytearray(b"%PDF-1.7\n%\xe2\xe3\xcf\xd3\n")
    offsets = [0]
    for number, obj in enumerate(objects, 1):
        offsets.append(len(output))
        output.extend(f"{number} 0 obj\n".encode() + obj + b"\nendobj\n")
    xref = len(output)
    output.extend(f"xref\n0 {len(offsets)}\n0000000000 65535 f \n".encode())
    for offset in offsets[1:]:
        output.extend(f"{offset:010d} 00000 n \n".encode())
    output.extend(f"trailer\n<< /Size {len(offsets)} /Root 1 0 R ".encode() + trailer +
                  f" >>\nstartxref\n{xref}\n%%EOF\n".encode())
    return bytes(output)


def _stream(data: bytes, fields: bytes = b"") -> bytes:
    return b"<< /Length %d "%len(data) + fields + b">>\nstream\n" + data + b"\nendstream"


def sample_pdf(count: int = 20) -> bytes:
    title = b"\xfe\xff" + "Orca design – 界".encode("utf-16be")
    image = zlib.compress(bytes([18, 175, 50]) * 4)
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Count %d /Kids ["%count + b" ".join(
            f"{6 + index * 2} 0 R".encode() for index in range(count)) + b"] >>",
        b"<< /Title <" + title.hex().encode() + b"> /Author (Orca fixture) /Subject (Design notes) >>",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
        _stream(image, b"/Type /XObject /Subtype /Image /Width 2 /Height 2 /BitsPerComponent 8 "
                       b"/ColorSpace /DeviceRGB /Filter /FlateDecode "),
    ]
    for page in range(1, count + 1):
        content_id = len(objects) + 2
        rotate = b" /Rotate 90" if page == 2 else b""
        objects.append(b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 300] " + rotate +
                       b"/Resources << /Font << /F1 4 0 R >> /XObject << /Scan 5 0 R >> >> "
                       b"/Contents %d 0 R >>"%content_id)
        if page == 2:
            stream = b"q 200 0 0 300 0 0 cm /Scan Do Q"
        elif page == 3:
            stream = b""
        elif page == 4:
            stream = b"BT /F1 8 Tf 5 250 Td (" + b"Partial text. " * 1600 + b") Tj ET"
        else:
            text = {1: "PRIVATE_UNREQUESTED_CONTENT", 9: "Inventory slot rules", 17: "Résumé",
                     18: " CRITICAL [E347] ", 19: "critical [E347]"}.get(page, f"Synthetic page {page}")
            stream = f"BT /F1 12 Tf 15 240 Td ({text}) Tj ET".encode("cp1252")
        objects.append(_stream(stream))
    return assemble(objects, b"/Info 3 0 R")


def text_pdf(pages: list[str]) -> bytes:
    """One independently positioned text string per page, including edge spaces."""
    children = " ".join(f"{4 + 2 * index} 0 R" for index in range(len(pages)))
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        f"<< /Type /Pages /Count {len(pages)} /Kids [{children}] >>".encode(),
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
    ]
    for text in pages:
        stream_number = len(objects) + 2
        objects.append(
            b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 4000 300] "
            b"/Resources << /Font << /F1 3 0 R >> >> /Contents %d 0 R >>" % stream_number
        )
        literal = text.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
        objects.append(_stream(f"BT /F1 8 Tf 15 240 Td ({literal}) Tj ET".encode("cp1252")))
    return assemble(objects)


def dense_handover_pages() -> list[str]:
    return [
        f"Handover page {page}. " + "Platformer design notes. " * lines + f"End of page {page}."
        for page, lines in enumerate((55, 60, 75, 82), start=1)
    ]


def encrypted_pdf(password: bytes) -> bytes:
    # Standard PDF security handler, revision 2. Only the test password and
    # public fixed salt are used; the page is blank and has no encrypted stream.
    pad = bytes.fromhex("28bf4e5e4e758a4164004e56fffa01082e2e00b6d0683e802f0ca9fe6453697a")
    identifier = b"Orca PDF fixture"

    def rc4(key: bytes, source: bytes) -> bytes:
        state = list(range(256))
        j = 0
        for i in range(256):
            j = (j + state[i] + key[i % len(key)]) % 256
            state[i], state[j] = state[j], state[i]
        i = j = 0
        output = bytearray()
        for value in source:
            i = (i + 1) % 256
            j = (j + state[i]) % 256
            state[i], state[j] = state[j], state[i]
            output.append(value ^ state[(state[i] + state[j]) % 256])
        return bytes(output)

    padded = (password + pad)[:32]
    owner = rc4(hashlib.md5((b"owner" + pad)[:32], usedforsecurity=False).digest()[:5], padded)
    key = hashlib.md5(padded + owner + b"\xfc\xff\xff\xff" + identifier, usedforsecurity=False).digest()[:5]
    user = rc4(key, pad)
    return assemble([
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 300] >>",
        f"<< /Filter /Standard /V 1 /R 2 /O <{owner.hex()}> /U <{user.hex()}> /P -4 >>".encode(),
    ], f"/Encrypt 4 0 R /ID [<{identifier.hex()}> <{identifier.hex()}>]".encode())
