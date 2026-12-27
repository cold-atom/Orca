"""Deterministic structural attachment fixtures; no external dependencies."""
import json
import struct
import zipfile


def build_fixtures(root):
    root.mkdir(parents=True, exist_ok=True)
    binary = struct.pack("<9f3H2x2f6f", 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 1, 2, 0, 1.75, 0, 0, 0, 0, 1, 0)
    model = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0}],
        "meshes": [{"name": "Gate", "primitives": [{"attributes": {"POSITION": 0}, "indices": 1}]}],
        "animations": [{"name": "Open gate", "channels": [{"sampler": 0, "target": {"node": 0, "path": "translation"}}],
                        "samplers": [{"input": 2, "output": 3}]}],
        "buffers": [{"byteLength": len(binary)}],
        "bufferViews": [{"buffer": 0, "byteOffset": start, "byteLength": size}
                        for start, size in ((0, 36), (36, 6), (44, 8), (52, 24))],
        "accessors": [{"bufferView": 0, "type": "VEC3", "componentType": 5126, "count": 3,
                       "min": [0, 0, 0], "max": [1, 1, 0]},
                      {"bufferView": 1, "type": "SCALAR", "componentType": 5123, "count": 3},
                      {"bufferView": 2, "type": "SCALAR", "componentType": 5126, "count": 2, "min": [0.0], "max": [1.75]},
                      {"bufferView": 3, "type": "VEC3", "componentType": 5126, "count": 2}],
    }
    source = json.dumps(model).encode()
    source += b" " * (-len(source) % 4)
    (root / "Gate.glb").write_bytes(struct.pack("<4sII", b"glTF", 2, len(source) + 28 + len(binary))
                                   + struct.pack("<I4s", len(source), b"JSON") + source
                                   + struct.pack("<I4s", len(binary), b"BIN\0") + binary)
    model["buffers"][0]["uri"] = "../PRIVATE-NOT-RESOLVED.bin"
    model["images"] = [{"uri": "https://example.invalid/never-fetch.png"}]
    (root / "Gate.gltf").write_text(json.dumps(model), encoding="utf-8")
    (root / "Malformed.gltf").write_bytes(b'{"asset":{"version":"2.0"},"meshes":' + b"[" * 28 + b"]" * 28 + b"}")

    for name, magic in [("Test face.ttf", b"\x00\x01\x00\x00"), ("Test face.otf", b"OTTO")]:
        head = bytearray(54)
        struct.pack_into(">I", head, 12, 0x5F0F3CF5)
        struct.pack_into(">H", head, 18, 1000)
        family = "Synthetic Ω Face".encode("utf-16-be")
        names = struct.pack(">9H", 0, 1, 18, 3, 1, 0x409, 1, len(family), 0) + family
        tables = [("cmap", b"\0" * 4), ("head", head),
                  ("maxp", struct.pack(">IH", 0x10000, 24)), ("name", names)]
        encoded = bytearray(magic + struct.pack(">4H", len(tables), 0, 0, 0))
        payload = bytearray()
        for tag, table in tables:
            encoded.extend(struct.pack(">4sIII", tag.encode(), 0, 12 + len(tables) * 16 + len(payload), len(table)))
            payload.extend(table)
            payload.extend(b"\0" * (-len(payload) % 4))
        (root / name).write_bytes(encoded + payload)

    archive_path = root / "Asset notes.zip"
    with zipfile.ZipFile(archive_path, "w") as archive:
        archive.writestr("notes/", "")
        archive.writestr("notes/design.md", "Exact stored excerpt: emerald bridge\n")
        archive.writestr("notes/backlog.txt", "PRIVATE_COMPRESSED_CONTENT\n", compress_type=zipfile.ZIP_DEFLATED)
    with zipfile.ZipFile(root / "Traversal.zip", "w") as archive:
        archive.writestr("../escape.txt", "outside")
    with zipfile.ZipFile(root / "Symlink.zip", "w") as archive:
        entry = zipfile.ZipInfo("link")
        entry.create_system = 3
        entry.external_attr = 0o120777 << 16
        archive.writestr(entry, "other.txt")
    with zipfile.ZipFile(root / "Expansion.zip", "w") as archive:
        archive.writestr("many.txt", "a" * 1024 * 1024, compress_type=zipfile.ZIP_DEFLATED)
    with zipfile.ZipFile(root / "Collision.zip", "w") as archive:
        archive.writestr("File.txt", "one")
        archive.writestr("file.txt", "two")
    with zipfile.ZipFile(root / "File parent.zip", "w") as archive:
        archive.writestr("levels", "not a directory")
        archive.writestr("levels/sub.txt", "one")
    changed = archive_path.read_bytes().replace(b"emerald bridge", b"corrupt bridge", 1)
    (root / "Bad CRC.zip").write_bytes(changed)
    (root / "Bad header.zip").write_bytes(archive_path.read_bytes().replace(b"notes/design.md", b"notes/design.MD", 1))
